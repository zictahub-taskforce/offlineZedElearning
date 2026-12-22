#define ReleaseDir GetEnv("OFFLINE_RELEASE_DIR")
#define AppVersion GetEnv("OFFLINE_APP_VERSION")
#define OutputDir GetEnv("OFFLINE_OUTPUT_DIR")
#define OutputBaseFilename GetEnv("OFFLINE_OUTPUT_BASE_FILENAME")

[Setup]
AppId={{8B46968A-A949-48EF-9E00-A766DAE414EA}
AppName=zedElearning Offline
AppVersion={#AppVersion}
AppPublisher=ZICTA
DefaultDirName={autopf}\zedElearning Offline
DefaultGroupName=zedElearning Offline
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
DiskSpanning=yes
DiskSliceSize=2100000000
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=admin
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\zedelearning_offline.exe

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"

[Files]
; Pictures and videos are already compressed: store them as they are. Packing
; 14 GB of them again gains little, takes hours and can fail.
Source: "{#ReleaseDir}\*"; Excludes: "\media\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#ReleaseDir}\media\*"; DestDir: "{app}\media"; Flags: ignoreversion recursesubdirs createallsubdirs nocompression

[Icons]
Name: "{group}\zedElearning Offline"; Filename: "{app}\zedelearning_offline.exe"
Name: "{autodesktop}\zedElearning Offline"; Filename: "{app}\zedelearning_offline.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\zedelearning_offline.exe"; Description: "Launch zedElearning Offline"; Flags: postinstall nowait skipifsilent
