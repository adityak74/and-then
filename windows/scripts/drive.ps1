# Uses the built app the way a person would, in an empty library of its own, checks what comes out, and takes pictures.
# Everything goes through UI Automation and the keyboard, so it also shows that the app can be used without a mouse and with a screen reader.
param([string]$App = 'dist/AndThen', [string]$Out = 'shots')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -Namespace W -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);'
[W.U]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null
Add-Type -Namespace W -Name D -MemberDefinition @'
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct Mode { [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name; public short v, d, size, extra; public int fields, x, y, o, f; public short c, du, yr, tt, co; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string form; public short px; public int bits, w, h, fl, hz, a, b, g, i, r1, r2, pw, ph; }
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplaySettingsW(string n, int i, ref Mode m);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int ChangeDisplaySettingsW(ref Mode m, int f);
public static string Wide() { var m = new Mode(); m.size = (short)Marshal.SizeOf(typeof(Mode)); Mode best = m; for (int i = 0; EnumDisplaySettingsW(null, i, ref m); i++) if (m.w <= 1600 && m.h <= 1200 && m.w * m.h > best.w * best.h) best = m; return best.w + " x " + best.h + ": " + ChangeDisplaySettingsW(ref best, 0); }
'@
Add-Type -Namespace W -Name S -MemberDefinition @'
[DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint f, out uint p, out uint m);
[DllImport("user32.dll")] static extern int QueryDisplayConfig(uint f, ref uint p, byte[] paths, ref uint m, byte[] modes, IntPtr t);
[DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(byte[] h);
[DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(byte[] h);
public static string Scale(int steps) { uint p, m; GetDisplayConfigBufferSizes(2, out p, out m); var a = new byte[p * 72]; var b = new byte[m * 64]; int r = QueryDisplayConfig(2, ref p, a, ref m, b, IntPtr.Zero); if (r != 0 || p == 0) return "scale: no display to change (" + r + ")";
  var g = new byte[32]; BitConverter.GetBytes(-3).CopyTo(g, 0); BitConverter.GetBytes(32).CopyTo(g, 4); Array.Copy(a, 0, g, 8, 12); int got = DisplayConfigGetDeviceInfo(g);
  var h = new byte[24]; BitConverter.GetBytes(-4).CopyTo(h, 0); BitConverter.GetBytes(24).CopyTo(h, 4); Array.Copy(a, 0, h, 8, 12); BitConverter.GetBytes(steps).CopyTo(h, 20);
  return "scale: steps " + steps + " of " + BitConverter.ToInt32(g, 20) + ".." + BitConverter.ToInt32(g, 28) + ", " + got + ", " + DisplayConfigSetDeviceInfo(h); }
'@
"Screen: $([W.D]::Wide())"
New-Item -ItemType Directory -Force $Out | Out-Null
$library = Join-Path ([IO.Path]::GetTempPath()) "andthen-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$env:ANDTHEN_TIMES = Join-Path ([IO.Path]::GetTempPath()) 'andthen-times.txt'; $env:ANDTHEN_HOME = $library; $exe = Resolve-Path "$App/AndThen.exe"
$google = Start-Process python -ArgumentList "`"$PSScriptRoot\fake-google.py`"", 8765 -PassThru -WindowStyle Hidden; $env:ANDTHEN_FAKE_GOOGLE = 'http://127.0.0.1:8765'
# A build machine has no microphone. What the app hears instead is said by Windows' own voice.
$said = Join-Path ([IO.Path]::GetTempPath()) 'andthen-said.wav'; $f = New-Object -ComObject SAPI.SpFileStream; $f.Format.Type = 38; $f.Open($said, 3); $v = New-Object -ComObject SAPI.SpVoice; $v.AudioOutputStream = $f; [void]$v.Speak('What if the kettle belongs to her brother? Maybe he never left the house.'); $f.Close(); $env:ANDTHEN_FAKE_MICROPHONE = $said
"The voice speaks for $([math]::Round((Get-Item $said).Length / 96000, 1)) s"
$A = [System.Windows.Automation.AutomationElement]; $script:p = $null; $failed = [Collections.Generic.List[string]]::new()

function Shot([string]$name) {
  Start-Sleep -Milliseconds 600
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $i = [System.Drawing.Bitmap]::new($b.Width, $b.Height); $g = [System.Drawing.Graphics]::FromImage($i)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size); $i.Save("$(Resolve-Path $Out)/$name.png"); $g.Dispose(); $i.Dispose()
}
function Windows { $A::RootElement.FindAll('Children', [System.Windows.Automation.PropertyCondition]::new($A::ProcessIdProperty, $script:p.Id)) }
function Try-Find([string]$id, [switch]$Name) {
  $c = [System.Windows.Automation.PropertyCondition]::new($(if ($Name) { $A::NameProperty } else { $A::AutomationIdProperty }), $id)
  foreach ($w in Windows) { $e = $w.FindFirst('Descendants', $c); if ($e) { return $e } }
}
function Find([string]$id, [int]$seconds = 15, [switch]$Name) {
  for ($n = 0; $n -lt $seconds * 5; $n++) { if ($script:p.HasExited) { throw "The app ended with $($script:p.ExitCode)." }; $e = Try-Find $id -Name:$Name; if ($e) { return $e }; Start-Sleep -Milliseconds 200 }
  throw "Nothing called '$id' appeared."
}
function Gone([string]$id, [int]$seconds = 8) { for ($n = 0; $n -lt $seconds * 5; $n++) { if (-not (Try-Find $id)) { return }; Start-Sleep -Milliseconds 200 }; throw "'$id' is still there." }
function Press($e) {
  if ($e -is [string]) { $e = Find $e }
  $x = $null
  if ($e.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$x)) { $x.Invoke() }
  elseif ($e.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$x)) { $x.Toggle() }
  elseif ($e.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$x)) { $x.Select() }
  elseif ($e.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$x)) { $x.Expand() } else { throw "'$($e.Current.Name)' cannot be pressed." }
  Start-Sleep -Milliseconds 400
}
function Choose([string]$box, [string]$item) { $b = Find $box; $b.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 400; Press (Find $item -Name); $x = $null; if ($b.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$x)) { try { $x.Collapse() } catch { } }; Start-Sleep -Milliseconds 400 }
function Front { foreach ($w in Windows) { if ($w.Current.NativeWindowHandle) { [W.U]::SetForegroundWindow([IntPtr]$w.Current.NativeWindowHandle) | Out-Null; return } } }
function Keys([string]$k) { Front; [System.Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 300 }
function Focus-Draft { Front; (Find 'draft').SetFocus(); Start-Sleep -Milliseconds 200 }
function Text-Of($e) { $x = $null; if ($e.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$x)) { $x.Current.Value } elseif ($e.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$x)) { $x.DocumentRange.GetText(-1) } else { $e.Current.Name } }
# Reads a file without getting in the way of the app, which may be writing it.
function Read-Shared([string]$path) { $f = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite, Delete'); try { [IO.StreamReader]::new($f).ReadToEnd() } finally { $f.Dispose() } }
function Drafts { Get-ChildItem -Recurse -File $library -Filter 'draft.*' -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch 'snapshots|[Tt]rash' } | ForEach-Object { Read-Shared $_.FullName } }
function Check([bool]$ok, [string]$what) { if ($ok) { "    ok: $what" } else { throw $what } }
function Until([scriptblock]$test, [string]$what, [int]$seconds = 40) { for ($tick = 0; $tick -lt $seconds * 4; $tick++) { if (& $test) { "    ok: $what"; return }; Start-Sleep -Milliseconds 250 }; throw "Not after $seconds s: $what" }
function Start-App { $script:p = Start-Process $exe -PassThru }
function Close-App { if ($script:p -and -not $script:p.HasExited) { foreach ($w in Windows) { $x = $null; if ($w.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$x)) { $x.Close() } }; if (-not $script:p.WaitForExit(10000)) { $script:p.Kill(); throw 'The app did not close by itself.' } } }
function Step([string]$name, [scriptblock]$body) {
  "== $name"; $t = Get-Date
  if ($script:p -and $script:p.HasExited -and $script:p.ExitCode -ne 0) { '    starting it again after the step before'; $run = Get-Process AndThen -ErrorAction SilentlyContinue | Where-Object Path -eq "$exe" | Select-Object -First 1; if ($run) { $script:p = $run } else { Start-App; Start-Sleep 4 } }
  try { & $body; "   $([int]((Get-Date) - $t).TotalMilliseconds) ms" } catch { $failed.Add("$name`: $_"); "FAILED $name`: $_ $($_.InvocationInfo.PositionMessage -split "`n" | Select-Object -First 1)"; try { Shot "failed-$($failed.Count)" } catch { } }
}
$first = 'The kettle had been on for an hour before anyone noticed.'

# When it ends by itself, Windows keeps a dump, and the debugger on the build machine says where.
$dumps = Join-Path ([IO.Path]::GetTempPath()) 'andthen-dumps'; New-Item -ItemType Directory -Force $dumps | Out-Null
if ($env:CI) { $k = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\AndThen.exe'; New-Item -Force $k | Out-Null; Set-ItemProperty $k DumpFolder $dumps; Set-ItemProperty $k DumpType 2 -Type DWord }

Step 'First run' {
  Start-App; Find 'start' 40 | Out-Null; Shot '01-first-run'; Press 'start'; Find 'draft' | Out-Null; Shot '02-first-question'
}
Step 'Writing is saved' {
  Focus-Draft; Keys "{#} The kettle{ENTER}{ENTER}$first{ENTER}{ENTER}Mara set out two cups before she remembered. It was a small thing, {*}so small{*} that nobody would have seen it, and she put the second one back on its hook as if it were hot.{ENTER}{ENTER}Outside, a **bus** went by with its lights on."
  Start-Sleep 3; Shot '03-writing'
  $t = @(Drafts); Check ($t.Count -eq 1 -and $t[0].StartsWith("# The kettle`n`n$first`n`nMara set out")) "the file holds the words with plain line ends: $($t[0].Length) characters"
  Check ((Text-Of (Find 'title')) -eq 'The kettle') 'the heading became the title'
}
Step 'The first help, with no assistant set up' { Find 'needs.later' 25 | Out-Null; Shot '04-needs'; Press 'needs.later' }
Step 'Settings' {
  Keys '^,'; Find 'set.assistant' | Out-Null; Shot '05-settings'
  Choose 'set.assistant' 'Custom Command'; $c = Find 'set.command'
  $c.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue("pwsh -NoProfile -File `"$PSScriptRoot\fake-model.ps1`""); $c.SetFocus(); Keys '{ENTER}'; Start-Sleep 2; Shot '06-settings-assistant'; Keys '{ESC}'; Find 'draft' | Out-Null
}
Step 'Another point of view' {
  Focus-Draft; Keys '^1'; Find 'card' | Out-Null; Find 'card.keep' 40 | Out-Null; Shot '07-point-of-view'
  $before = @(Drafts)[0]; Press 'card.keep'; Gone 'card'; Check (@(Drafts)[0] -ceq $before) 'keeping a note leaves the draft as it was'; Shot '08-note-in-margin'
}
Step 'Extend, insert and undo' {
  Focus-Draft; $before = @(Drafts)[0]; Keys '^2'; Find 'card.insert' 40 | Out-Null; Shot '09-extend'; Press 'card.insert'; $clock = [Diagnostics.Stopwatch]::StartNew()
  Until { "$(@(Drafts)[0])".Contains('What does the kitchen sound like') } 'inserted by the writer''s own click' 10; "    in the file after $($clock.ElapsedMilliseconds) ms"
  Focus-Draft; Keys '^z'; $clock.Restart(); Until { "$(@(Drafts)[0])" -ceq $before } 'one undo takes it back' 10; "    in the file after $($clock.ElapsedMilliseconds) ms"
}
Step 'Ask, fact check, first reader' {
  Focus-Draft; Keys '^3'; Find 'card.keep' 40 | Out-Null; Shot '10-fact-check'; Keys '{ESC}'; Gone 'card'
  Keys '^k'; Find 'lens.ask.field' | Out-Null; Keys 'Whose cup was it?{ENTER}'; Find 'card.keep' 40 | Out-Null; Shot '11-ask'; Keys '{ESC}'
}
Step 'The dictionary' { Focus-Draft; Keys '^{HOME}{DOWN}{DOWN}{RIGHT}{RIGHT}{RIGHT}{RIGHT}{RIGHT}{RIGHT}^d'; Find 'word' | Out-Null; Shot '12-dictionary'; Keys '{ESC}' }
Step 'Find' { Focus-Draft; Keys '^f'; Find 'find.text' | Out-Null; Keys 'KETTLE'; Start-Sleep 1; Check ((Find 'find.count').Current.Name -match '^\d of 2$') "found both: $((Find 'find.count').Current.Name)"; Shot '13-find'; Keys '{ESC}'; Gone 'find.text' }
Step 'The story' { Focus-Draft; Keys '^+2'; Find 'story.panel' | Out-Null; Start-Sleep 12; Shot '14-story'; $b = Try-Find 'Mara. Sets out two cups by habit' -Name; if (-not $b) { $r = Try-Find 'story.catchup'; if ($r) { Press $r; Start-Sleep 8 }; $b = Find 'Mara. Sets out two cups by habit' -Name }; Press $b; Find 'story.back' | Out-Null; Shot '15-story-person' }
Step 'A drawing' { Focus-Draft; Keys '^{HOME}{DOWN}{DOWN}'; Keys '^+d'; Start-Sleep 8; Shot '16-strip' ; Check (@(Get-ChildItem -Recurse $library -Filter 'panels.json' | Where-Object Length -gt 100).Count -eq 1) 'the panel is filed with the piece' }
Step 'An agent' {
  $mcp = "$App/andthen-mcp.exe"; $env:ANDTHEN_AGENT = 'Scout'
  $s = & $mcp call get_state '{}' | Out-String; Check ($s -match 'The kettle') 'get_state sees the open piece'
  $s = & $mcp call leave_note '{"quote":"a small thing","text":"This is the line I would keep."}' | Out-String; Check ($s -match 'note_id') 'leave_note'
  $s = & $mcp call propose_edit '{"quote":"as if it were hot","replacement":"as if it burned","why":"Shorter."}' | Out-String; Check ($s -match 'note_id') 'propose_edit'
  $s = & $mcp call look_at_app '{}' | Out-String; Check ($s -match 'look-\d+') 'look_at_app'; Get-ChildItem "$library/Looks" -Filter *.png | Select-Object -First 1 | Copy-Item -Destination "$Out/17-look-at-app.png"
  Shot '18-agent-notes'
}
function Voices-In([string]$folder) { $f = "$folder/voice.json"; if (Test-Path $f) { try { @(Get-Content -Raw $f | ConvertFrom-Json) } catch { } } }
function Marks-At { $all = Windows | ForEach-Object { $_.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) } | Where-Object { $_.Current.AutomationId -like 'note.*' }; ($all | ForEach-Object { [math]::Round($_.Current.BoundingRectangle.Y) } | Sort-Object) -join ',' }
Step 'A voice note' {
  Focus-Draft; Keys '^{HOME}{DOWN}{DOWN}'; $was = @(Drafts)[0]; $script:here = (Get-ChildItem -Recurse -File "$library/Library" -Filter 'draft.md' | Where-Object { [IO.File]::ReadAllText($_.FullName) -ceq $was } | Select-Object -First 1).DirectoryName
  Keys '^+r'; Find 'voice.done' | Out-Null; Start-Sleep 6; Shot '47-speaking'; Keys '^+r'; Gone 'voice.done'; Shot '48-writing-it-down'
  Until { (Voices-In $here).text } 'the words were written down'; $n = (Voices-In $here)[0]; "    heard: $($n.text)"; Check ($n.text -match 'kettle' -and $n.text -match 'brother') 'and they are the right ones'
  Until { (Voices-In $here).tags } 'the assistant tagged it'; Check (((Voices-In $here)[0].tags -join ',') -ceq 'kettle,plot') 'with tidy tags'; Check ((Voices-In $here)[0].quote.StartsWith('The kettle had been on')) 'it stands beside its line'
  Until { (Test-Path "$here/voice/$($n.id).m4a") -and -not (Test-Path "$here/voice/$($n.id).wav") } 'the recording is kept as a small file'; "    $((Get-Item "$here/voice/$($n.id).m4a").Length) bytes for $([math]::Round($n.seconds, 1)) s"
  Check (@(Drafts)[0] -ceq $was) 'the draft is as it was'; $marks = Marks-At; "    marks at $marks"; Check ($marks -match ',') 'there are marks beside the page'; Press 'side'; Find "voice.play.$($n.id)" | Out-Null; Start-Sleep 1; Shot '49-sticky'; Check ((Marks-At) -eq $marks) 'they stay at their lines without the side'; Press 'side'; Start-Sleep 1; Check ((Marks-At) -eq $marks) 'and with it'
  Press "voice.$($n.id)"; $t = Find 'voice.text'; Shot '50-voice-open'; $t.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('The kettle is her brother''s.'); (Find 'voice.tags').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('kettle, Brother'); Press 'voice.insert'; Start-Sleep 1
  $v = (Voices-In $here)[0]; Check ($v.text -ceq 'The kettle is her brother''s.' -and ($v.tags -join ',') -ceq 'kettle,brother') 'the writer can put it right'; Check (@(Drafts)[0].Contains("noticed.`n`nThe kettle is her brother's.`n")) 'and put it in the draft'; Focus-Draft; Keys '^z'; Start-Sleep 1; Check (@(Drafts)[0] -ceq $was) 'one undo takes it back'
  Keys '^+3'; Find 'voice.list' | Out-Null; Press 'voice.tag.brother'; Shot '51-voice-list'; Press 'voice.tag.brother'
  Press "voice.play.list.$($n.id)"; Start-Sleep 1; Shot '52-playing'; Start-Sleep 2; "    after Play: $((Find "voice.play.list.$($n.id)").Current.Name)"
  $env:ANDTHEN_AGENT = 'Scout'; $s = & "$App/andthen-mcp.exe" call list_voice_notes '{}' | Out-String; Check ($s -match 'her brother') 'an agent can read it'; $s = & "$App/andthen-mcp.exe" call tag_voice_note "{`"voice_id`":`"$($n.id)`",`"tags`":`"plot`"}" | Out-String; Check (((Voices-In $here)[0].tags -join ',') -ceq 'plot') 'and sort it'
  Press "voice.$($n.id)"; Press 'voice.remove'; Until { (Voices-In $here)[0].status -eq 'dismissed' } 'it can be removed'; Press (Find 'Put Back' -Name); Until { (Voices-In $here)[0].status -eq 'open' } 'and put back'
  Keys '^+r'; Find 'voice.discard' | Out-Null; Start-Sleep 1; Press 'voice.discard'; Start-Sleep 1; Check (@(Voices-In $here).Count -eq 1 -and @(Get-ChildItem "$here/voice").Count -eq 1) 'Discard leaves nothing behind'
}
Step 'Voice notes from a Mac, and one cut short' {
  $id = [guid]::NewGuid().ToString(); $to = "$library/Library/$id"; New-Item -ItemType Directory "$to/voice" | Out-Null; $j = Get-Content -Raw "$here/project.json" | ConvertFrom-Json; $j.id = $id; $j.title = 'Said elsewhere'; $j | ConvertTo-Json -Depth 9 | Set-Content "$to/project.json"; [IO.File]::WriteAllText("$to/draft.md", "One line.`n`nAnother line.")
  Copy-Item "$PSScriptRoot/from-a-mac.m4a" "$to/voice/mac.m4a"; '[{"id":"mac","quote":"One line.","at":0,"seconds":1.5,"status":"open","created":788000000}]' | Set-Content "$to/voice.json"
  $b = [IO.File]::ReadAllBytes($said); foreach ($i in 40..43) { $b[$i] = 0 }; [IO.File]::WriteAllBytes("$to/voice/cut.wav", $b)
  Start-Sleep 6; & "$App/andthen-mcp.exe" call open_project "{`"id`":`"$id`"}" | Out-Null
  Until { $null -ne ((Voices-In $to) | Where-Object id -eq 'mac').text } 'a recording from a Mac can be read'; Until { ((Voices-In $to) | Where-Object id -eq 'cut').text -match 'kettle' } 'a recording the app was closed in is found and written down'; Until { (Test-Path "$to/voice/cut.m4a") -and -not (Test-Path "$to/voice/cut.wav") } 'and packed'; Shot '53-from-elsewhere'
  Keys '^+3'; Press 'voice.play.list.mac'; Start-Sleep 1; Press 'voice.mac'; Press 'voice.remove'; Until { (Get-Item "$to/voice/mac.m4a").Length -eq 0 } 'the sound of a removed note is wiped' 20
  Keys '^+1'; & "$App/andthen-mcp.exe" call open_project "{`"id`":`"$(Split-Path -Leaf $here)`"}" | Out-Null; Start-Sleep 1; Remove-Item -Recurse -Force $to
}
Step 'Pages' {
  foreach ($n in 'Exercise Book', 'Blue Screen', 'Typewriter', 'One Bit', 'Word Processor') { Keys '^,'; Choose 'set.page' $n; Keys '{ESC}'; Find 'draft' | Out-Null; Shot "20-page-$($n.ToLower().Replace(' ', '-'))" }
}
Step 'Dark' {
  Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' AppsUseLightTheme 0
  Start-Sleep 1; Keys '^,'; Start-Sleep 1; Shot '21-dark-settings'; Keys '{ESC}'; Start-Sleep 1; Shot '22-dark-writing'; Keys '^+f'; Shot '23-focus'; Keys '{ESC}'
}
Step 'History and versions' { Focus-Draft; Keys '^h'; Start-Sleep 2; Shot '24-history'; Keys '{ESC}' }
Step 'Google Drive, with a stand-in for Google' {
  Keys '^,'; Choose 'set.sync' 'Google Drive'; $c = Find 'drive.connect'
  if (Try-Find 'drive.client') { (Find 'drive.client').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('client'); (Find 'drive.secret').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('secret') }
  Press $c; Find 'drive.disconnect' 40 | Out-Null; for ($n = 0; $n -lt 40 -and -not (Get-Content -Raw "$library/prefs.json").Contains('"lastSync"'); $n++) { Start-Sleep -Milliseconds 500 }
  Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Front; Start-Sleep 1; Shot '30-drive'
  Check ((Get-Content -Raw "$library/prefs.json").Contains('"lastSync"')) 'the library was synced'; Check (-not (Select-String -Path "$library/*.json" -Pattern 'refresh|access"' -Quiet)) 'no sign-in is kept in a file'
  Press 'drive.disconnect'; Choose 'set.sync' 'Nothing'; Keys '{ESC}'
}
Step 'All writing' {
  Focus-Draft; Keys '^{END} She let it ring.'; Keys '^l'; if (-not (Try-Find 'next.field')) { Start-Sleep 1 }; Find 'next.field' | Out-Null; Shot '25-line-for-next-time'; Keys 'the neighbour knocks{ENTER}'
  Find 'new' | Out-Null; Start-Sleep 1; Keys '^n'; Find 'draft' | Out-Null; Keys 'A second piece, just begun.'; Start-Sleep 1; Keys '^l'; Find 'new' | Out-Null; Start-Sleep 2; Shot '26-drawer-dark'
  Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' AppsUseLightTheme 1; Start-Sleep 2; Shot '27-drawer'
}
Step 'Light and dark, again and again' {
  function Flip([int]$times) { for ($n = 0; $n -lt $times; $n++) { Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' AppsUseLightTheme ($n % 2); Start-Sleep -Milliseconds 900; if ($script:p.HasExited) { throw "The app ended with $($script:p.ExitCode) at change $n." } } }
  Flip 12; Keys '{ENTER}'; Find 'draft' | Out-Null; Flip 6; Keys '^,'; Find 'set.assistant' | Out-Null; Flip 6; Keys '{ESC}'; Find 'draft' | Out-Null; Keys '^l'; Start-Sleep 1; if (Try-Find 'next.field') { Keys '{ESC}' }; if (Try-Find 'draft') { Keys '^l' }; Find 'new' | Out-Null
}
Step 'Nothing is corrected behind the writer''s back' {
  if (-not (Try-Find 'draft')) { Keys '{ENTER}'; Find 'draft' | Out-Null }; Focus-Draft; Keys '^{END}{ENTER}{ENTER}'
  foreach ($w in 'The', 'neighbour', 'liked', 'the', 'colour', 'of', 'teh', 'harbour', 'recieved.') { Keys "$w " }
  Start-Sleep 1; Check (((Drafts) -join '|').Contains('The neighbour liked the colour of teh harbour recieved. ')) 'the words stay as typed'; Shot '31-own-spelling'
}
Step 'By keyboard alone' {
  Focus-Draft; Keys '{F6}'; $f = $A::FocusedElement.Current; Check ($f.AutomationId -like 'lens.*') "F6 goes to the lens bar: $($f.AutomationId)"; Keys '{F6}{F6}'; Check ($A::FocusedElement.Current.AutomationId -eq 'draft') 'and comes round to the page'
}
Step 'The end, and not yet' {
  function Piece { Get-ChildItem "$library/Library" -Directory | Where-Object { (Test-Path "$($_.FullName)/draft.md") -and [IO.File]::ReadAllText("$($_.FullName)/draft.md").Contains('Mara set out two cups') } | ForEach-Object { Get-Content -Raw "$($_.FullName)/project.json" | ConvertFrom-Json } | Select-Object -First 1 }
  $id = (Piece).id; $env:ANDTHEN_AGENT = 'Scout'; Start-Sleep 6; & "$App/andthen-mcp.exe" call open_project "{`"id`":`"$id`"}" | Out-Null; Start-Sleep 2; Keys '^+1'; Start-Sleep 1; Find 'lens.pov' | Out-Null; $was = (Drafts) -join '|'; $notes = (Get-ChildItem -Recurse "$library/Library/$id" -Filter 'notes.json' | Get-FileHash).Hash
  function Mark([string]$what) { Press 'more'; Press (Find $what -Name); Start-Sleep 3 }
  Mark 'Mark as Finished'; Find 'end.reopen' | Out-Null; Shot '40-the-end'; $j = Piece; Check ($j.finished -and $null -ne $j.ended) 'the piece is finished, with its day'; Check (-not (Try-Find 'lens.pov')) 'the lens bar is gone'; Check (-not (Try-Find 'end.title')) 'a piece with a name is not asked for one'
  Check (@(Windows | ForEach-Object { $_.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) } | Where-Object { $_.Current.AutomationId -like 'note.*' }).Count -eq 0) 'the margin is clear'
  Check ((Get-ChildItem -Recurse "$library/Library/$id" -Filter 'notes.json' | Get-FileHash).Hash -eq $notes) 'the notes are kept'
  Keys '^+2'; Start-Sleep 1; Shot '41-the-end-below-the-text'; Keys '^+1'; Start-Sleep 1
  Press 'end.reopen'; Find 'lens.pov' | Out-Null; $j = Piece; Check (-not $j.finished -and $null -eq $j.ended) 'Keep Writing undoes it'; Check (((Drafts) -join '|') -ceq $was) 'no word changed'; Shot '42-not-yet'
  Keys '^n'; Start-Sleep 1; Focus-Draft; Keys 'Short, and over.'; Start-Sleep 1; Mark 'Mark as Finished'; $t = Find 'end.title'; $t.SetFocus(); Keys 'A very short one{ENTER}'; Gone 'end.title'; Check ((Text-Of (Find 'title')) -eq 'A very short one') 'an untitled piece is asked for its name'; Press 'end.reopen'
}
Step 'A page for each piece' {
  $n = "$library/Library"; function Paper-Of([string]$words) { Get-ChildItem $n -Directory | Where-Object { (Test-Path "$($_.FullName)/draft.md") -and [IO.File]::ReadAllText("$($_.FullName)/draft.md").Contains($words) } | ForEach-Object { (Get-Content -Raw "$($_.FullName)/project.json" | ConvertFrom-Json).paper } | Select-Object -First 1 }
  Find 'draft' | Out-Null; Keys '^,'; Choose 'set.page' 'Blue Screen'; Keys '{ESC}'; Find 'draft' | Out-Null; Start-Sleep 1; Check ((Paper-Of 'Short, and over.') -eq 'bluescreen') 'the page is kept with the piece'; Check ((Paper-Of 'Mara set out two cups') -eq 'office') 'the other piece keeps its own'
  Keys '^l'; Start-Sleep 1; if (Try-Find 'next.field') { Keys '{ESC}' }; if (Try-Find 'draft') { Keys '^l' }; Find 'new' | Out-Null; Start-Sleep 2; Shot '43-pages-in-the-library'
  $id = Get-ChildItem $n -Directory | Where-Object { (Test-Path "$($_.FullName)/draft.md") -and [IO.File]::ReadAllText("$($_.FullName)/draft.md").Contains('Mara set out two cups') } | Select-Object -First 1 -ExpandProperty Name; Press "piece.$id"; Find 'draft' | Out-Null; Start-Sleep 1; Shot '44-its-own-page'; Check ((Get-Content -Raw "$library/prefs.json" | ConvertFrom-Json).paper -eq 'office') 'it opens on its own page'
}
Step 'Empty pages do not pile up' {
  $dirs = { @(Get-ChildItem "$library/Library" -Directory).Count }; Keys '^n'; Start-Sleep 1; $one = & $dirs; Keys '^n'; Start-Sleep 1; Keys '^l'; Find 'new' | Out-Null; Start-Sleep 1; Keys '^n'; Find 'draft' | Out-Null; Check ((& $dirs) -eq $one) 'New uses the empty page again'
  Keys '^l'; Find 'new' | Out-Null; Start-Sleep 2; Check (-not (Try-Find 'Untitled Story' -Name)) 'and the library does not show it'; Keys '{ENTER}'; Find 'draft' | Out-Null
}
Step 'A long book' {
  $from = Get-ChildItem "$library/Library" -Directory | Where-Object { Test-Path "$($_.FullName)/draft.md" } | Select-Object -First 1; $id = [guid]::NewGuid().ToString(); $to = "$library/Library/$id"; New-Item -ItemType Directory $to | Out-Null
  $j = Get-Content -Raw "$($from.FullName)/project.json" | ConvertFrom-Json; $j.id = $id; $j.title = 'A long book'; $j | ConvertTo-Json -Depth 9 | Set-Content "$to/project.json"
  $b = [Text.StringBuilder]::new(); foreach ($c in 1..40) { [void]$b.Append("# Chapter $c`n`n"); foreach ($q in 1..40) { [void]$b.Append("$first It was *late*, and nobody in the house had thought to look at the clock since the rain began, or to ask who was still out.`n`n") } }; [IO.File]::WriteAllText("$to/draft.md", $b.ToString())
  $env:ANDTHEN_AGENT = 'Scout'; Start-Sleep 6; $t = Get-Date; "    -- opening" | Add-Content $env:ANDTHEN_TIMES; & "$App/andthen-mcp.exe" call open_project "{`"id`":`"$id`"}" | Out-Null; "    opened after $([int]((Get-Date) - $t).TotalMilliseconds) ms"
  Start-Sleep 3; Focus-Draft; Keys '^{HOME}{DOWN}{DOWN}{END}'; $t = Get-Date; [System.Windows.Forms.SendKeys]::SendWait(' These words were added in the middle of a very long book, one after another.'); Focus-Draft
  for ($n = 0; $n -lt 100 -and -not [IO.File]::ReadAllText("$to/draft.md").Contains('one after another.'); $n++) { Start-Sleep -Milliseconds 100 }
  $ms = [int]((Get-Date) - $t).TotalMilliseconds; "    76 letters in $ms ms, in $((Find 'count').Current.Name)"; Shot '32-long-book'; Check ($ms -lt 8000) 'typing keeps up'
}
Step 'A screenplay' {
  if (Try-Find 'draft') { Keys '^l'; Start-Sleep 1; if (Try-Find 'next.field') { Keys '{ESC}' }; if (Try-Find 'draft') { Keys '^l' } }; (Find 'new').SetFocus(); Keys '%{DOWN}'; Start-Sleep 1; Shot '33-kinds'; Press (Find 'Screenplay' -Name); Find 'draft' | Out-Null; Focus-Draft
  Keys 'INT. KITCHEN - NIGHT{ENTER}{ENTER}The kettle boils. MARA does not look at it.{ENTER}{ENTER}MARA{ENTER}{(}to nobody{)}{ENTER}You could have rung.{ENTER}{ENTER}CUT TO:'; Start-Sleep 2; Shot '33-screenplay'
  $f = @(Get-ChildItem -Recurse "$library/Library" -Filter 'draft.fountain'); Check ($f.Count -eq 1 -and [IO.File]::ReadAllText($f[0].FullName) -eq "INT. KITCHEN - NIGHT`n`nThe kettle boils. MARA does not look at it.`n`nMARA`n(to nobody)`nYou could have rung.`n`nCUT TO:") 'it is kept as Fountain'
}
Step 'A copy out, and a draft in' {
  $files = Join-Path ([IO.Path]::GetTempPath()) "files-$PID"; New-Item -ItemType Directory $files | Out-Null
  Focus-Draft; Keys '^+s'; Start-Sleep 3; Shot '34-save-a-copy'; [System.Windows.Forms.SendKeys]::SendWait("^a$files\kitchen.fountain{ENTER}"); for ($n = 0; $n -lt 40 -and -not (Test-Path "$files\kitchen.fountain"); $n++) { Start-Sleep -Milliseconds 250 }
  Start-Sleep 1; Check ((Test-Path "$files\kitchen.fountain") -and [IO.File]::ReadAllText("$files\kitchen.fountain").StartsWith('INT. KITCHEN')) 'the copy holds the words'
  [IO.File]::WriteAllText("$files\old draft.md", "# From a drawer`r`n`r`nThis was written somewhere else.`r`n"); $before = @(Drafts).Count
  Focus-Draft; Keys '^o'; Start-Sleep 5; [System.Windows.Forms.SendKeys]::SendWait('%n'); Start-Sleep 1; [System.Windows.Forms.SendKeys]::SendWait("^a$files\old draft.md"); Start-Sleep 1; Shot '34-open-a-file'; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}'); for ($n = 0; $n -lt 40 -and @(Drafts).Count -eq $before; $n++) { Start-Sleep -Milliseconds 250 }
  Start-Sleep 1; Check (((Drafts) -join '|').Contains("# From a drawer`n`nThis was written somewhere else.")) 'the old draft came in, with plain line ends'; Shot '35-brought-in'
}
Step 'At 150 per cent' {
  "    $([W.S]::Scale(2))"; Start-Sleep 3; try { Find 'draft' | Out-Null; Shot '36-larger'; Keys '^,'; Find 'set.assistant' | Out-Null; Shot '37-larger-settings'; Keys '{ESC}'; Find 'draft' | Out-Null } finally { "    $([W.S]::Scale(0))"; Start-Sleep 2 }
}
Step 'It comes back where it was' {
  $t = Try-Find 'draft'; if (-not $t) { Keys '{ENTER}'; Find 'draft' | Out-Null }; Close-App; Start-App; Find 'draft' 30 | Out-Null; Shot '28-again'
}
Step 'After a crash' { Focus-Draft; Keys '^{END} Last words.'; Start-Sleep 1; $script:p.Kill(); $script:p.WaitForExit(); Check ((Drafts) -join '' -match 'Last words\.') 'the last words are on disk'; Start-App; Find 'draft' 30 | Out-Null; Find 'Show History' -Name | Out-Null; Shot '29-after-a-crash' }
Step 'Typing in the empty library' {
  Close-App; $env:ANDTHEN_HOME = "$library-empty"; New-Item -ItemType Directory "$library-empty" | Out-Null; '{"chosenPaper":true,"beginning":5}' | Set-Content "$library-empty/prefs.json"
  foreach ($round in 1..3) {
    if (Test-Path "$library-empty/Library") { Remove-Item -Recurse -Force "$library-empty/Library" }; if ($round -gt 1) { $o = Get-Content -Raw "$library-empty/prefs.json" | ConvertFrom-Json; $o.openPiece = $null; $o | ConvertTo-Json -Depth 9 | Set-Content "$library-empty/prefs.json" }
    Start-App; Find 'drawer.first' 40 | Out-Null; Start-Sleep 1; if ($round -eq 1) { Shot '45-empty-library' }
    Front; if ($round -eq 3) { foreach ($c in 'A cat sat by the door.'.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait("$c"); Start-Sleep -Milliseconds 70 } } else { [System.Windows.Forms.SendKeys]::SendWait('A cat sat by the door.') }
    Find 'draft' | Out-Null; Start-Sleep 2; $t = @(Get-ChildItem -Recurse "$library-empty/Library" -Filter 'draft.md' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }); Check ($t.Count -eq 1 -and $t[0] -ceq 'A cat sat by the door.') "every key in order: '$($t -join '|')'"; if ($round -eq 1) { Shot '46-typed-into-it' }; Close-App
  }
  Check (-not (Test-Path "$library-empty/errors.log")) 'nothing went wrong on the way'; $env:ANDTHEN_HOME = $library; Start-App; Find 'draft' 30 | Out-Null
}
Step 'Closing' { Close-App; Check (-not (Test-Path "$library/errors.log")) 'nothing went wrong on the way' }

if ($script:p -and -not $script:p.HasExited) { $script:p.Kill() }
Stop-Process $google -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -File $library -ErrorAction SilentlyContinue | ForEach-Object { "$($_.FullName.Substring($library.Length)) $($_.Length)" }
foreach ($f in 'errors.log', 'prefs.json') { if (Test-Path "$library/$f") { "--- $f"; Get-Content -Raw "$library/$f" } }
if (Test-Path $env:ANDTHEN_TIMES) { "--- times"; $w = Get-Content $env:ANDTHEN_TIMES; $o = [array]::IndexOf($w, "    -- opening"); if ($o -ge 0) { $w[$o..($w.Count - 1)] | Select-Object -First 40 } }
"$($failed.Count) of the steps failed."; $failed | ForEach-Object { "  $_" }
if ($failed.Count) { exit 1 }
