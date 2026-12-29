# Starts the built app with an empty library of its own, uses it the way a person would, and takes pictures.
param([string]$App = 'dist/AndThen', [string]$Out = 'shots')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null
$library = Join-Path ([IO.Path]::GetTempPath()) "andthen-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$env:ANDTHEN_HOME = $library

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $i = [System.Drawing.Bitmap]::new($b.Width, $b.Height); $g = [System.Drawing.Graphics]::FromImage($i)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size); $i.Save("$(Resolve-Path $Out)/$name.png"); $g.Dispose(); $i.Dispose()
}
function Find([string]$id, [int]$seconds = 20) {
  $c = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $id)
  for ($n = 0; $n -lt $seconds * 5; $n++) {
    if ($p.HasExited) { throw "The app ended with $($p.ExitCode)." }
    $w = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id))
    if ($w) { $e = $w.FindFirst('Descendants', $c); if ($e) { return $e } }
    Start-Sleep -Milliseconds 200
  }
  throw "Nothing called $id appeared."
}
$p = Start-Process (Resolve-Path "$App/AndThen.exe") -PassThru
try {
  $draft = Find 'draft'
  $draft.SetFocus()
  [System.Windows.Forms.SendKeys]::SendWait("# The kettle{ENTER}{ENTER}The kettle had been on for an hour before anyone noticed.")
  Start-Sleep 2
  Shot '01-spike'
} catch { Shot 'failed'; throw } finally {
  if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(8000)) { $p.Kill() } }
  Get-ChildItem -Recurse -File $library -ErrorAction SilentlyContinue | ForEach-Object { "--- $($_.FullName.Substring($library.Length)) $($_.Length)"; if ($_.Extension -in '.json', '.md', '.log') { Get-Content -Raw $_ } }
}
