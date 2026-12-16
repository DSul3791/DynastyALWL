; The players' installer (server/client split plan step C2), built by tools/make_release.ps1 with Inno Setup in a container:
;   iscc dynasty.iss    next to build.iss (one line: #define Build "<N>") and a client\ folder holding the export
; Installs for the current user only, so no administrator prompt, and can run silently (/VERYSILENT) for a later updater.
#include "build.iss"
#ifndef Build
  #error build.iss must define Build
#endif

[Setup]
AppId={{6B0E5C1E-7D4A-4F55-9C1B-2D7A3E9F4C21}
AppName=Dynasty: A Life Well Lived
AppVersion=build {#Build}
AppPublisher=Dynasty
DefaultDirName={localappdata}\Programs\Dynasty
; The player picks the folder (tester idea QA #49, Dave 8 Dec 2026: "the installer should allow you to choose the install folder"). The page shows the
; space needed and free. Dave 9 Dec 2026: "from now on the installer should let you choose where to install the game": the page shows on every
; install, an update too (filled in with the folder chosen before, UsePreviousAppDir); a silent install (/VERYSILENT) still skips it.
DisableDirPage=no
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=.
OutputBaseFilename=DynastySetup-{#Build}
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\Dynasty.exe
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
; The game's auto-update (scenes/update/update.gd) runs this with /SILENT (progress shown, QA #154) while the game quits: close it if it is still running.
CloseApplications=force
RestartApplications=no

[Tasks]
Name: desktopicon; Description: "Make a desktop shortcut"

[Files]
; Not the 3D models: they are in Dynasty_models.pck beside the installer, which the game downloads (Dave 15 Dec 2026; the 2 GB setup limit).
Source: "client\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Dynasty"; Filename: "{app}\Dynasty.exe"
Name: "{autodesktop}\Dynasty"; Filename: "{app}\Dynasty.exe"; Tasks: desktopicon

[UninstallDelete]
; The game writes its crash reports and telemetry beside itself while it runs (src/shared/event_log.gd, src/client/crash_report.gd:
; res://crash_reports). The installer did not put them there, so Inno would leave the folder behind without this.
Type: filesandordirs; Name: "{app}\crash_reports"
; The models pack and its note: the game downloads them beside itself (scenes/update/update.gd), so Inno did not put them there either.
Type: files; Name: "{app}\Dynasty_models.pck"
Type: files; Name: "{app}\Dynasty_models.pck.part"
Type: files; Name: "{app}\Dynasty_models.sha256"

[Run]
Filename: "{app}\Dynasty.exe"; Description: "Play Dynasty now"; Flags: nowait postinstall skipifsilent
; The auto-update passes /relaunch=1: the game starts again after the silent install. Other silent installs (release_first_run.ps1) do not.
Filename: "{app}\Dynasty.exe"; Flags: nowait; Check: Relaunch

[Code]
function Relaunch: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:relaunch|0}') = '1');
end;
