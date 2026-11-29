; Instalador do meu-cloud para Windows (Inno Setup 6).
;
;   iscc /DBundleDir=..\..\dist\meu-cloud /DWinSW=..\..\dist\WinSW-x64.exe /DAppVersion=1.0.0 meu-cloud.iss
;
; Instala em "Programas\MeuCloud", regista o serviço "meu-cloud" (arranca com o Windows),
; abre a firewall para o servidor, e no fim mostra o código do assistente e abre o browser.
; As definições e os registos ficam em ProgramData\MeuCloud, só para administradores.
; Desinstalar NUNCA apaga os teus ficheiros nem as definições.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{8C2F6E3A-5B1D-4C7E-9A2F-6D3B1E8F4A90}
AppName=meu-cloud
AppVersion={#AppVersion}
AppPublisher=meu-cloud
DefaultDirName={autopf}\MeuCloud
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=MeuCloud-Setup-{#AppVersion}-x64
OutputDir=..\..\dist
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=meu-cloud
CloseApplications=no

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\Portuguese.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
pt.OpenApp=Abrir o meu-cloud no browser
en.OpenApp=Open meu-cloud in the browser
pt.SetupCode=O meu-cloud está a correr.%n%nAbre http://localhost:3000 (ou o endereço deste computador na rede) e usa este código no assistente:%n%n%1%n%nO código também está em %2 (só administradores).
en.SetupCode=meu-cloud is running.%n%nOpen http://localhost:3000 (or this computer's network address) and use this code in the setup assistant:%n%n%1%n%nThe code is also in %2 (administrators only).
pt.NoCode=O meu-cloud foi instalado. Abre http://localhost:3000 no browser.
en.NoCode=meu-cloud was installed. Open http://localhost:3000 in the browser.

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "{#WinSW}"; DestDir: "{app}\service"; DestName: "MeuCloudService.exe"; Flags: ignoreversion
Source: "MeuCloudService.xml"; DestDir: "{app}\service"; Flags: ignoreversion

[Dirs]
Name: "{commonappdata}\MeuCloud"
Name: "{commonappdata}\MeuCloud\config"
Name: "{commonappdata}\MeuCloud\logs"

[Run]
; Definições (segredo dos tokens, código do assistente) só para administradores e SYSTEM.
Filename: "{sys}\icacls.exe"; Parameters: """{commonappdata}\MeuCloud"" /inheritance:r /grant:r *S-1-5-32-544:(OI)(CI)F *S-1-5-18:(OI)(CI)F"; Flags: runhidden waituntilterminated
Filename: "{app}\service\MeuCloudService.exe"; Parameters: "install"; Flags: runhidden waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""meu-cloud"" dir=in action=allow program=""{app}\node\node.exe"" enable=yes"; Flags: runhidden waituntilterminated
Filename: "{app}\service\MeuCloudService.exe"; Parameters: "start"; Flags: runhidden waituntilterminated
Filename: "http://localhost:3000"; Description: "{cm:OpenApp}"; Flags: shellexec postinstall nowait skipifsilent

[UninstallRun]
Filename: "{app}\service\MeuCloudService.exe"; Parameters: "stop"; Flags: runhidden waituntilterminated; RunOnceId: "StopService"
Filename: "{app}\service\MeuCloudService.exe"; Parameters: "uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveService"
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""meu-cloud"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveFirewall"

[Code]
{ Ao atualizar: pára e retira o serviço antigo antes de copiar os ficheiros novos. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Service: String;
  Code: Integer;
begin
  Service := ExpandConstant('{app}\service\MeuCloudService.exe');
  if FileExists(Service) then
  begin
    Exec(Service, 'stop', '', SW_HIDE, ewWaitUntilTerminated, Code);
    Exec(Service, 'uninstall', '', SW_HIDE, ewWaitUntilTerminated, Code);
  end;
  Result := '';
end;

{ No fim: espera pelo código do assistente (primeira instalação) e mostra-o. }
procedure CurStepChanged(CurStep: TSetupStep);
var
  CodeFile: String;
  Lines: TArrayOfString;
  I: Integer;
begin
  if CurStep <> ssPostInstall then Exit;
  CodeFile := ExpandConstant('{commonappdata}\MeuCloud\config\setup-code.txt');
  for I := 1 to 60 do
  begin
    if FileExists(CodeFile) then Break;
    Sleep(500);
  end;
  if WizardSilent then Exit;
  if FileExists(CodeFile) and LoadStringsFromFile(CodeFile, Lines) and (GetArrayLength(Lines) > 0) then
    MsgBox(FmtMessage(CustomMessage('SetupCode'), [Lines[0], CodeFile]), mbInformation, MB_OK)
  else
    MsgBox(CustomMessage('NoCode'), mbInformation, MB_OK);
end;
