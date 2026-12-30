# Temporary: a server with made-up films, and the app signed in to it.
param([switch]$ServerOnly)
$ProgressPreference = 'SilentlyContinue'
$base = 'https://repo.jellyfin.org/files/server/windows/latest-stable/amd64/'
$name = ([regex]::Matches((Invoke-WebRequest $base).Content, 'jellyfin_[0-9.]+-amd64\.zip') | Select-Object -First 1).Value
"Server: $name"
Invoke-WebRequest "$base$name" -OutFile C:\jf.zip
New-Item C:\jf -ItemType Directory -Force | Out-Null
tar -xf C:\jf.zip -C C:\jf
$exe = Get-ChildItem C:\jf -Recurse -Filter jellyfin.exe | Select-Object -First 1
"Exe: $($exe.FullName)"
Start-Process $exe.FullName -ArgumentList '--datadir', 'C:\jfdata' -WorkingDirectory $exe.DirectoryName -RedirectStandardOutput C:\jf.log -RedirectStandardError C:\jf.err
python tool/crash/server.py C:/media
if ($LASTEXITCODE -ne 0) { Get-Content C:\jf.log -Tail 60; Get-Content C:\jf.err -Tail 20; throw 'No server' }
if ($ServerOnly) { exit 0 }
python tool/crash/signin_home.py "$PWD\app\lgscobra.exe"
exit $LASTEXITCODE
