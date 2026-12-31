# Builds the Windows app. Run on Windows with the Swift toolchain, the .NET 10 SDK and, for -Installer, Inno Setup 6:
#   ./windows/scripts/build.ps1 -Core -Voice -App      then start dist/AndThen/AndThen.exe
param([switch]$Core, [switch]$Voice, [switch]$App, [switch]$Installer, [switch]$Test, [switch]$Quick, [string]$Filter, [string]$Version = $(if ($env:ANDTHEN_VERSION) { $env:ANDTHEN_VERSION } else { '0.1.4' }))
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot/../.."
Set-Location $root
$out = "$root/dist/AndThen"
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw 'The version must look like 1.2.3.' }
function Run([string]$what, [scriptblock]$body) { & $body; if ($LASTEXITCODE) { throw "$what failed ($LASTEXITCODE)." } }

# Windows finds bold and italic only when a family's four files are one collection, so they are put into one here.
function Join-Fonts([string[]]$files, [string]$to) {
  function BE([byte[]]$b, [int]$at, [uint32]$v) { $b[$at] = $v -shr 24; $b[$at + 1] = $v -shr 16 -band 255; $b[$at + 2] = $v -shr 8 -band 255; $b[$at + 3] = $v -band 255 }
  $fonts = $files | ForEach-Object { , [IO.File]::ReadAllBytes($_) }
  $head = [byte[]]::new(12 + 4 * $fonts.Count); [Text.Encoding]::ASCII.GetBytes('ttcf').CopyTo($head, 0); BE $head 4 0x00010000; BE $head 8 $fonts.Count
  $at = $head.Length; $n = 0
  foreach ($f in $fonts) {
    BE $head (12 + 4 * $n++) $at
    $tables = [int]$f[4] * 256 + $f[5]
    for ($i = 0; $i -lt $tables; $i++) { $p = 12 + 16 * $i + 8; $was = [uint32]$f[$p] * 16777216 + [uint32]$f[$p + 1] * 65536 + [uint32]$f[$p + 2] * 256 + $f[$p + 3]; BE $f $p ($was + $at) }
    $at += $f.Length + (4 - $f.Length % 4) % 4
  }
  $s = [IO.File]::Create($to)
  try { $s.Write($head, 0, $head.Length); foreach ($f in $fonts) { $s.Write($f, 0, $f.Length); $pad = (4 - $f.Length % 4) % 4; if ($pad) { $s.Write([byte[]]::new($pad), 0, $pad) } } } finally { $s.Dispose() }
}

