; Client Manager - Windows installer (Inno Setup 6).
;
; Packages the Flutter release folder. Built by .github/workflows/release.yml:
;   ISCC.exe /DAppVersion=1.2.3 windows\installer\client_manager.iss
; Output: dist\ClientManager-Setup.exe
;
; Installs per user (no admin rights), so the app can update itself by
; running a new setup silently: /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
; /CLOSEAPPLICATIONS closes the app, installs over it and starts it again.

#ifndef AppVersion
  #error Pass the version: ISCC.exe /DAppVersion=X.Y.Z client_manager.iss
#endif

#define AppName "Client Manager"
#define AppExe "eam_platform.exe"
#define Publisher "Digital Machinery Equipment"
; Windows remembers icons by file name, so an update kept showing the old one.
; Give this a new name whenever app_icon.ico changes.
#define IconFile "client_manager_m.ico"
#define Source "..\..\build\windows\x64\runner\Release"

[Setup]
; Never change AppId: Windows uses it to find the installed app on update.
AppId={{D781F70F-3881-4EEA-BD82-2BD02D9E9DF4}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#Publisher}
VersionInfoVersion={#AppVersion}
VersionInfoCompany={#Publisher}
VersionInfoProductName={#AppName}
DefaultDirName={localappdata}\Programs\Client Manager
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\dist
OutputBaseFilename=ClientManager-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
; Makes Explorer redraw its icons after the install.
ChangesAssociations=yes
RestartApplications=no
MinVersion=10.0

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; The whole release folder: the exe, flutter_windows.dll, plugin DLLs and data\.
Source: "{#Source}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\runner\resources\app_icon.ico"; DestDir: "{app}"; DestName: "{#IconFile}"; Flags: ignoreversion

[InstallDelete]
; Files an older version had that the new one no longer ships.
Type: filesandordirs; Name: "{app}\data"

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"; IconFilename: "{app}\{#IconFile}"
Name: "{group}\{cm:UninstallProgram,{#AppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; IconFilename: "{app}\{#IconFile}"; Tasks: desktopicon

[Registry]
; Start with Windows, hidden in the tray, so notifications arrive while the
; window is closed. Removed on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#AppName}"; ValueData: """{app}\{#AppExe}"" --hidden"; Flags: uninsdeletevalue

[Run]
; A normal install offers to start the app; a silent update starts it again.
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#AppExe}"; Flags: nowait skipifnotsilent
