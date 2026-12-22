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
; Normal strength, not solid: Inno Setup 7.1 sometimes failed (LZMA_Encode
; 0x8007054F) with ultra64 solid compression. The media is stored as it is
; anyway, so this costs only a little size on the app and labs.
Compression=lzma2/normal
SolidCompression=no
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
