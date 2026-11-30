# Arquitetura

## Visão geral

O sistema tem duas partes independentes que só comunicam por HTTP:

- **backend/** — API REST em Node.js. É a única parte que toca nos discos e na base de dados.
- **frontend/** — app Flutter (Android e Web). Não tem lógica de permissões: confia nas
  respostas da API. Estrutura e decisões da app: [frontend/README.md](../frontend/README.md).

Esta separação permite trocar ou acrescentar clientes (ex.: uma app web) sem mexer no servidor.

## Backend: camadas

Cada pedido atravessa as camadas de cima para baixo; cada camada só conhece a de baixo.

```
 Pedido HTTP
     │
     ▼
 ┌─────────────────────────────────────────────────────────────┐
 │ Rotas (*.routes.ts)                                         │  valida a forma do pedido
 │   schemas JSON · guards de autenticação · formato da resposta│  (JSON Schema), chama o serviço
 ├─────────────────────────────────────────────────────────────┤
 │ Serviços (*.service.ts)                                     │  regras de negócio:
 │   AuthService · InvitesService · UsersService · FilesService│  "o convite é válido?", "pode apagar?"
 ├─────────────────────────────────────────────────────────────┤
 │ Repositórios (*.repository.ts)   │  Storage (storage/)      │  acesso a dados:
 │   SQL na base de dados SQLite    │  caminhos seguros, disco │  só SQL / só sistema de ficheiros
 └─────────────────────────────────────────────────────────────┘
```

Transversais a todas as camadas:

- **errors/** — `AppError` + catálogo de erros + handler central (ver [errors.md](errors.md)).
- **config/** — leitura e validação das variáveis de ambiente, uma única vez no arranque.
- **container.ts** — cria todas as peças e liga-as (injeção de dependências).

## Estrutura de pastas do backend

```
backend/
├── src/
│   ├── server.ts            ponto de entrada: lê config, arranca o servidor
│   ├── app.ts               constrói a app Fastify (plugins + rotas) — usado também nos testes
│   ├── container.ts         injeção de dependências
│   ├── config/              variáveis de ambiente → AppConfig validado
│   ├── errors/              catálogo, AppError, handler central
│   ├── setup-app.ts         app do assistente inicial (modo de configuração)
│   ├── i18n/                frases por língua (locales/pt.json, en.json) e Accept-Language
│   ├── database/            ligação SQLite, transações, migrações
│   ├── storage/             organização do disco, caminhos seguros, MIME, HTTP Range,
│   │                        espaço ocupado (com cache curta)
│   ├── lib/                 utilitários sem dependências da app (passwords, convites)
│   ├── http/                guards de autenticação e emissão de tokens
│   ├── modules/             uma pasta por área funcional
│   │   ├── auth/            registo, login, conta própria
│   │   ├── invites/         convites (admin)
│   │   ├── users/           utilizadores (admin)
│   │   ├── files/           ficheiros e pastas: listar, pesquisar, copiar/mover, mudar o
│   │   │                    nome, ver/descarregar (Range) e miniaturas
│   │   ├── uploads/         envios retomáveis em pedaços (ideia do protocolo tus)
│   │   ├── trash/           Lixo por espaço: restaurar, apagar de vez, purga ao fim do prazo (2 h)
│   │   ├── links/           links públicos (/links com sessão, /public sem sessão)
│   │   ├── favorites/       favoritos de cada pessoa (GET/POST/DELETE /favorites)
│   │   ├── shares/          pastas partilhadas com pessoas da cloud (só ver / pode editar)
│   │   ├── storage/         quotas (global e por utilizador) e definições do armazenamento
│   │   └── system/          health check, estado do disco
│   ├── cli/                 ferramenta de administração (linha de comandos)
│   └── types/               extensões de tipos do Fastify
└── tests/
    ├── helpers/             app de teste isolada, construtor de multipart
    ├── unit/                funções isoladas (caminhos, Range, config, erros...)
    └── integration/         pedidos HTTP reais à app completa
```

Dentro de `modules/`, cada módulo segue sempre o mesmo padrão:
`*.routes.ts` → `*.service.ts` → `*.repository.ts` (+ `*.types.ts` quando necessário).

## Decisões técnicas

| Decisão | Porquê |
| --- | --- |
| **TypeScript executado diretamente pelo Node** (sem build) | O Node 24+ remove os tipos ao carregar. Menos ferramentas; `tsc` só verifica tipos. |
| **Fastify** | Rápido, validação por JSON Schema incluída, bom suporte a streams. |
| **SQLite (`node:sqlite`)** | Zero dependências nativas, um só ficheiro, transações reais. Suficiente para dezenas de utilizadores. |
| **Ficheiros no sistema de ficheiros, metadados mínimos na BD** | Os ficheiros continuam legíveis e recuperáveis sem a aplicação. |
| **Pastas pessoais por id (`users/<id>/`)** | Os ids nunca são reutilizados: um utilizador novo nunca herda ficheiros de um removido. |
| **JWT com `token_version`** | Tokens sem estado, mas revogáveis: mudar a password invalida todas as sessões. |
| **Convites guardados como hash** | Se a BD for exposta, os convites ativos não podem ser usados. |
| **Redundância no sistema de ficheiros (ZFS), não na app** | Mais fiável e testado do que qualquer cópia feita pela aplicação. Ver [storage.md](storage.md). |
| **Envios retomáveis em pedaços de 8 MB** (`/uploads`) | Uma ligação que cai não obriga a recomeçar: o tamanho do `.part` no disco diz quanto chegou. No fim, `rename` atómico para o destino. |
| **Miniaturas geradas no servidor** (sharp; ffmpeg para vídeos) | A app recebe imagens pequenas em vez dos originais. Ficam em cache em disco (`system/thumbnails`). |
| **Token dos links públicos = id + HMAC (não guardado na BD)** | Uma fuga da BD não abre os links, o dono pode copiá-los outra vez e revogar é apagar a linha. |
| **Pasta partilhada = uma "raiz" no contexto do pedido** (`SpaceContext.root`) | Todas as rotas de ficheiros funcionam numa pasta partilhada sem código novo; os caminhos ficam relativos a ela e `resolveInside` impede sair. Quota e Lixo continuam a ser do dono. |
| **ZIP gerado em stream** (`archiver`, sem compressão, ZIP64) | Nada é escrito em disco no servidor e o download começa logo; comprimir fotos e vídeos gastava CPU sem ganhar espaço. |
| **Lixo com purga automática** (`TRASH_RETENTION_HOURS`, 2 h por defeito) | Apagar por engano tem volta, sem o Lixo ocupar espaço para sempre. |
| **Frases em ficheiros por língua, código só com chaves** (app: `.arb` + gen-l10n; servidor: JSON) | Juntar uma língua é juntar um ficheiro; testes garantem que todas têm as mesmas chaves e parâmetros. A app segue a língua do dispositivo e envia-a ao servidor (`Accept-Language`). |
| **Assistente inicial protegido por código na janela do servidor** | Instalar sem editar ficheiros; só quem tem acesso ao servidor o configura. A escolha do disco fica em `config/settings.json`, fora do armazenamento; `STORAGE_DIR` no ambiente ganha (Docker). |
| **Mudar de disco = copiar, verificar e só depois trocar** (BD com `VACUUM INTO`, cloud só de leitura durante a cópia) | O disco antigo nunca muda: se algo falhar, nada se perdeu; se correr bem, fica uma cópia para voltar atrás. A troca reabre a app no mesmo processo. |
| **Pastas dos discos como "partilhas" com uma raiz absoluta** (`SpaceContext.external`, `?external=`) | Os dados que já estavam nos discos entram na cloud sem cópias; todas as rotas de ficheiros funcionam lá sem código novo. Apagar é definitivo porque o Lixo vive no disco da cloud. |
| **Duplicados em três passagens: tamanho → primeiros 64 KB → SHA-256** | Só se lê por inteiro o que pode mesmo ser igual: numa cloud com fotos e vídeos, quase todos os ficheiros ficam pelo tamanho. Pelo conteúdo, não pelo nome. |
| **Versões só quando se substitui (escolha do utilizador ao enviar)** | Até aqui a cloud nunca substituía ("nome (1)"); agora quem envia escolhe, e o anterior vai para `system/versions` (mesmo disco: `rename`, instantâneo). Limite por número e por idade para não encher o disco. |
| **Pedidos de ficheiros só para enviar** (token HMAC como os links; envio pelo mesmo `upload` com quota) | Quem envia nunca recebe nada sobre a pasta (só os nomes que mandou); o dono controla validade, password e desativa quando quiser. |
| **Índice de fotos na BD, atualizado por diferença** (tamanho + data de cada ficheiro) | A cronologia e o mapa respondem sem ler os ficheiros; reabrir as Fotos só lê o EXIF do que é novo. O `exifr` recebe os primeiros 256 KB já lidos, porque a leitura de ficheiros dele não funciona no Node 26. |
| **Pesquisa no conteúdo com FTS5 do SQLite** (`unicode61 remove_diacritics`) | Já vem com o SQLite que o Node traz: sem motor de pesquisa à parte. Ignora acentos como a pesquisa por nome; o índice atualiza-se por diferença (tamanho + data). |
| **Cofre com encriptação na app (ponta a ponta)** | "Nem o servidor lê" só é verdade se a chave nunca lá chegar: a app deriva a chave da password (PBKDF2) e encripta conteúdo e nomes (AES-GCM aos bocados). O servidor guarda blocos opacos. A chave do cofre fica protegida duas vezes: pela password (PBKDF2) e por uma **chave de recuperação** de 160 bits aleatórios (HKDF, sem KDF lento porque já é forte), mostrada só uma vez; mudar a password só reprotege a chave, os ficheiros não mudam. Contrapartida: sem a password e sem a chave de recuperação não há maneira de abrir, e cada ficheiro é encriptado **aos bocados à medida que é lido** (só 1 MB em memória; até 4 GB). Abrir e pré-visualizar ainda desencripta em memória. |
| **Instaladores com o Node incluído** | O cliente não instala nada à parte e a versão do Node é a testada. O pacote monta-se no próprio sistema (as dependências nativas são dele) e o Node é verificado pelo SHA-256 oficial; cada sistema usa o seu formato (Inno Setup + WinSW, `.deb`/systemd, `.pkg`/launchd) e o GitHub Actions faz todos. |
| **Código do assistente também num ficheiro** | Como serviço não há janela: o servidor grava o código em `<CONFIG_DIR>/setup-code.txt` (só administradores) e apaga-o no fim do assistente; os instaladores mostram-no. |
| **Redundância com a ferramenta de cada sistema** | ZFS, Storage Spaces e AppleRAID já resolvem o difícil (reconstruir, verificar); a app só escolhe e corre os comandos. Os comandos são construídos por funções puras (testadas sem discos) e mostrados ao admin antes de correr. |
| **Apagar discos: regras no servidor e plano em dois passos** | O plano não apaga nada e guarda a identidade de cada disco; a criação exige o nome escrito, a password e volta a ler os discos para recusar se algum mudou. Nos testes, o executor de comandos é sempre falso por defeito. |
| **HTTPS dentro do servidor, sem proxy** | Para ser instalável em qualquer sistema sem programas extra: um servidor `https` do Node com `SNICallback` escolhe o certificado pelo nome (Tailscale ou domínio) e passa os pedidos a `app.routing` — a mesma app do HTTP. Os certificados trocam-se em memória, sem reiniciar. Let's Encrypt pelo `acme-client` (desafio HTTP-01 na porta 80); Tailscale pelo `tailscale cert`. |
| **Domínio público só para links públicos, por defeito** | Quem não tem Tailscale só precisa de abrir links e enviar ficheiros pedidos; esconder o resto da API por esse nome tira o login do alcance da internet inteira. |
| **Backup próprio em blocos encriptados, em vez de copiar ficheiros** | Encriptar antes de sair do servidor exige o formato próprio: blocos de 4 MB com nome = HMAC do conteúdo (iguais guardam-se uma vez, o destino não vê hashes), AES-256-GCM com o nome do objeto nos dados autenticados (um bloco trocado de sítio não abre), e uma lista encriptada por backup. Apagar backups antigos é apagar a lista e os blocos que mais nenhuma usa. |
| **Três destinos atrás de uma interface pequena** | `put/get/list/remove` chegam para tudo; S3 (um cliente serve B2, R2, Wasabi, AWS e MinIO), pasta e SFTP implementam-na, e os testes usam a pasta. |
| **Saúde dos discos: alertas guardados, um por problema** | Cada problema tem uma chave estável (ex.: `disk:<série>:sectors`); um índice único só nos ativos impede duplicados, a mesma chave atualiza a data e o que desaparece fica resolvido. Assim só se manda email quando o problema é novo ou piora, e não a cada verificação. |
| **SMART pelo `smartctl`, e no Windows pelo próprio Windows** | `smartctl -j` dá JSON igual em Linux e macOS; no Windows `Get-PhysicalDisk` funciona sem instalar nada. As leituras estão atrás de uma interface (`HealthProbes`) para os testes usarem discos inventados. |
| **Tráfego pelos contadores do sistema, só enquanto alguém vê** | Mede a máquina toda sem programas instalados (`/proc/net/dev`, `netstat`); parar ao fim de 30 s sem pedidos evita correr `netstat` a cada segundo para sempre. |
| **Backup de fotos no cliente** (Android, WorkManager) | O servidor não precisa de saber nada de fotos: o telemóvel usa os mesmos envios retomáveis. Ver [frontend/README.md](../frontend/README.md). |

## Segurança

- Passwords com **bcrypt** (custo 12); comparação em tempo constante mesmo para utilizadores inexistentes.
- **Limite de tentativas** por IP no login, registo e mudança de password.
- Todos os caminhos vindos do cliente passam por `resolveInside()`: impossível sair do próprio espaço.
- Nomes de ficheiros limpos (`sanitizeName()`), compatíveis com Windows e Linux.
- A autenticação corre em `onRequest`, **antes** de o corpo ser lido: uploads sem sessão são cortados logo.
- Visualização com `X-Content-Type-Options: nosniff` e CSP `sandbox`: um HTML enviado não executa scripts.
- Erros inesperados nunca expõem detalhes internos ao cliente; ficam nos logs com o `requestId`.
