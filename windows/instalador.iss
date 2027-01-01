; Instala SICAM para una persona, sin pedir administrador. Correrlo encima actualiza y conserva todo.
;   iscc /DNumero=7 windows\instalador.iss
[Setup]
AppId={{6E0B7B62-6C0B-4E0E-9C0B-51CA30A99001}
AppName=SICAM
AppPublisher=SICAM
AppVersion=0.1.{#Numero}
VersionInfoVersion=0.1.{#Numero}
DefaultDirName={autopf}\SICAM
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
CloseApplications=force
RestartApplications=no
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sicam.exe
OutputDir=..\build
OutputBaseFilename=sicam-windows

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\SICAM"; Filename: "{app}\sicam.exe"
Name: "{autodesktop}\SICAM"; Filename: "{app}\sicam.exe"

[Run]
Filename: "{app}\sicam.exe"; Description: "Abrir SICAM"; Flags: nowait postinstall
