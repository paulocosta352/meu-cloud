# Meu Cloud

Cloud pessoal *self-hosted*: um servidor em casa (PC com discos num DAS) e uma app móvel
(Android e iOS) para enviar, ver e descarregar ficheiros — com espaços pessoais por
utilizador, um espaço partilhado e proteção contra avaria de discos.

## Funcionalidades

- **Contas por convite** — o administrador gera códigos de uso único com validade;
  não há registo aberto.
- **Espaço pessoal** para cada utilizador e **espaço partilhado** comum a todos.
- **Upload** de vários ficheiros de uma vez, em stream (sem limite de memória),
  com escrita atómica (nunca ficam ficheiros meio escritos).
- **Download e visualização** com suporte a pedidos parciais (HTTP Range): vídeos com
  avanço rápido e downloads que retomam.
- **Sistema de erros** uniforme: todas as respostas de erro têm o mesmo formato, um
  código estável e um `requestId` que liga ao registo nos logs.
- **Proteção do armazenamento**: o servidor recusa escrever se o disco do DAS não estiver
  montado; a redundância entre discos é feita ao nível do sistema de ficheiros (ZFS).

## Arquitetura

```
┌──────────────────┐        HTTPS (Tailscale)        ┌──────────────────────────────┐
│  App Flutter     │  ─────────────────────────────▶ │  API (Node.js + Fastify)     │
│  Android / iOS   │  ◀───────────────────────────── │  JWT · SQLite · streams      │
└──────────────────┘          JSON / ficheiros       └──────────────┬───────────────┘
                                                                     │
                                                      ┌──────────────▼───────────────┐
                                                      │  Volume redundante (DAS)     │
                                                      │  ZFS mirror: 2+ discos       │
                                                      └──────────────────────────────┘
```

Detalhes em [docs/architecture.md](docs/architecture.md).

## Estrutura do repositório

```
meu-cloud/
├── backend/          API em TypeScript (Node.js 24+, Fastify, SQLite)
│   ├── src/          código da aplicação, organizado por módulos
│   └── tests/        testes unitários e de integração (Vitest)
├── frontend/         app móvel em Flutter
├── docs/             arquitetura, API, erros, armazenamento
└── .github/          integração contínua (GitHub Actions)
```

## Começar (backend)

Requisitos: Node.js 24 ou superior.

```bash
cd backend
npm install
cp .env.example .env              # e editar: JWT_SECRET, STORAGE_DIR
npm run cli -- init-storage       # prepara a pasta de armazenamento
npm run cli -- create-admin paulo # cria o primeiro administrador
npm run dev                       # arranca em http://localhost:3000
```

Convidar alguém: `npm run cli -- invite` gera um código; a pessoa regista-se na app com ele.

## Acesso remoto (Tailscale)

O servidor não fica exposto à internet: a app chega-lhe através de uma rede privada
[Tailscale](https://tailscale.com) (WireGuard), encriptada e com um endereço fixo, em
qualquer rede (Wi-Fi de casa, outra rede, dados móveis).

Para ligar um aparelho novo (ex.: o telemóvel de outro utilizador):

1. O administrador da rede Tailscale partilha o servidor com essa pessoa
   (consola Tailscale → *Share*), ou adiciona-a à rede.
2. A pessoa instala a app Tailscale, inicia sessão e ativa a VPN.
3. Instala a app Meu Cloud e regista-se com um código de convite.

O endereço do servidor está em `frontend/lib/main.dart` (`API_URL`) e pode ser trocado
na compilação: `flutter run --dart-define=API_URL=http://<endereço>:3000`.

## Qualidade

| Comando                 | O que faz                                            |
| ----------------------- | ---------------------------------------------------- |
| `npm test`              | Corre os testes unitários e de integração            |
| `npm run test:coverage` | Testes + relatório de cobertura                      |
| `npm run typecheck`     | Verifica os tipos TypeScript                         |
| `npm run lint`          | ESLint                                               |
| `npm run check`         | Tudo o que está acima (o mesmo que corre no CI)      |

Antes de um commit, na raiz do repositório:

```bash
scripts/check.sh          # verifica, em paralelo, só as partes com alterações
scripts/check.sh --all    # backend + frontend completos (~20 s)
```

## Documentação

- [Arquitetura e decisões](docs/architecture.md)
- [Referência da API](docs/api.md)
- [Catálogo de erros](docs/errors.md)
- [Armazenamento e redundância de discos](docs/storage.md)

## Roteiro

- [x] **Fase 1** — Backend: autenticação, convites, espaços, ficheiros, erros, testes
- [ ] **Fase 2** — App Flutter: login/registo, navegação, upload, download, visualização
- [x] **Fase 3** — Acesso remoto seguro com Tailscale
- [ ] **Fase 4** — Servidor definitivo: Ubuntu, ZFS mirror no DAS, systemd, backups
- [ ] **Fase 5** — Uploads retomáveis (tus), miniaturas, streaming
- [ ] **Fase 6** — Build iOS com Codemagic
