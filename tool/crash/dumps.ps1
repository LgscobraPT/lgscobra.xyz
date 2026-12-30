param([switch]$Prepare)
$dir = 'C:\dumps'
if ($Prepare) {
  $key = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\lgscobra.exe'
  New-Item $key -Force | Out-Null
  New-Item $dir -ItemType Directory -Force | Out-Null
  New-ItemProperty $key DumpFolder -Value $dir -PropertyType ExpandString -Force | Out-Null
  New-ItemProperty $key DumpType -Value 2 -PropertyType DWord -Force | Out-Null
  exit 0
}
Start-Sleep 5
"--- event log"
Get-WinEvent -FilterHashtable @{LogName='Application'; StartTime=(Get-Date).AddMinutes(-20)} -ErrorAction SilentlyContinue |
  Where-Object { $_.Message -match 'lgscobra' } | Select-Object -First 6 | ForEach-Object { $_.TimeCreated; $_.Message }
"--- dumps"
Get-ChildItem $dir | Format-Table Name, Length
$cdb = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64\cdb.exe' -ErrorAction SilentlyContinue
"cdb: $cdb"
$dump = Get-ChildItem $dir\*.dmp | Select-Object -First 1
if ($cdb -and $dump) {
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest 'https://github.com/edde746/flutter-plezy/releases/download/windows-v3.47.1%2B2/flutter-plezy-windows-3.47.1.zip' -OutFile engine.zip
  New-Item C:\pdb -ItemType Directory -Force | Out-Null
  tar -xf engine.zip -C C:\pdb windows-x64-release/flutter_windows.dll.pdb
  & $cdb.FullName -z $dump.FullName -y 'C:\pdb\windows-x64-release;srv*C:\sym*https://msdl.microsoft.com/download/symbols' -c '.lastevent; .ecxr; r; kn 60; u @rip-50 L24; ub @$ra L12; lm m flutter_windows; lm m lgscobra; lm m app; ~*kn 14; q' 2>&1 | Select-Object -First 420
}
exit 0
