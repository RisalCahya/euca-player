
#define MyAppName "EUCA Player"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "EUCA Player"
#define MyAppExeName "euca_player.exe"

[Setup]
AppId={{A71C9E52-8B34-4D91-AE62-5F2B3C7D901A}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\EUCA Player
DefaultGroupName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
ArchitecturesInstallIn64BitMode=x64
OutputDir=dist
OutputBaseFilename=EUCA-Player-Setup-1.0.0
Compression=lzma
SolidCompression=yes
WizardStyle=modern
SetupIconFile=windows\runner\resources\app_icon.ico

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\EUCA Player"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\EUCA Player"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch EUCA Player"; Flags: postinstall nowait skipifsilent
