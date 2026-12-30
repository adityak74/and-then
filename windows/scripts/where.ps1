# Says where the app fell, from the dumps drive.ps1 has Windows keep.
$dumps = Join-Path ([IO.Path]::GetTempPath()) 'andthen-dumps'
# One that hangs leaves nothing, so it is asked for.
Get-Process AndThen -ErrorAction SilentlyContinue | ForEach-Object { "still running: $($_.Id), answering: $($_.Responding)" }
$cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"
foreach ($d in Get-ChildItem $dumps -Filter *.dmp | Sort-Object LastWriteTime | Select-Object -First 3) {
  "--- $($d.Name), debugger: $(Test-Path $cdb)"
  if (Test-Path $cdb) { & $cdb -z $d.FullName -y "srv*$dumps\symbols*https://msdl.microsoft.com/download/symbols" -c '!analyze -v; .ecxr; kc 60; q' 2>&1 | Where-Object { $_ -notmatch 'NatVis|^\s*(Key|Value) ' } | Select-Object -Last 200 }
  Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 2 } -MaxEvents 4 -ErrorAction SilentlyContinue | ForEach-Object Message
}
