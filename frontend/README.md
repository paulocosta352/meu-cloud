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
│   └── platform/             código só do browser (download, localStorage, seletor de pastas,
│                             arrastar-e-largar) com imports condicionais; local_files.dart tem a
│                             parte que não depende do browser (testada na VM)
└── features/
    ├── auth/                 login, recuperar password, sessão (token guardado)
    ├── files/                lista estilo Explorador: vistas, ordenação, miniaturas, seleção,
    │                         pesquisa, mudar o nome, copiar/cortar/colar, download,
    │                         visualizadores de imagem e vídeo; ResumableUploader (envio em
    │                         pedaços que retoma depois de falhas de rede)
    ├── storage/              ecrã Armazenamento e quotas (admin)
    └── trash/                Lixo: restaurar, apagar de vez, esvaziar
test/
├── core/ e features/         testes unitários e de widgets (espelham lib/)
└── helpers/                  fakes: FakeApiClient, FakeTokenStorage, FakeFilePicker, ...
```

Cada funcionalidade segue o mesmo padrão: **ecrã → repositório → `ApiClient`**. Os ecrãs não
fazem pedidos HTTP diretamente, o que permite testá-los com um `FakeApiClient`.

## Regras

- A app comunica **apenas** com a API HTTP do backend (ver [docs/api.md](../docs/api.md)).
  Não decide permissões: confia nas respostas do servidor.
- Os erros tratam-se pelo campo `error.code` (ver [docs/errors.md](../docs/errors.md)). A
  mensagem do servidor, em português, é mostrada ao utilizador.
- Sessão: no telemóvel, o token fica encriptado (Keystore/Keychain). Na web fica no
  `localStorage`, porque a WebCrypto só existe em HTTPS ou localhost.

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
| `web` | APIs do browser (download, localStorage) na versão web |
