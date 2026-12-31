#!/bin/zsh
# Builds "dist/And Then.app". Needs only the Command Line Tools. Installs nothing.
# Usage: scripts/bundle.sh [scratch-path] [more swift build options, such as -j 4]
set -euo pipefail
setopt extendedglob
cd "${0:A:h}/.."
scratch=.build
if (( $# )) && [[ $1 != -* ]]; then scratch=$1; shift; fi
app="dist/And Then.app"
version=${ANDTHEN_VERSION:-0.1.4}
# A release is built with ANDTHEN_VERSION set. Only that copy looks for new versions by itself.
released=${ANDTHEN_VERSION:+true}
# The app's own Google key, for "Connect Google Drive". Without one, Settings asks each person for theirs. Never commit it.
google_client=${ANDTHEN_GOOGLE_CLIENT:-} google_secret=${ANDTHEN_GOOGLE_SECRET:-}
[[ $google_client$google_secret == [A-Za-z0-9._-]# ]] || { print -u2 "The Google key has characters it should not have."; exit 1; }

# Voice notes need their own program and models. Without an --arch it is built for this Mac alone.
archs=(); for (( i = 1; i < $#; i++ )); do [[ ${@[i]} == --arch ]] && archs+=("${@[i+1]}"); done
scripts/voice.sh $archs
swift build -c release --scratch-path "$scratch" "$@"
bin=$(swift build -c release --scratch-path "$scratch" "$@" --show-bin-path)

work=$(mktemp -d "${TMPDIR:-/tmp}/andthen-bundle.XXXXXX")
trap 'rm -rf "$work"' EXIT
new="$work/And Then.app"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources" dist
cp "$bin/AndThen" "$bin/andthen-mcp" .build/voice/andthen-hear "$new/Contents/MacOS/"
swift scripts/icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$new/Contents/Resources/AppIcon.icns"
# Handwriting for Exercise Book. SIL OFL: the licence files must ship with the fonts.
cp -R Resources/Fonts "$new/Contents/Resources/Fonts"
cp -R Resources/Words "$new/Contents/Resources/Words"   # offline dictionary, with its notices
cp -R .build/voice/Voice "$new/Contents/Resources/Voice"   # the speech models, with their licence
print -n 'APPL????' > "$new/Contents/PkgInfo"

# Apple has no "writing" App Store category; productivity is where writing apps are listed.
cat > "$new/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.andthen.app</string>
  <key>CFBundleName</key><string>And Then</string>
  <key>CFBundleDisplayName</key><string>And Then</string>
  <key>CFBundleExecutable</key><string>AndThen</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>ATReleased</key><${released:-false}/>
  <key>ATGoogleClient</key><string>$google_client</string>
  <key>ATGoogleSecret</key><string>$google_secret</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>For voice notes. And Then listens only while you record one, and writes it down on this Mac.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>com.andthen.app</string>
    <key>CFBundleURLSchemes</key><array><string>andthen</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Markdown text</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Fountain screenplay</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>com.quoteunquoteapps.fountain</string></array>
    </dict>
  </array>
  <key>UTImportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key><string>net.daringfireball.markdown</string>
      <key>UTTypeDescription</key><string>Markdown text</string>
      <key>UTTypeConformsTo</key><array><string>public.plain-text</string></array>
      <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>md</string><string>markdown</string></array></dict>
    </dict>
    <dict>
      <key>UTTypeIdentifier</key><string>com.quoteunquoteapps.fountain</string>
      <key>UTTypeDescription</key><string>Fountain screenplay</string>
      <key>UTTypeConformsTo</key><array><string>public.plain-text</string></array>
      <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>fountain</string></array></dict>
    </dict>
  </array>
</dict>
</plist>
PLIST
plutil -lint -s "$new/Contents/Info.plist"

xattr -cr "$new"
codesign --force --sign - --identifier com.andthen.mcp "$new/Contents/MacOS/andthen-mcp"
codesign --force --sign - --identifier com.andthen.hear "$new/Contents/MacOS/andthen-hear"
codesign --force --sign - "$new"
codesign --verify --strict --deep "$new"
rm -rf "$app"
ditto "$new" "$app"
print "Built $PWD/$app"
