# Builds the parts of the Windows app. Run on Windows with the Swift toolchain and the .NET 10 SDK:
#   ./windows/scripts/build.ps1 -Core -App      then start dist/AndThen/AndThen.exe
param([switch]$Core, [switch]$App, [switch]$Test, [string]$Filter)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot/../.."
Set-Location $root
function Run([string]$what, [scriptblock]$body) { & $body; if ($LASTEXITCODE) { throw "$what failed ($LASTEXITCODE)." } }

if ($Core) {
  Run 'The core' { swift build -c release --product AndThenCore }
  Run 'andthen-mcp' { swift build -c release --product andthen-mcp }
}
if ($App) {
  $out = "$root/dist/AndThen"
  if (Test-Path $out) { Remove-Item -Recurse -Force $out }
  Run 'The app' { dotnet publish windows/App/AndThen.csproj -c Release -p:Platform=x64 -o $out }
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
  foreach ($d in 'Fonts', 'Words') { Copy-Item -Recurse "Resources/$d" "$out/$d" }
  "{0:N0} MB in {1}" -f ((Get-ChildItem -Recurse $out | Measure-Object Length -Sum).Sum / 1MB), $out
}
if ($Test) {
  if ($Filter) { Run 'Tests' { swift test --filter $Filter } } else { Run 'Tests' { swift test } }
}
