# Installs the app the way a person would get it, starts it, and removes it again.
$ErrorActionPreference = 'Stop'
$setup = Get-Item 'dist/And-Then-*-setup.exe'; $home2 = Join-Path $env:RUNNER_TEMP 'installed-library'; $env:ANDTHEN_HOME = $home2
function Check([bool]$ok, [string]$what) { if ($ok) { "ok: $what" } else { throw $what } }
Check (((Get-Content "$setup.sha256") -split ' ')[0] -eq (Get-FileHash $setup).Hash) 'the checksum fits'
$p = Start-Process $setup '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER' -PassThru -Wait; Check ($p.ExitCode -eq 0) "installed ($($p.ExitCode))"
$app = "$env:LOCALAPPDATA\Programs\And Then"; Check (Test-Path "$app\AndThen.exe") "it is in $app"
Check (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\And Then.lnk") 'it is in the Start menu'
# The agent tool finds the installed app and opens it by itself.
$s = & "$app\andthen-mcp.exe" call create_project '{"title":"Installed","kind":"story","text":"Hello."}' | Out-String; Check ($s -match '"id"') 'an agent opened the app and made a piece'
$run = Get-Process AndThen | Where-Object Path -eq "$app\AndThen.exe" | Select-Object -First 1; Check ($null -ne $run) 'the installed copy is running'; $run | Stop-Process; $run.WaitForExit()
$p = Start-Process "$app\unins000.exe" '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait; Start-Sleep 3
Check (-not (Test-Path "$app\AndThen.exe")) 'removed'; Check ((Get-ChildItem -Recurse $home2 -Filter draft.md).Count -eq 1) 'the writing is still there'
