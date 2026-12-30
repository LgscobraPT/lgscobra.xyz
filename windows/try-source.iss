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
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs; Check: not Unpacked
; What PrepareToInstall unpacked, in a folder that is really called {app}.
Source: "{tmp}\{{app}\*"; DestDir: "{app}"; Flags: external ignoreversion recursesubdirs; Check: Unpacked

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
Filename: "{app}\lgscobra.exe"; Parameters: "--updated"; Flags: nowait skipifnotsilent; Check: Relaunch

[Code]
var
  HandedOver, FilesUnpacked, Installed: Boolean;

// The app passes /relaunch=yes when it updates itself. Nothing of Setup is to
// be seen then: the app closes, and comes back as the new version.
function Relaunch: Boolean;
begin
  Result := ExpandConstant('{param:relaunch|no}') = 'yes';
end;

function Unpacked: Boolean;
begin
  Result := FilesUnpacked;
end;

// Up to 2.46.0 the app asks for /SILENT, which still shows a window with the
// progress. Setup starts itself again without one.
function InitializeSetup: Boolean;
var
  Code: Integer;
begin
  Log('TAIL ' + GetCmdTail);
  Log('POS ' + IntToStr(Pos('/VERYSILENT', Uppercase(GetCmdTail))));
  if Relaunch then Log('RELAUNCH');
  if Exec(ExpandConstant('{cmd}'), '/c echo hello', '', SW_HIDE, ewWaitUntilTerminated, Code) then Log('CMD yes ' + IntToStr(Code)) else Log('CMD no ' + IntToStr(Code));
  Log('EXE ' + ExpandConstant('{srcexe}'));
  HandedOver := Relaunch and (Pos('/VERYSILENT', Uppercase(GetCmdTail)) = 0) and
    Exec(ExpandConstant('{srcexe}'), '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /relaunch=yes',
      '', SW_SHOWNORMAL, ewNoWait, Code);
  Log('CODE ' + IntToStr(Code));
  Result := not HandedOver;
end;

// Unpacking takes the longest, so the app stays open for it. The file
// "unpacked" tells it to close (lib/services/update_service.dart), and only the
// copying is left to do while it is gone.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Waited: Integer;
begin
  Result := '';
  Waited := 0;
  if not Relaunch then Exit;
  ExtractTemporaryFiles('{app}\*');
  FilesUnpacked := True;
  // Keeps the app from being opened halfway (windows/runner/main.cpp).
  CreateMutex('xyz.lgscobra.Updating');
  SaveStringToFile(ExpandConstant('{src}\unpacked'), '', False);
  // One that is still open after this is closed by /CLOSEAPPLICATIONS.
  while CheckForMutexes('xyz.lgscobra.SingleInstance') and (Waited < 20000) do begin
    Sleep(50);
    Waited := Waited + 50;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then Installed := True;
end;

// An update that failed must not leave anyone without the app.
procedure DeinitializeSetup;
var
  Code: Integer;
begin
  if Relaunch and not HandedOver and not Installed then
    Exec(AddBackslash(WizardDirValue) + 'lgscobra.exe', '--updated', '', SW_SHOWNORMAL, ewNoWait, Code);
end;
