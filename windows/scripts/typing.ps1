# Types fast and at a person's pace, and compares what was typed with what is on disk, letter by letter.
param([string]$App = 'dist/AndThen', [int]$Rounds = 5)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
Add-Type -Namespace T -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);'
$A = [System.Windows.Automation.AutomationElement]; $exe = "$(Resolve-Path "$App/AndThen.exe")"; $lost = 0; $env:ANDTHEN_AGENT = 'Scout'
$story = 'The neighbour liked the colour of teh harbour, and its *grey* light. She recieved nothing; "Late again," he said. '
$script = "INT. KITCHEN - NIGHT`n`nThe kettle boils. MARA does not look at it.`n`nMARA`n(to nobody)`nYou could have rung.`n`nBEN`nI could have. The harbour was closed.`n`n"
function Escaped([string]$s) { ($s.ToCharArray() | ForEach-Object { if ($_ -eq "`n") { '{ENTER}' } elseif ('+^%~(){}[]'.Contains($_)) { "{$_}" } else { "$_" } }) }
function Look([string]$id) { foreach ($w in $A::RootElement.FindAll('Children', [System.Windows.Automation.PropertyCondition]::new($A::ProcessIdProperty, $p.Id))) { $e = $w.FindFirst('Descendants', [System.Windows.Automation.PropertyCondition]::new($A::AutomationIdProperty, $id)); if ($e) { if ($w.Current.NativeWindowHandle) { [T.U]::SetForegroundWindow([IntPtr]$w.Current.NativeWindowHandle) | Out-Null }; return $e } } }
function Await([string]$id) { for ($n = 0; $n -lt 150; $n++) { $e = Look $id; if ($e) { return $e }; Start-Sleep -Milliseconds 200 }; throw "Nothing called '$id' appeared." }
$kept = 0; $env:ANDTHEN_TIMES = Join-Path ([IO.Path]::GetTempPath()) 'typing-times.txt'; function Touched { @(Get-Content $env:ANDTHEN_TIMES -ErrorAction SilentlyContinue | Where-Object { $_ -match 'Touched' }).Count }
. {
  $env:ANDTHEN_HOME = Join-Path ([IO.Path]::GetTempPath()) "typing-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
  $p = Start-Process $exe -PassThru; (Await 'start').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Await 'draft' | Out-Null; Start-Sleep 1
  foreach ($kind in 'story', 'screenplay') {
    foreach ($round in 1..($Rounds * 2)) {
      # A new piece each time: Ctrl+L goes home, Escape leaves the line for next time.
      $before = @(Get-ChildItem "$env:ANDTHEN_HOME/Library" -Directory -ErrorAction SilentlyContinue | Where-Object { Get-ChildItem $_.FullName -Filter 'draft.*' | Where-Object Length -gt 0 } | ForEach-Object Name)      # New uses an empty page again
      if ($kind -eq 'story') { [System.Windows.Forms.SendKeys]::SendWait('^n') } else {
        (Await 'draft').SetFocus(); [System.Windows.Forms.SendKeys]::SendWait('^l'); Start-Sleep 1; if (Look 'next.field') { [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep 1 }; if (Look 'draft') { [System.Windows.Forms.SendKeys]::SendWait('^l'); Start-Sleep 1 }
        (Await 'new').SetFocus(); [System.Windows.Forms.SendKeys]::SendWait('%{DOWN}'); Start-Sleep 1; [System.Windows.Forms.SendKeys]::SendWait('{DOWN}{DOWN}{DOWN}{ENTER}') }
      Start-Sleep 1; (Await 'draft').SetFocus(); Start-Sleep -Milliseconds 300
      $want = if ($kind -eq 'story') { $story * 3 } else { $script * 3 }; $keys = Escaped $want; $t = Get-Date; $touched = Touched
      if ($round % 2 -eq 0) { [System.Windows.Forms.SendKeys]::SendWait(-join $keys); $pace = 'fast' } else { foreach ($k in $keys) { [System.Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds (Get-Random -Minimum 20 -Maximum 150) }; $pace = 'at a pace' }
      $ms = [int](((Get-Date) - $t).TotalMilliseconds / $want.Length); Start-Sleep 3
      $file = Get-ChildItem "$env:ANDTHEN_HOME/Library" -Directory | Where-Object Name -notin $before | ForEach-Object { Get-ChildItem $_.FullName -Filter 'draft.*' | Where-Object Length -gt 0 } | Select-Object -First 1; $got = if ($file) { [IO.File]::ReadAllText($file.FullName) } else { '' }
      if ($got -ceq $want) { $kept++; "    ok: $kind, $pace, $ms ms a key, the looks were touched $((Touched) - $touched) times" } else {
        $lost++; $i = 0; while ($i -lt $got.Length -and $i -lt $want.Length -and $got[$i] -ceq $want[$i]) { $i++ }; $f = [Math]::Max(0, $i - 15)
        "    NOT THE SAME: $kind, $pace, $ms ms a key: $($want.Length) letters typed, $($got.Length) kept; typed …$($want.Substring($f, [Math]::Min(45, $want.Length - $f)))… kept …$($got.Substring($f, [Math]::Min(45, $got.Length - $f)))…".Replace("`n", '|')
      }
    }
  }
  if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit() }
}
"$lost of the rounds were not kept as typed, $kept were."; if ($lost -or $kept -ne $Rounds * 4) { exit 1 }
