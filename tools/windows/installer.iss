; Compile using tools/build_installer.py. Runtime/account data is deliberately outside {app}.
#ifndef StageDir
  #error StageDir is required
#endif
#ifndef OutputDir
  #error OutputDir is required
#endif
#ifndef PackageVersion
  #define PackageVersion "0.3.0"
#endif

[Setup]
AppId={{B1E79361-63A8-44DC-B36B-36FCD44E734C}
AppName=BAR Community Lobby (Test)
AppVersion={#PackageVersion}
AppPublisher=BAR-lobby-test community project
AppPublisherURL=https://github.com/jehalvar/BAR-lobby-test
AppSupportURL=https://github.com/jehalvar/BAR-lobby-test/issues
DefaultDirName={localappdata}\Programs\BAR-lobby-test
DefaultGroupName=BAR Community Lobby
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
Compression=lzma2/fast
SolidCompression=yes
OutputDir={#OutputDir}
OutputBaseFilename=BAR-Community-Lobby-Setup-{#PackageVersion}
UninstallDisplayIcon={app}\BAR-lobby-test.exe
AppMutex=Local\BARLobbyTest-InstalledLauncher
CloseApplications=no
RestartApplications=no
InfoBeforeFile={#StageDir}\INSTALL-INFO.txt
Uninstallable=yes
SetupLogging=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked

[Files]
Source: "{#StageDir}\BAR-lobby-test.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\support\*"; DestDir: "{app}\support"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\notices\*"; DestDir: "{app}\notices"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\source\*"; DestDir: "{app}\source"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\INSTALL-INFO.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\installed-community-lobby.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\BAR Community Lobby"; Filename: "{app}\BAR-lobby-test.exe"; WorkingDir: "{app}"
Name: "{group}\Uninstall BAR Community Lobby"; Filename: "{uninstallexe}"
Name: "{autodesktop}\BAR Community Lobby"; Filename: "{app}\BAR-lobby-test.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\BAR-lobby-test.exe"; Description: "Launch BAR Community Lobby"; Flags: nowait postinstall skipifsilent

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  FindRec: TFindRec;
  Marker: AnsiString;
  HasFiles: Boolean;
begin
  Result := '';
  HasFiles := False;
  if FindFirst(AddBackslash(ExpandConstant('{app}')) + '*', FindRec) then
  begin
    try
      repeat
        if (FindRec.Name <> '.') and (FindRec.Name <> '..') then HasFiles := True;
      until not FindNext(FindRec);
    finally
      FindClose(FindRec);
    end;
  end;
  if HasFiles then
  begin
    if not LoadStringFromFile(ExpandConstant('{app}\installed-community-lobby.txt'), Marker) then
      Result := 'Choose an empty folder for this community lobby. Do not select your official BAR installation.'
    else if Trim(String(Marker)) <> 'BAR-lobby-test installer v1' then
      Result := 'This folder belongs to a different application. Choose an empty folder.';
  end;
end;
