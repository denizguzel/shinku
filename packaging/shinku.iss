; Shinku per-user installer (Inno Setup 6 or 7) — follows the Handcut Windows installer standard
; (see handcut-sh/.github/templates/handcut-windows.iss).
; packaging/windows.ps1 runs ISCC with /DVersion=<version> and /O<release>.
[Setup]
AppId={{6F0B0C1E-5B0B-4B43-9C0A-3D2A6C7E51F4}
AppName=Shinku
AppVerName=Shinku {#Version}
AppVersion={#Version}
AppPublisher=Handcut
AppPublisherURL=https://github.com/handcut-sh/shinku
AppSupportURL=https://github.com/handcut-sh/shinku/issues
AppUpdatesURL=https://github.com/handcut-sh/shinku/releases
VersionInfoVersion={#Version}
; Per-user install under %LOCALAPPDATA%\Programs\Shinku; never asks for elevation.
PrivilegesRequired=lowest
UsePreviousPrivileges=no
DefaultDirName={userpf}\Shinku
DefaultGroupName=Shinku
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile=..\assets\shinku.ico
UninstallDisplayIcon={app}\Shinku.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
; Makes Windows draw the shortcuts again: it keeps showing an older version's icon otherwise.
ChangesAssociations=yes
OutputBaseFilename=Shinku-{#Version}-windows-x64-setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\dist\*"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\Shinku"; Filename: "{app}\Shinku.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\Shinku"; Filename: "{app}\Shinku.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\Shinku.exe"; Description: "{cm:LaunchProgram,Shinku}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Left behind by the in-app updater (src/update/install.blood).
Type: files; Name: "{app}\Shinku.exe.update-old"
Type: filesandordirs; Name: "{app}\Shinku.exe.update"

[Code]
// Touches any pinned taskbar shortcut pointing at Shinku so Windows 10/11 re-reads the
// updated executable's icon when ChangesAssociations notifies Explorer right after.
procedure RefreshTaskbarIcon();
var
  ScriptPath: String;
  Script: String;
  Code: Integer;
begin
  ScriptPath := ExpandConstant('{tmp}\handcut-refresh-icon.ps1');
  Script :=
    'param([string]$TargetExe)' + #13#10 +
    'try {' + #13#10 +
    '  $tb = Join-Path $env:APPDATA "Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"' + #13#10 +
    '  $ws = New-Object -ComObject WScript.Shell' + #13#10 +
    '  Get-ChildItem -LiteralPath $tb -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {' + #13#10 +
    '    $s = $ws.CreateShortcut($_.FullName)' + #13#10 +
    '    if ($s.TargetPath -ieq $TargetExe) { $s.Save() }' + #13#10 +
    '  }' + #13#10 +
    '} catch {}' + #13#10;
  if SaveStringToFile(ScriptPath, Script, False) then
  begin
    Exec(
      ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ScriptPath + '" "' +
      ExpandConstant('{app}\Shinku.exe') + '"',
      '', SW_HIDE, ewWaitUntilTerminated, Code
    );
    DeleteFile(ScriptPath);
  end;
  Exec(ExpandConstant('{sys}\ie4uinit.exe'), '-show', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    RefreshTaskbarIcon();
end;

procedure StopShinku();
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM Shinku.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Sleep(2000);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM Shinku.exe /F', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

// Locale-independent Windows 10/11 taskbar & Start unpin via IStartMenuPinnedList::RemoveFromList.
procedure UnpinFromTaskbar();
var
  ScriptPath: String;
  Script: String;
  Code: Integer;
begin
  ScriptPath := ExpandConstant('{tmp}\handcut-unpin.ps1');
  Script :=
    'param([string]$TargetExe, [string]$StartLnk)' + #13#10 +
    'try {' + #13#10 +
    '  Add-Type -TypeDefinition @"' + #13#10 +
    'using System;' + #13#10 +
    'using System.Runtime.InteropServices;' + #13#10 +
    'public static class HandcutUnpin {' + #13#10 +
    '  [ComImport, Guid("4CD19ADA-25A5-4A32-B3B7-347BEE5BE36B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]' + #13#10 +
    '  interface IStartMenuPinnedList { [PreserveSig] int RemoveFromList(IShellItem pitem); }' + #13#10 +
    '  [ComImport, Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]' + #13#10 +
    '  interface IShellItem {}' + #13#10 +
    '  [DllImport("shell32.dll", CharSet = CharSet.Unicode)]' + #13#10 +
    '  static extern int SHCreateItemFromParsingName(string p, IntPtr b, ref Guid r, out IShellItem i);' + #13#10 +
    '  public static void Unpin(string path) {' + #13#10 +
    '    if (string.IsNullOrEmpty(path) || !System.IO.File.Exists(path)) return;' + #13#10 +
    '    Guid clsid = new Guid("A2A9545D-A0C2-42B4-9708-A0B2BADD77C8");' + #13#10 +
    '    Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");' + #13#10 +
    '    IShellItem item;' + #13#10 +
    '    if (SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out item) != 0 || item == null) return;' + #13#10 +
    '    object obj = Activator.CreateInstance(Type.GetTypeFromCLSID(clsid));' + #13#10 +
    '    ((IStartMenuPinnedList)obj).RemoveFromList(item);' + #13#10 +
    '    Marshal.ReleaseComObject(obj); Marshal.ReleaseComObject(item);' + #13#10 +
    '  }' + #13#10 +
    '}' + #13#10 +
    '"@' + #13#10 +
    '  $tb = Join-Path $env:APPDATA "Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"' + #13#10 +
    '  $ws = New-Object -ComObject WScript.Shell' + #13#10 +
    '  Get-ChildItem -LiteralPath $tb -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {' + #13#10 +
    '    if ($ws.CreateShortcut($_.FullName).TargetPath -ieq $TargetExe) { [HandcutUnpin]::Unpin($_.FullName) }' + #13#10 +
    '  }' + #13#10 +
    '  [HandcutUnpin]::Unpin($StartLnk)' + #13#10 +
    '  [HandcutUnpin]::Unpin($TargetExe)' + #13#10 +
    '} catch {}' + #13#10;
  if SaveStringToFile(ScriptPath, Script, False) then
  begin
    Exec(
      ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ScriptPath + '" "' +
      ExpandConstant('{app}\Shinku.exe') + '" "' + ExpandConstant('{userprograms}\Shinku.lnk') + '"',
      '', SW_HIDE, ewWaitUntilTerminated, Code
    );
    DeleteFile(ScriptPath);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
  begin
    StopShinku();
    UnpinFromTaskbar();
  end;
end;
