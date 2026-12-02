# Frontend: app Flutter

App da Meu Cloud para **Android, iOS e Web**, a partir do mesmo código. A versão web é
servida pelo próprio backend (ver o [README principal](../README.md)).

## Correr e compilar

```powershell
cd C:\dev\meu-cloud\frontend
flutter pub get

flutter run                                        # telemóvel ou emulador ligado
flutter build apk --release                        # APK Android
flutter build web --release --no-web-resources-cdn # site (o backend serve build/web)
```

No telemóvel, o endereço do servidor escreve-se no ecrã de login e fica guardado. Para
fixá-lo na compilação (sem o campo no login):
`flutter run --dart-define=API_URL=http://<endereço>:3000`. Na web usa-se sempre o servidor
que serviu a página.

## Estrutura

```
lib/
├── main.dart                 arranque: endereço do servidor, sessão, login ↔ ficheiros
├── core/
│   ├── api/                  ApiClient (Dio), ApiException, ServerSettings (endereço do servidor)
│   ├── format/               tamanhos, velocidades, tempo restante (TransferStats)
│   ├── errors/               friendlyError (mensagem para o utilizador; detalhe técnico só no registo)
│   │                         e installErrorHandlers (erros não apanhados, no arranque)
│   ├── ui/                   ActionLock (trinco por ação: nada corre duas vezes) e DraftGuard
│   │                         ("Voltar" pergunta antes de descartar um formulário preenchido)
│   └── platform/             código só do browser (download, localStorage, seletor de pastas,
│                             arrastar-e-largar) com imports condicionais; local_files.dart tem a
│                             parte que não depende do browser (testada na VM);
│                             android_folders.dart: "Enviar pasta" no Android (canal para o
│                             MainActivity.kt, seletor de pastas do sistema / SAF)
├── l10n/                     línguas: app_pt.arb e app_en.arb (frases), l10n.dart (context.l10n,
│                             `strings` para código sem ecrã, língua do dispositivo por defeito),
│                             escolha guardada e seletor; app_localizations*.dart são gerados
├── theme/                    temas claro e escuro (Material 3 a partir de uma cor-base),
│                             app_colors.dart (único sítio com cores: context.appColors),
│                             escolha guardada (ThemeSettings) e seletor (ThemePicker)
│                             transições entre ecrãs (no tema) e fade_switch.dart (FadeSwitch e
│                             FadeFutureBuilder: a carregar → conteúdo sem saltos)
└── features/
    ├── analysis/             "Análise de espaço": por tipo, pastas, maiores, antigos e duplicados
    ├── auth/                 login, recuperar password, sessão (token guardado), "A minha conta" (apagar conta)
    ├── backup/               backup automático de fotos (Android): galeria (photo_manager),
    │                         BackupRunner (uma passagem: o que falta copiar, envia, retoma),
    │                         estado em ficheiros partilhados com o segundo plano (com trinco),
    │                         agendamento com o WorkManager, o ecrã "Backup de fotos" e o
    │                         BackupIndicator (fotos por enviar, na barra da lista de ficheiros)
    ├── onboarding/           tutorial de boas-vindas (OnboardingScreen, 4-5 ecrãs a deslizar) e
    │                         OnboardingSettings (já visto neste aparelho; como o tema)
    ├── home/                 separador "Mais" (MoreScreen: Partilha, Ferramentas, Conta). A navegação
    │                         principal (Ficheiros · Fotos · Recentes · Mais; barra em baixo no telemóvel,
    │                         lateral a partir de 600 px) vive no FilesScreen, que tem as ligações a tudo
    ├── files/                lista estilo Explorador (e a pesquisa, também dentro dos ficheiros): vistas, ordenação, miniaturas, seleção,
    │                         pesquisa, mudar o nome, copiar/cortar/colar, download,
    │                         visualizador que desliza entre fotos, vídeos e PDFs (zoom, setas); ResumableUploader (envio em
    │                         pedaços que retoma depois de falhas de rede)
    ├── external/             "Pastas dos discos" (admin): escolher a pasta no disco e quem a vê
    ├── favorites/            favoritos (estrela) e o ecrã "Recentes e favoritos"
    ├── links/                links públicos: "Partilhar link" (validade, password), "Os meus
    │                         links" e a página pública /s/<token> (abre sem login, na web)
    ├── gamedisk/             "Disco de jogos" (admin): iSCSI com CHAP para o PC dos jogos
    ├── disks/                "Discos e redundância" (admin): discos físicos, conjuntos, criar
    ├── access/               "Acesso de fora de casa" (admin): Tailscale, domínio público, HTTPS
    ├── server_backup/        "Backup para fora" (admin): destinos, progresso, ver e restaurar
    ├── health/               "Saúde dos discos" (admin): alertas, discos, pools ZFS e espaço
    ├── network/              "Rede" (admin): tráfego em tempo real e testes de velocidade
    ├── photos/               "Fotos": cronologia por mês e mapa (flutter_map + OpenStreetMap)
    ├── requests/             pedidos de ficheiros: criar, "Os meus pedidos" e a página pública /r/<token>
    ├── setup/                assistente inicial (código do servidor → disco → administrador)
    ├── shares/               partilhar pastas com pessoas da cloud ("Partilhar com pessoas") e o
    │                         separador "Comigo" (FilesRepository.forShare junta ?share= aos pedidos)
    ├── vault/                cofre encriptado na app (vault_crypto.dart: PBKDF2 + AES-256-GCM aos bocados)
    ├── versions/             "Versões" de um ficheiro: ver e restaurar as anteriores
    ├── storage/              ecrã Armazenamento e quotas (admin)
    └── trash/                Lixo: restaurar, apagar de vez, esvaziar
test/
├── core/ e features/         testes unitários e de widgets (espelham lib/)
└── helpers/                  fakes: FakeApiClient, FakeTokenStorage, FakeFilePicker, ...
```

