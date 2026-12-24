; The Windows installer. packaging/windows.ps1 runs it with the version and the output folder.
[Setup]
AppId={{6F0B0C1E-5B0B-4B43-9C0A-3D2A6C7E51F4}
AppName=Shinku
AppVersion={#Version}
AppVerName=Shinku {#Version}
AppPublisher=Shinku
AppPublisherURL=https://github.com/denizguzel/shinku
VersionInfoVersion={#Version}
; For the current user by default, so it needs no administrator.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
DefaultDirName={autopf}\Shinku
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\assets\shinku.ico
UninstallDisplayIcon={app}\Shinku.exe
WizardStyle=modern
SolidCompression=yes
OutputBaseFilename=Shinku-{#Version}-windows-x64-setup

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "..\dist\*"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Shinku"; Filename: "{app}\Shinku.exe"
Name: "{autodesktop}\Shinku"; Filename: "{app}\Shinku.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Shinku.exe"; Description: "{cm:LaunchProgram,Shinku}"; Flags: nowait postinstall skipifsilent
