# Installs the official Swift toolchain on a build machine and puts it on the PATH of the steps that follow.
param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$setup = Join-Path $env:RUNNER_TEMP 'swift.exe'
curl.exe -sSfL --retry 3 -o $setup "https://download.swift.org/swift-$Version-release/windows10/swift-$Version-RELEASE/swift-$Version-RELEASE-windows10.exe"
if ($LASTEXITCODE) { throw 'The Swift download failed.' }
$signed = Get-AuthenticodeSignature $setup
if ($signed.Status -ne 'Valid') { throw "The Swift installer's signature is $($signed.Status)." }
"Signed by $($signed.SignerCertificate.Subject)"
$p = Start-Process $setup -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
if ($p.ExitCode -notin 0, 3010) { throw "The Swift installer ended with $($p.ExitCode)." }
Remove-Item $setup
foreach ($name in [Environment]::GetEnvironmentVariables('User').Keys + [Environment]::GetEnvironmentVariables('Machine').Keys | Sort-Object -Unique) {
  if ($name -in 'SDKROOT', 'DEVELOPER_DIR') { "$name=$([Environment]::GetEnvironmentVariable($name, 'User') ?? [Environment]::GetEnvironmentVariable($name, 'Machine'))" | Tee-Object -Append $env:GITHUB_ENV }
}
$path = ([Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')) -split ';' | Where-Object { $_ -match 'Swift' } | Select-Object -Unique
$path | Tee-Object -Append $env:GITHUB_PATH
