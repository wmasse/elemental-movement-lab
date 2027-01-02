; Inno Setup script. Run through tools/build_installer.ps1, which passes the /D values.
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#ifndef SourceDir
  #error SourceDir is not set. Build with tools/build_installer.ps1
#endif
#ifndef OutputDir
  #define OutputDir "..\build"
#endif

#define AppName "Elemental Movement Lab"
#define AppExe "ElementalMovementLab.exe"

[Setup]
; Never change AppId: it is how a newer setup finds and upgrades an older install.
AppId={{8B5E3C71-2F4A-4D8E-9C16-7A0D5B93E2F4}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Per-user install: no administrator prompt.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=ElementalMovementLab-Setup-{#AppVersion}
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Tasks: desktopicon

; Invite links (elementallab://join/CODE) open the game. scripts/invite/code.gd reads them.
[Registry]
Root: HKCU; Subkey: "Software\Classes\elementallab"; ValueType: string; ValueName: ""; ValueData: "URL:Elemental Movement Lab invite"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\elementallab"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\elementallab\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#AppExe},0"
Root: HKCU; Subkey: "Software\Classes\elementallab\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExe}"" -- ""--invite=%1"""

[Run]
Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Description: "Play {#AppName}"; Flags: nowait postinstall skipifsilent
