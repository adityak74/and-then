; A per-user installer: it asks for no administrator and touches nothing outside the person's own folders.
; Your writing is in %LOCALAPPDATA%\And Then. Neither installing nor removing the app touches it.
#ifndef Version
  #define Version "0.1.4"
#endif
[Setup]
AppId={{6C7D9A54-0C1B-4B4F-9B53-7F6F0B7B8A21}
AppName=And Then
AppVersion={#Version}
VersionInfoVersion={#Version}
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
#ifdef Quick
Compression=none
#else
Compression=lzma2/max
#endif
SolidCompression=yes
; Windows would close the small program an agent talks through with a Ctrl+C that its whole terminal hears. It is left alone instead; see PrepareToInstall.
CloseApplications=no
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
; After an update from inside the app, which passes /REOPEN=1 and its own number as /AFTER.
Filename: "{app}\AndThen.exe"; Flags: nowait; Check: Reopen
[Code]
function OpenProcess(Access: DWORD; Inherit: BOOL; Id: DWORD): THandle; external 'OpenProcess@kernel32.dll stdcall';
function WaitForSingleObject(H: THandle; Ms: DWORD): DWORD; external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(H: THandle): BOOL; external 'CloseHandle@kernel32.dll stdcall';
function Reopen: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:REOPEN|0}') = '1');
end;
{ The copy that started this may still be putting the last words on disk. }
{ The name comes from Program.cs, for a library in its usual place. }
function Closed: Boolean;
begin
  Result := True;
  while Result and CheckForMutexes('AndThen-E3B0C44298FC1C14') do
    Result := SuppressibleMsgBox('And Then is open. Please close it, then choose OK.', mbInformation, MB_OKCANCEL, IDCANCEL) = IDOK;
end;
function InitializeUninstall: Boolean;
begin
  Result := Closed;
end;
{ A program that is running cannot be replaced, but it can be given another name. It goes on with the old files, and the next installation clears them away. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var F: TFindRec; Folder, Mark: String;
begin
  Folder := ExpandConstant('{app}\');
  Mark := 'old-' + GetDateTimeString('yyyymmddhhnnss', #0, #0) + '-';
  if FindFirst(Folder + '*', F) then try
    repeat
      if (F.Attributes and FILE_ATTRIBUTE_DIRECTORY = 0) and (Pos('unins', F.Name) <> 1) and not DeleteFile(Folder + F.Name) and (Pos('old-', F.Name) <> 1) then
        if not RenameFile(Folder + F.Name, Folder + Mark + F.Name) then Result := F.Name + ' is in use. Close the program that uses it, then try again.';
    until not FindNext(F);
  finally
    FindClose(F);
  end;
end;
function InitializeSetup: Boolean;
var H: THandle; Id: Integer;
begin
  Result := True;
  Id := StrToIntDef(ExpandConstant('{param:AFTER|0}'), 0);
  if Id > 0 then begin
    H := OpenProcess($00100000, False, Id);
    if H <> 0 then begin
      Result := WaitForSingleObject(H, 60000) = 0;
      CloseHandle(H);
    end;
  end;
  Result := Result and Closed;
end;
