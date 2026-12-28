#!/bin/zsh
# Packs "dist/And Then.app" into dist/And-Then.dmg with a shortcut to Applications. Run scripts/bundle.sh first.
set -euo pipefail
cd "${0:A:h}/.."
app="dist/And Then.app"
[[ -d $app ]] || { print -u2 "Build the app first: scripts/bundle.sh"; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/andthen-dmg.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/disk"
ditto "$app" "$work/disk/And Then.app"
ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -volname "And Then" -srcfolder "$work/disk" -fs HFS+ -format UDZO -ov "$work/And-Then.dmg"
hdiutil verify -quiet "$work/And-Then.dmg"
mv -f "$work/And-Then.dmg" dist/And-Then.dmg
(cd dist && shasum -a 256 And-Then.dmg > And-Then.dmg.sha256)
print "Built $PWD/dist/And-Then.dmg"
