; A per-user installer: it asks for no administrator and touches nothing outside the person's own folders.
; Your writing is in %LOCALAPPDATA%\And Then. Neither installing nor removing the app touches it.
#ifndef Version
  #define Version "0.1.0"
#endif
[Setup]
AppId={{6C7D9A54-0C1B-4B4F-9B53-7F6F0B7B8A21}
AppName=And Then
AppVersion={#Version}
AppVerName=And Then {#Version}
AppPublisher=And Then
AppPublisherURL=https://github.com/adityak74/and-then
DefaultDirName={localappdata}\Programs\And Then
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
OutputDir={#To}
OutputBaseFilename=And-Then-{#Version}-windows-x64-setup
SetupIconFile=..\App\AndThen.ico
UninstallDisplayIcon={app}\AndThen.exe
WizardStyle=modern dynamic
Compression=lzma2/max
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
[Files]
Source: "{#From}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[InstallDelete]
Type: filesandordirs; Name: "{app}\*"
[Icons]
Name: "{userprograms}\And Then"; Filename: "{app}\AndThen.exe"
Name: "{userdesktop}\And Then"; Filename: "{app}\AndThen.exe"; Tasks: desktop
[Tasks]
Name: desktop; Description: "Put And Then on the desktop"; Flags: unchecked
[Run]
Filename: "{app}\AndThen.exe"; Description: "Start And Then"; Flags: nowait postinstall skipifsilent
