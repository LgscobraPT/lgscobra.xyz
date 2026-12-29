; Per-user installer: no administrator prompt. Built by .github/workflows/release.yml.
[Setup]
AppId={{5E0B6B0C-6E0F-4B53-9B0E-1C6A2A7D9F41}
AppName=lgscobra.xyz
AppVersion={#Version}
AppPublisher=lgscobra
AppPublisherURL=https://lgscobra.xyz
DefaultDirName={autopf}\lgscobra.xyz
DefaultGroupName=lgscobra.xyz
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\lgscobra.exe
OutputDir=..
OutputBaseFilename=lgscobra-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{group}\lgscobra.xyz"; Filename: "{app}\lgscobra.exe"
Name: "{autodesktop}\lgscobra.xyz"; Filename: "{app}\lgscobra.exe"; Tasks: desktopicon

[Registry]
; lgscobra:// links, such as an invite to a Watch Together room.
Root: HKCU; Subkey: "Software\Classes\lgscobra"; ValueType: string; ValueData: "URL:lgscobra.xyz"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\lgscobra"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\lgscobra\DefaultIcon"; ValueType: string; ValueData: "{app}\lgscobra.exe,0"
Root: HKCU; Subkey: "Software\Classes\lgscobra\shell\open\command"; ValueType: string; ValueData: """{app}\lgscobra.exe"" ""%1"""

[Run]
Filename: "{app}\lgscobra.exe"; Description: "{cm:LaunchProgram,lgscobra.xyz}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\lgscobra.exe"; Flags: nowait skipifnotsilent; Check: Relaunch

[Code]
// The app passes /relaunch=yes when it updates itself, and closes meanwhile.
function Relaunch: Boolean;
begin
  Result := ExpandConstant('{param:relaunch|no}') = 'yes';
end;
