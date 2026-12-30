# Temporary: a Jellyfin with an open film on it (Sintel, Blender Foundation, CC BY).
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
New-Item C:\jf, C:\ff, C:\media -ItemType Directory -Force | Out-Null
Invoke-WebRequest 'https://repo.jellyfin.org/files/server/windows/stable/v10.11.11/amd64/jellyfin_10.11.11-amd64.zip' -OutFile C:\jf.zip
tar -xf C:\jf.zip -C C:\jf
Invoke-WebRequest 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-n8.1-latest-win64-gpl-8.1.zip' -OutFile C:\ff.zip
tar -xf C:\ff.zip -C C:\ff
$ffmpeg = (Get-ChildItem C:\ff -Recurse -Filter ffmpeg.exe | Select-Object -First 1).FullName
"ffmpeg: $ffmpeg"
try {
  Invoke-WebRequest 'https://download.blender.org/durian/trailer/sintel_trailer-1080p.mp4' -OutFile C:\trailer.mp4
} catch { "No trailer: $_" }
python tool/pausecheck/media.py $ffmpeg C:\media
if ($LASTEXITCODE -ne 0) { throw 'No film' }
$exe = Get-ChildItem C:\jf -Recurse -Filter jellyfin.exe | Select-Object -First 1
Start-Process $exe.FullName -ArgumentList '--datadir', 'C:\jfdata', '--ffmpeg', $ffmpeg -WorkingDirectory $exe.DirectoryName -RedirectStandardOutput C:\jf.log -RedirectStandardError C:\jf.err
python tool/pausecheck/server.py C:\media
if ($LASTEXITCODE -ne 0) { Get-Content C:\jf.log -Tail 60; Get-Content C:\jf.err -Tail 20; throw 'No server' }
