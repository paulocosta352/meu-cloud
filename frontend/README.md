# Frontend — app Flutter

App móvel (Android e iOS) da Meu Cloud. **Ainda por criar (Fase 2).**

Será criada aqui com:

```powershell
cd C:\dev\meu-cloud\frontend
flutter create --org pt.meucloud --project-name meu_cloud --platforms android,ios .
```

## Estrutura prevista

```
frontend/
  lib/
    main.dart
    app/            tema, rotas, arranque
    core/           cliente HTTP da API, erros, armazenamento seguro do token
    features/
      auth/         ecrãs de login e registo (com código de convite)
      files/        listagem, upload, download, visualização
      settings/     servidor, conta, mudar password
  test/             testes unitários e de widgets
```

A app comunica **apenas** através da API HTTP do backend (ver [docs/api.md](../docs/api.md))
e decide o que fazer com os erros pelo campo `error.code` (ver [docs/errors.md](../docs/errors.md)).