if ($Core) {
  Run 'The core' { swift build -c release --product AndThenCore }
  Run 'andthen-mcp' { swift build -c release --product andthen-mcp }
}
# The program that turns voice notes into words, and its models: what scripts/voice.sh does on a Mac. Needs Rust.
if ($Voice) {
  $v = "$root/.build/voice"; New-Item -ItemType Directory -Force "$v/Voice" | Out-Null
  $env:RUSTFLAGS = '-C target-feature=+crt-static'      # nothing of Visual C++ has to be installed for it
  Run 'The voice program' { cargo build --quiet --release --locked --offline --manifest-path voice/Cargo.toml --target x86_64-pc-windows-msvc --target-dir "$v/target" }
  Copy-Item "$v/target/x86_64-pc-windows-msvc/release/andthen-hear.exe" $v
  # The same fixed revision and sums as in scripts/voice.sh.
  $script = Get-Content -Raw scripts/voice.sh; $from = [regex]::Match($script, '(?m)^from=(\S+)').Groups[1].Value
  foreach ($m in [regex]::Matches($script, '(?m)^get (\S+) ([0-9a-f]{64})\r?$')) {
    $to = "$v/Voice/$($m.Groups[1].Value)"; $sum = $m.Groups[2].Value
    if ((Test-Path $to) -and (Get-FileHash $to).Hash -eq $sum) { continue }
    Invoke-WebRequest "$from/$($m.Groups[1].Value).gz" -OutFile "$to.gz" -MaximumRetryCount 3 -RetryIntervalSec 5
    $i = [IO.Compression.GZipStream]::new([IO.File]::OpenRead("$to.gz"), [IO.Compression.CompressionMode]::Decompress); $o = [IO.File]::Create("$to.new"); try { $i.CopyTo($o) } finally { $o.Dispose(); $i.Dispose() }; Remove-Item "$to.gz"
    if ((Get-FileHash "$to.new").Hash -ne $sum) { Remove-Item "$to.new"; throw "$to is not the file it should be." }
    Move-Item -Force "$to.new" $to
  }
  if (@(Get-ChildItem "$v/Voice" -Include *.tzf, *.onnx -Recurse).Count -ne 2) { throw 'The speech models are not all there.' }
  Copy-Item voice/tinyasr/LICENSE "$v/Voice/TinyASR-LICENSE.txt"; Copy-Item voice/Silero-VAD-LICENSE.txt "$v/Voice"
}
if ($App) {
  if (Test-Path $out) { Remove-Item -Recurse -Force $out }
  Run 'The app' { dotnet publish windows/App/AndThen.csproj -c Release -p:Platform=x64 -p:Version=$Version -o $out }
  if (-not (Get-ChildItem "$out/*.pri")) { throw 'The app has no resource index (.pri), so it could not start.' }
  $bin = (swift build -c release --show-bin-path).Trim()
  Copy-Item "$bin/AndThenCore.dll", "$bin/andthen-mcp.exe" $out
  # The Swift runtime comes along: only the libraries that are really used.
  $runtime = (Get-Command swiftCore.dll -ErrorAction SilentlyContinue)?.Source | Split-Path
  $seen = @{}; $queue = [Collections.Queue]@("$out/AndThenCore.dll", "$out/andthen-mcp.exe")
  while ($queue.Count) {
    foreach ($line in & (Get-Command llvm-readobj.exe).Source --coff-imports $queue.Dequeue()) {
      if ($line -match '^\s+Name: (.+\.dll)$' -and -not $seen[$Matches[1]]) {
        $seen[$Matches[1]] = $true
        $from = Join-Path $runtime $Matches[1]
        if (Test-Path $from) { Copy-Item $from $out; $queue.Enqueue("$out/$($Matches[1])") }
      }
    }
  }
  New-Item -ItemType Directory "$out/Fonts", "$out/Licences" | Out-Null
  Copy-Item -Recurse 'Resources/Words' "$out/Words"
  Copy-Item '.build/voice/andthen-hear.exe' $out; Copy-Item -Recurse '.build/voice/Voice' "$out/Voice"
  Copy-Item 'Resources/Fonts/KleeOne-*', 'Resources/Fonts/NanumPenScript-*' "$out/Fonts"
  Join-Fonts ('Regular', 'Bold', 'Italic', 'BoldItalic' | ForEach-Object { "$root/Resources/Fonts/AndThen-$_.ttf" }) "$out/Fonts/AndThen.ttc"
  Copy-Item 'windows/App/AndThen.ico' $out
  Copy-Item 'LICENSE' "$out/Licences/And Then.txt"; Copy-Item 'NOTICE.md' "$out/Licences/NOTICE.md"; Copy-Item 'windows/installer/licences/*' "$out/Licences"
  foreach ($p in 'microsoft.windowsappsdk.winui', 'microsoft.windowsappsdk.base', 'microsoft.windowsappsdk.foundation', 'microsoft.windowsappsdk.interactiveexperiences', 'microsoft.netcore.app.runtime.win-x64') {
    $d = Get-ChildItem "$(if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { "$HOME/.nuget/packages" })/$p" -Directory -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($d) { Get-ChildItem $d -File | Where-Object Name -match 'license|notice' | ForEach-Object { Copy-Item $_ "$out/Licences/$p-$($_.Name)" } }
  }
  # The app's own Google key, for "Connect Google Drive". Without one, Settings asks each person for theirs. Never commit it.
  if ($env:ANDTHEN_GOOGLE_CLIENT) {
    if ("$env:ANDTHEN_GOOGLE_CLIENT$env:ANDTHEN_GOOGLE_SECRET" -notmatch '^[A-Za-z0-9._-]+$') { throw 'The Google key has characters it should not have.' }
    [IO.File]::WriteAllText("$out/google.json", (@{ client = $env:ANDTHEN_GOOGLE_CLIENT; secret = $env:ANDTHEN_GOOGLE_SECRET } | ConvertTo-Json -Compress)); 'With the built-in Google key.'
  } else { 'Without a built-in Google key.' }
  Get-ChildItem -Recurse -File $out | Sort-Object Length -Descending | Select-Object -First 25 | ForEach-Object { '{0,8:N1} MB {1}' -f ($_.Length / 1MB), $_.FullName.Substring($out.Length) }
  "{0:N0} MB in {1}" -f ((Get-ChildItem -Recurse $out | Measure-Object Length -Sum).Sum / 1MB), $out
}
if ($Installer) {
  $iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue)?.Source ?? "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
  Run 'The installer' { & $iscc /Q "/DVersion=$Version" $(if ($Quick) { '/DQuick' } else { '/DFull' }) "/DFrom=$out" "/DTo=$root\dist" windows/installer/AndThen.iss }
  $file = "$root/dist/And-Then-$Version-windows-x64-setup.exe"
  "$((Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant())  $(Split-Path -Leaf $file)" | Set-Content -NoNewline "$file.sha256"
  "{0:N0} MB {1}" -f ((Get-Item $file).Length / 1MB), $file; Get-Content "$file.sha256"
}
if ($Test) {
  if ($Filter) { Run 'Tests' { swift test --filter $Filter } } else { Run 'Tests' { swift test } }
}
