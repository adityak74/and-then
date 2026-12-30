# Installs the app the way a person would get it, starts it, lets it update itself, and removes it again.
$ErrorActionPreference = 'Stop'
$setup = Get-Item 'dist/And-Then-*-setup.exe'; $home2 = Join-Path $env:RUNNER_TEMP 'installed-library'; $env:ANDTHEN_HOME = $home2
function Check([bool]$ok, [string]$what) { if ($ok) { "ok: $what" } else { throw $what } }
Check (((Get-Content "$setup.sha256") -split ' ')[0] -eq (Get-FileHash $setup).Hash) 'the checksum fits'
$p = Start-Process $setup '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER' -PassThru -Wait; Check ($p.ExitCode -eq 0) "installed ($($p.ExitCode))"
$app = "$env:LOCALAPPDATA\Programs\And Then"; Check (Test-Path "$app\AndThen.exe") "it is in $app"
Check (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\And Then.lnk") 'it is in the Start menu'
# The agent tool finds the installed app and opens it by itself.
$s = & "$app\andthen-mcp.exe" call create_project '{"title":"Installed","kind":"story","text":"Hello."}' | Out-String; Check ($s -match '"id"') 'an agent opened the app and made a piece'
function Running { Get-Process AndThen -ErrorAction SilentlyContinue | Where-Object Path -eq "$app\AndThen.exe" | Select-Object -First 1 }
$run = Running; Check ($null -ne $run) 'the installed copy is running'; $run | Stop-Process; $run.WaitForExit()

# An update from inside the app, with a stand-in for GitHub and the same app packed under a later number.
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing; $A = [System.Windows.Automation.AutomationElement]
Add-Type -Namespace I -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);'
function Look([string]$name, [switch]$Id) { $r = Running; if (-not $r) { return }; foreach ($w in $A::RootElement.FindAll('Children', [System.Windows.Automation.PropertyCondition]::new($A::ProcessIdProperty, $r.Id))) { if ($w.Current.NativeWindowHandle) { [I.U]::SetForegroundWindow([IntPtr]$w.Current.NativeWindowHandle) | Out-Null }; $e = $w.FindFirst('Descendants', [System.Windows.Automation.PropertyCondition]::new($(if ($Id) { $A::AutomationIdProperty } else { $A::NameProperty }), $name)); if ($e) { return $e } } }
function Await([string]$name, [switch]$Id, [int]$seconds = 60) { for ($n = 0; $n -lt $seconds * 5; $n++) { $e = Look $name -Id:$Id; if ($e) { return $e }; Start-Sleep -Milliseconds 200 }; Picture 'failed-update'; throw "Nothing called '$name' appeared." }
function Picture([string]$name) { $b = [System.Windows.Forms.SystemInformation]::VirtualScreen; $i = [System.Drawing.Bitmap]::new($b.Width, $b.Height); $g = [System.Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size); New-Item -ItemType Directory -Force shots | Out-Null; $i.Save("$(Resolve-Path shots)/$name.png"); $g.Dispose(); $i.Dispose() }
function Press($e) { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
./windows/scripts/build.ps1 -Installer -Quick -Version 9.9.9 | Out-Null; $new = Get-Item 'dist/And-Then-9.9.9-windows-x64-setup.exe'; $sum = Get-Content -Raw "$new.sha256"
('0' * 64) | Set-Content -NoNewline "$new.sha256"
$web = Start-Process python -ArgumentList "`"$PSScriptRoot\fake-releases.py`"", 8766, "`"$($new.DirectoryName)`"", '9.9.9' -PassThru -WindowStyle Hidden; $env:ANDTHEN_RELEASES = 'http://127.0.0.1:8766/releases'
$agent = [Diagnostics.Process]::Start([Diagnostics.ProcessStartInfo]@{ FileName = "$app\andthen-mcp.exe"; RedirectStandardInput = $true; RedirectStandardOutput = $true; UseShellExecute = $false }); Start-Sleep 1; Check (-not $agent.HasExited) 'an agent is connected meanwhile'
Start-Process "$app\AndThen.exe"; Press (Await 'start' -Id); Start-Sleep 1; (Await 'draft' -Id).SetFocus(); [System.Windows.Forms.SendKeys]::SendWait('The kettle was still warm.')
Await 'And Then 9.9.9 is ready.' | Out-Null; Picture '50-update-ready'; Check ($true) 'it offers the newest version that has a Windows installer, not the newer one for the Mac alone'
$old = (Running).Id; Press (Await 'Update and Reopen'); Await 'The download does not match its checksum, so it was not installed. Try again later.' | Out-Null; Check ((Running).Id -eq $old) 'a download that does not fit its checksum is not installed'
$sum | Set-Content -NoNewline "$new.sha256"; Press (Await 'Try Again')
for ($n = 0; $n -lt 600 -and -not ((Running) -and (Running).Id -ne $old); $n++) { Start-Sleep -Milliseconds 200 }; Check ((Running) -and (Running).Id -ne $old) 'it closed, and the new one opened by itself'
Check ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName -like 'And Then*').DisplayVersion -eq '9.9.9') 'the new version is installed'
Await 'draft' -Id | Out-Null; Start-Sleep 1; Picture '51-updated'; Check ((Get-ChildItem -Recurse "$home2/Library" -Filter draft.md | ForEach-Object { [IO.File]::ReadAllText($_.FullName) } | Sort-Object) -join '|' -ceq 'Hello.|The kettle was still warm.') 'the words are all there'
Check (-not $agent.HasExited) 'the agent was left alone'; Check (-not (Test-Path "$home2/errors.log")) 'nothing went wrong on the way'
$run = Running; $run | Stop-Process; $run.WaitForExit(); Stop-Process $web; if (-not $agent.HasExited) { $agent.Kill() }; $env:ANDTHEN_RELEASES = $null

$p = Start-Process "$app\unins000.exe" '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait; Start-Sleep 3
Check (-not (Test-Path "$app\AndThen.exe")) 'removed'; Check ((Get-ChildItem -Recurse $home2 -Filter draft.md).Count -eq 2) 'the writing is still there'