Cada funcionalidade segue o mesmo padrão: **ecrã → repositório → `ApiClient`**. Os ecrãs não
fazem pedidos HTTP diretamente, o que permite testá-los com um `FakeApiClient`.

## Regras

- **Nenhum texto no código**: os ecrãs usam a chave da frase (`context.l10n.cancel`) e o código
  sem `BuildContext` usa `strings.cancel`. Frases novas vão para `lib/l10n/app_pt.arb` **e**
  `app_en.arb` (o teste `test/l10n` falha se faltar alguma). Para juntar uma língua: copiar
  `app_en.arb` para `app_<código>.arb` e traduzir; o resto é gerado (`flutter gen-l10n`).

- **Nenhuma cor no código dos ecrãs**: usam o tema (`Theme.of(context).colorScheme`) ou
  `context.appColors`; cores novas vão para `lib/theme/app_colors.dart`, com a versão clara
  e a escura.
- **Nenhum erro cru no ecrã**: mostra-se `friendlyError(e)` (a mensagem do servidor, ou uma
  frase simples; o detalhe técnico vai para o registo), nunca `'$e'`.
- **Ações que falam com o servidor** usam `runLocked` (mixin `ActionLock`): um segundo toque
  enquanto a primeira corre é ignorado, e o botão pode desativar-se com `isRunning`.
- **Diálogos com campos** têm `scrollable: true` (o teclado não tapa o campo nem o botão), e
  formulários em ecrã inteiro ficam dentro de um `DraftGuard`.
- **Ações perigosas** (apagar, revogar, remover) ficam no fim dos menus, separadas e a
  vermelho, e o botão que as confirma usa `destructiveButtonStyle(context)`.
- A app comunica **apenas** com a API HTTP do backend (ver [docs/api.md](../docs/api.md)).
  Não decide permissões: confia nas respostas do servidor.
- Os erros tratam-se pelo campo `error.code` (ver [docs/errors.md](../docs/errors.md)). A
  mensagem do servidor, em português, é mostrada ao utilizador.
- Sessão: no telemóvel, o token fica encriptado (Keystore/Keychain). Na web fica no
  `localStorage`, porque a WebCrypto só existe em HTTPS ou localhost.

## Backup de fotos em segundo plano (Android)

- O WorkManager do Android acorda a app de ~30 em 30 minutos (só com Wi-Fi, ou qualquer rede
  se o utilizador deixar, e bateria não baixa). Corre num processo Dart à parte, sem nada da
  app em memória: lê as opções, o estado e o token do disco.
- A app aberta e o segundo plano partilham os ficheiros em `photo_backup/` (pasta da app). Um
  trinco (`lock`, criado em modo exclusivo, com sinal de vida) garante que só um faz o backup
  de cada vez; um trinco sem sinal de vida há 2 minutos é de quem morreu e é retomado.
- Cada passagem tem um limite de 8 minutos em segundo plano (o Android dá ~10). O id de cada
  envio é guardado antes de os bytes seguirem, por isso a passagem seguinte continua o
  envio em vez de recomeçar.
- Permissões em `android/app/src/main/AndroidManifest.xml`: `READ_MEDIA_IMAGES`/`VIDEO`
  (Android 13+), `READ_MEDIA_VISUAL_USER_SELECTED` (acesso parcial, Android 14+),
  `ACCESS_MEDIA_LOCATION` (sem ela, o Android tira o GPS das fotos), `INTERNET` e
  `usesCleartextTraffic` (o servidor fala HTTP dentro da rede Tailscale, que já é cifrada).

## Qualidade

```powershell
flutter analyze   # sem avisos
flutter test      # testes unitários e de widgets (na VM)

# Código que só existe no browser (ficheiros marcados com @TestOn('browser')).
# Não usa o Flutter, por isso corre com o executor de testes do Dart, num Chrome:
dart test -p chrome test/core/platform/browser_files_web_test.dart
```

Ou, na raiz do repositório, `scripts/check.sh`, que verifica o backend e o frontend em
paralelo (incluindo os testes no browser).

## Dependências principais

| Pacote | Para quê |
| --- | --- |
| `dio` | Pedidos HTTP com progresso (upload/download) |
| `flutter_secure_storage` | Guardar o token encriptado no telemóvel |
| `file_picker` | Escolher ficheiros para enviar e "Guardar como" |
| `video_player` | Leitor de vídeo |
| `pdfrx` | PDFs dentro da app (Android e web; na web usa o PDFium em WebAssembly) |
| `web` | APIs do browser (download, localStorage, seletor de pastas, arrastar-e-largar) na versão web |
| `photo_manager` | Backup de fotos: álbuns e ficheiros originais da galeria do Android |
| `workmanager` | Backup de fotos em segundo plano (WorkManager do Android) |
| `connectivity_plus` | Saber se está em Wi-Fi ou dados móveis (backup só em Wi-Fi) |
| `path_provider` | Pasta da app onde o backup guarda opções e estado |
| `test` (dev) | Testes do código que só corre no browser (`dart test -p chrome`) |
