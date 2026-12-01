; SPDX-License-Identifier: AGPL-3.0-only
; Copyright (C) 2026 Teero888
; Inno Setup 6 script for mtrain's Windows installer (D349, D360-D363). Built by scripts/windows/package.sh:
;   iscc /DAppVersion=<version> /DArch=<x64|arm64> /DSourceDir=<folder with mtrain.exe> /DOutputDir=<dir> mtrain.iss
; Installs per user (no admin rights; the user may still choose all users), with a Start-menu entry, an optional
; desktop icon and an uninstaller. The uninstaller leaves %APPDATA%\mtrain (pieces, settings, SoundFonts) alone.

#ifndef AppVersion
  #error AppVersion is not defined
#endif
#ifndef Arch
  #error Arch is not defined
#endif

[Setup]
; The same AppId for every version and architecture, so a new installer updates the existing install.
AppId={{BD01FE0B-B0FE-45B4-8E5D-A49E0F9A832C}
AppName=mtrain
AppVersion={#AppVersion}
AppPublisher=Teero888
AppPublisherURL=https://github.com/Teero888/mtrain
AppSupportURL=https://github.com/Teero888/mtrain/issues
DefaultDirName={autopf}\mtrain
DefaultGroupName=mtrain
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
#if Arch == "arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif
SetupIconFile=mtrain.ico
UninstallDisplayIcon={app}\mtrain.exe
OutputDir={#OutputDir}
OutputBaseFilename=mtrain-{#AppVersion}-windows-{#Arch}-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Resources from an older version that this one no longer has
Type: filesandordirs; Name: "{app}\resources"

[Icons]
Name: "{autoprograms}\mtrain"; Filename: "{app}\mtrain.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\mtrain"; Filename: "{app}\mtrain.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\mtrain.exe"; Description: "{cm:LaunchProgram,mtrain}"; Flags: nowait postinstall skipifsilent
