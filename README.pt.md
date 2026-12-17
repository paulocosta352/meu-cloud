# Meu Cloud

> 🇬🇧 [English version](README.md)

Um **Google Drive pessoal e *self-hosted***: um servidor em casa guarda os ficheiros e uma
app (Android, iOS e **browser**) permite enviá-los, organizá-los, vê-los e descarregá-los a
partir de qualquer lado. Cada pessoa tem o seu espaço, há um espaço partilhado pela família,
e os dados ficam nos discos do dono, com proteção contra avaria de discos.

## Funcionalidades

**Ficheiros (como no Explorador do Windows)**
- **Vistas** Detalhes (colunas ordenáveis), Lista, Ícones médios e Ícones grandes, com
  **miniaturas** de fotos e vídeos geradas no servidor.
- **Pesquisa** por nome na pasta atual e em todas as subpastas, sem distinguir maiúsculas
  nem acentos ("ferias" encontra "Férias").
- **Ordenar** por nome (ordem natural: "foto2" antes de "foto10"), data, tamanho ou tipo.
- **Seleção múltipla** e "selecionar tudo"; **mudar o nome**; **copiar, cortar e colar**
  entre pastas e entre os espaços pessoal e partilhado.
- **Lixo** por espaço: apagar não é definitivo. Os itens podem ser restaurados ao sítio
  original e são apagados de vez automaticamente ao fim de 2 horas (configurável com `TRASH_RETENTION_HOURS`). Aviso ao apagar uma
  pasta com conteúdo.
- **Uploads retomáveis**: os ficheiros vão em pedaços de 8 MB e, se a ligação cair, o envio
  continua de onde parou (com novas tentativas automáticas), em vez de recomeçar. Mostra a
  velocidade e o tempo restante. Escrita atómica: nunca ficam ficheiros meio escritos.
- **Enviar pastas e arrastar-e-largar** (na web): escolher uma pasta inteira, ou arrastar
  ficheiros e pastas do computador para a lista. As subpastas (incluindo as vazias) são
  recriadas no destino. Os ficheiros são lidos aos bocados, por isso ficheiros de vários GB
  não enchem a memória do browser.
- **Enviar pastas no Android**: "Enviar pasta" abre o seletor de pastas do sistema (Storage
  Access Framework), que só dá acesso à pasta escolhida, sem pedir permissões de armazenamento.
  Subpastas (incluindo as vazias) são recriadas e os ficheiros são lidos aos bocados (1 MB).
- **Partilhar pastas com pessoas da cloud**: "só ver" ou "pode editar". Quem recebe vê-as no
  separador **Comigo**; o que lá envia conta para a quota do dono e o que apaga vai para o Lixo
  do dono.
- **Links públicos**: partilhar um ficheiro ou pasta com quem não tem conta. Validade à escolha
  (1, 7 ou 30 dias, ou sem fim) e password opcional; "Os meus links" para copiar ou revogar. Quem
  abre vê uma página web com a pasta, miniaturas e downloads.
- **Backup automático de fotos** (Android): copia as fotos e vídeos dos álbuns escolhidos
  (por defeito, a Câmara) para `Pessoal/Fotos do telemóvel/AAAA/MM`. Corre ao abrir a app e,
  com ela fechada, em segundo plano (WorkManager, ~30 em 30 min). Por defeito só em Wi-Fi.
  Se um envio ficar a meio (app fechada, rede em baixo), continua de onde parou. Fotos que já
  estejam no servidor com o mesmo nome e tamanho não são enviadas outra vez.
- **Visualizador**: desliza entre as fotos, vídeos e PDFs da pasta, com zoom (dois dedos,
  roda do rato ou duplo toque) e setas do teclado na web. PDFs abrem dentro da app.
- **Recentes e favoritos**: estrela em ficheiros e pastas (cada pessoa tem os seus) e um ecrã
  de acesso rápido com os ficheiros mudados há menos tempo nos dois espaços.
- **Descarregar em ZIP** uma pasta inteira ou vários itens selecionados. O ZIP é gerado em
  stream pelo servidor (sem ficheiros temporários, ZIP64 para mais de 4 GB).
- **Download e visualização** com HTTP Range: vídeos com avanço rápido e downloads que
  retomam.
- Ecrã **Armazenamento**: disco do servidor, espaço da cloud, o meu espaço e, para o admin,
  o espaço de cada utilizador.
- **Quotas** da cloud inteira e de cada utilizador. São aplicadas enquanto o ficheiro chega,
  por isso nunca se escreve além do limite.
- **Proteção do disco**: o servidor recusa escrever se o disco não estiver montado. A
  redundância entre discos é feita pelo sistema de ficheiros (ZFS).

**Contas e segurança**
- **Acessibilidade** (WCAG 2.1 AA): testes automáticos de contraste, alvos de toque e nomes dos
  botões nos ecrãs principais; ver `docs/legal/accessibility.md`.
- **Licença e Termos**: o administrador aceita a Licença e os Termos no assistente; cada
  conta aceita os Termos e privacidade ao registar-se (ou no login, se forem novos, marcando "Li e aceito"), com a
  versão e a data guardadas. **Exportar os meus dados** (portabilidade do RGPD): um ZIP com a
  conta, os links, as partilhas, os favoritos, os pedidos, os ficheiros pessoais e o Cofre. Textos em PT/EN em `backend/src/legal/`; ver
  [conformidade legal](docs/legal/compliance.md) e [segurança](SECURITY.md).
- **Registo só por convite** (códigos de uso único com validade, criados e revogados na app em
  Mais → Convites; "Tenho um convite" no ecrã de entrada), mudar password/email em "A minha
  conta" e recuperação de password
  por código enviado por email.
- **Proteções**: "Terminar sessão nos outros aparelhos" (telemóvel perdido), bloqueio de 15 min
  depois de 10 passwords erradas, cabeçalhos de segurança (CSP, anti-clickjacking) e proteção
  contra "bombas zip" e atalhos para fora das pastas. Com o domínio "só links públicos",
  quem vem da internet só chega aos links públicos; o Cofre conta para a quota. Ver [auditoria de segurança](docs/security-audit.md).
- **Português e inglês**: a app usa a língua do dispositivo (português se não for nenhuma
  das duas) e pode mudar-se em "A minha conta" ou no ecrã de login. As frases estão em
  ficheiros por língua (`app_pt.arb`, `app_en.arb` na app; `pt.json`, `en.json` no servidor) e o
  código usa só a chave de cada frase, por isso acrescentar uma língua é juntar um ficheiro.
  O servidor responde aos erros na língua pedida (`Accept-Language`).
- **Modo escuro**: tema claro, escuro ou o do dispositivo (por defeito), escolhido em "A minha
  conta" e guardado no aparelho.
- **Animações**: os ecrãs entram e saem com a transição de cada sistema e o conteúdo aparece
  suavemente depois de carregar (ficheiros, Lixo, Armazenamento, Fotos, links, favoritos).
- **Mudar de disco** (admin, em Armazenamento): o servidor copia tudo para o disco novo,
  confirma ficheiro a ficheiro que nada falta e só depois passa a usá-lo, sem desligar. O disco
  antigo fica intacto. Enquanto copia, a cloud fica só de leitura.
- **Pastas que já existem nos discos** (admin, em Armazenamento → Pastas dos discos): juntar
  à cloud, por exemplo, `D:\Fotos antigas` sem copiar nem mexer nos ficheiros. O admin escolhe
  quem as vê (todos, ou pessoa a pessoa) e se podem editar; aparecem no separador **Comigo**.
  Apagar dentro delas é definitivo (o Lixo fica no disco da cloud), por isso a app avisa.
- **Análise de espaço e duplicados** (menu → Análise de espaço, no sítio onde se está:
  pessoal, partilhado, uma pasta partilhada ou uma pasta de disco): o que ocupa mais (pasta a
  pasta), o espaço por tipo, os maiores e os mais antigos, e os **ficheiros repetidos pelo
  conteúdo**, com "manter o mais antigo e apagar as cópias" (vão para o Lixo).
- **Versões de ficheiros**: ao enviar um ficheiro com um nome que já existe, a app pergunta
  "Substituir (guarda a versão anterior)" ou "Manter os dois". No menu de cada ficheiro,
  **Versões** mostra as anteriores e restaura qualquer uma (a atual também fica guardada).
  Guarda as últimas 10 de cada ficheiro durante 30 dias (`VERSIONS_KEEP`, `VERSIONS_DAYS`); não
  contam para as quotas.
- **Pedidos de ficheiros**: no menu de uma pasta, "Pedir ficheiros" cria um link (validade e
  password opcionais) para alguém **sem conta** te enviar ficheiros para essa pasta, numa página
  web própria, sem ver o que lá está. Com o nome de quem envia, cada pessoa fica na sua
  subpasta. Contam para a tua quota. "Os meus pedidos" para copiar ou desativar.
- **Fotos: cronologia e mapa** (menu → Fotos, no espaço pessoal ou no partilhado): todas as
  fotos e vídeos por mês, pela data em que foram tirados (EXIF da câmara), e um **mapa** com as
  que têm local (GPS). Tocar numa abre o visualizador. O índice fica na BD e só se volta a ler
  o que mudou. Os quadrados do mapa vêm do OpenStreetMap (só ficam a saber a zona que se vê).
- **Pesquisa dentro dos ficheiros**: a pesquisa mostra também uma secção "Dentro dos
  ficheiros" com os PDF, documentos Word (.docx), folhas Excel (.xlsx), apresentações
  PowerPoint (.pptx), documentos LibreOffice (.odt/.ods/.odp) e ficheiros de texto que têm as
  palavras lá dentro, com um excerto. Sem distinguir acentos ("ferias" encontra "férias"); a última palavra
  pode estar a meio ("relat" encontra "relatório"). Índice FTS5 do SQLite, atualizado por
  diferença ao abrir a pesquisa. Com o [tesseract](https://github.com/tesseract-ocr/tesseract)
  instalado, também o **texto das imagens** (fotos de faturas, digitalizações, capturas de
  ecrã), por OCR em português e inglês.
- **Cofre encriptado** (menu → Cofre): ficheiros encriptados **na app** com uma password só
  para o cofre (AES-256-GCM; a chave é protegida com PBKDF2-SHA256, 310 000 voltas). O servidor
  só recebe dados baralhados e nunca vê a password nem a chave: nem quem gere o servidor os lê.
  Os nomes também vão encriptados. Fecha-se ao sair do ecrã. Ao criar o cofre a app dá uma
  **chave de recuperação** (32 caracteres, só aparece uma vez) que o abre se te esqueceres da
  password; com o cofre aberto pode-se **mudar a password** ou gerar uma chave nova (cofres antigos
  também). Até **4 GB por ficheiro** (encriptado e enviado aos bocados, sem o carregar todo para a
  memória) e **pré-visualização** de fotos e texto dentro da app.
- **Rede do servidor** (admin, em Armazenamento → Rede): tráfego em tempo real (a receber e a
  enviar, atualizado a cada segundo, gráfico dos últimos 60 s), teste de velocidade **entre a app
  e o servidor** (10 MB em cada sentido) e da **internet do servidor** (latência, descarga e
  envio nos servidores de teste da Cloudflare).
- **Saúde dos discos** (admin, em Armazenamento → Saúde dos discos): estado de cada disco
  (SMART: temperatura, horas ligado, desgaste dos SSD, setores estragados), dos pools ZFS e do
  espaço livre (armazenamento e discos das pastas partilhadas). O servidor verifica sozinho a
  cada 15 minutos (`HEALTH_CHECK_MINUTES`); cada problema vira um **alerta** (com histórico de
  resolvidos), o botão mostra quantos há e os admins com email recebem um **email** quando
  aparece um problema novo ou um aviso passa a crítico. Lê os discos com o `smartctl`
  (smartmontools) e, no Windows, sem instalar nada (`Get-PhysicalDisk`).
- **Definições do servidor** (admin, engrenagem na barra principal ou botão no Armazenamento):
  todas as ferramentas do servidor numa lista, com uma frase a explicar cada uma — discos e
  redundância, mudar de disco, pastas dos discos, disco de jogos, saúde dos discos, backup para
  fora, acesso de fora de casa e rede.
- **Disco de jogos** (admin, em Armazenamento → Disco de jogos; servidor Linux): um disco no
  servidor que o teu PC vê como local pela rede (iSCSI) para instalar jogos no Steam/Epic. Só o
  PC escolhido se liga, com password CHAP gerada pelo servidor; a app mostra os passos para o
  Windows e se o PC está ligado. Ver [docs/games-disk.md](docs/games-disk.md).
- **Instaladores para Windows, Linux e macOS** (`.exe`, `.deb`/`.tar.gz`, `.pkg`) com o Node e
  a app web incluídos: o meu-cloud fica a correr como serviço e o instalador mostra o código do
  assistente e abre o browser. Gerados no GitHub Actions a cada versão (`v*`), com o SHA-256 de
  cada ficheiro. Ver [docs/install.md](docs/install.md).
- **Atualizações pela app** (admin, Definições do servidor → Atualizações): o servidor procura uma
  versão nova uma vez por dia, avisa e instala-a com um toque (ou sozinho de madrugada, se o
  admin ligar). Só aceita versões com **assinatura Ed25519** válida e SHA-256 certo; os
  instaladores são publicados num repositório público só de instaladores. Ver
  [docs/install.md](docs/install.md#como-funcionam-as-atualizações).
- **Discos e redundância** (admin, em Armazenamento → Discos): os discos físicos e os conjuntos
  existentes; escolhe-se **quantos e quais** discos e o tipo (**um disco, espelho, paridade,
  paridade dupla**), com o espaço útil e quantas avarias aguenta. O servidor cria o conjunto com
  a ferramenta do sistema (**ZFS** no Linux, **Storage Spaces** no Windows, **AppleRAID** no
  macOS) e passa o meu-cloud para lá com a mudança de disco. Tocar num conjunto mostra cada disco e
  a **reconstrução**, e **Trocar** substitui um disco avariado (Linux, Windows e macOS) com as mesmas
  confirmações. Proteções no servidor: nunca o
  disco do sistema nem discos em uso, discos com dados só confirmados um a um, plano com prazo e
  números de série, nome do conjunto e password do admin. Ver [docs/disks.md](docs/disks.md).
- **Acesso de fora de casa com HTTPS** (admin, em Armazenamento → Acesso): **Tailscale** com
  certificado da própria Tailscale e/ou **domínio público** com certificado **Let's Encrypt**
  pedido e renovado pelo servidor (sem Caddy, nginx nem certbot). Por defeito o domínio público
  serve **só links públicos e pedidos de ficheiros** (o login não existe por esse nome). Os
  links copiados na app usam o endereço público. Ver [docs/access.md](docs/access.md).
- **Backup para fora** (admin, em Armazenamento → Backup para fora): cópia de **tudo** (ficheiros
  de toda a gente, base de dados, versões, cofre e pastas dos discos) para a **nuvem S3**
  (Backblaze B2, Cloudflare R2, Wasabi, AWS, MinIO), um **disco/pasta** ou um servidor **SFTP**.
  **Encriptado com a password do backup antes de sair do servidor** (AES-256-GCM, scrypt),
  **incremental** (blocos de ~4 MB cortados pelo conteúdo, FastCDC, guardados uma vez), backup diário à hora marcada, últimos 30
  guardados, **Verificar** (os blocos existem e desencriptam), **restaurar** um ficheiro ou pasta
  pela app sem substituir nada, e restauro completo pela linha de comandos se o servidor se
  perder, com o **kit de recuperação** (um ficheiro com o destino, as chaves e as instruções,
  descarregado na app com a password da conta). Backup falhado ou atrasado aparece na Saúde dos discos (e por email). Ver
  [docs/backup.md](docs/backup.md).
- **Apagar a própria conta** em "A minha conta", com a password: apaga de vez os ficheiros
  pessoais e o que depende da conta (Lixo pessoal, favoritos, links, partilhas). O que está no
  espaço partilhado fica. O último admin não se pode apagar.
- Passwords com bcrypt, sessões JWT revogáveis, limite de tentativas e proteção contra
  *path traversal*.
- **Erros uniformes**: todas as respostas de erro têm o mesmo formato, um código estável e
  um `requestId` que liga ao registo nos logs.
- **Self-hosted**: a app pede o endereço do servidor no login, por isso cada cliente pode
  usar o seu.

## Arquitetura

```
┌─────────────────────────┐                                ┌───────────────────────────────┐
│  App Flutter            │      HTTP/JSON + ficheiros     │  API REST                     │
│  Android · iOS · Web    │ ─────────────────────────────▶ │  Node.js + Fastify            │
│  (o mesmo código)       │ ◀───────────────────────────── │  TypeScript · JWT · SQLite    │
└─────────────────────────┘     via Tailscale (VPN)        │  sharp/ffmpeg (miniaturas)    │
                                                           │  também serve o site web      │
                                                           └───────────────┬───────────────┘
                                                                           │ streams
                                                           ┌───────────────▼───────────────┐
                                                           │  Disco(s) do servidor         │
                                                           │  ZFS mirror (planeado)        │
                                                           └───────────────────────────────┘
```

**Performance**: as respostas JSON e a interface web vão comprimidas (brotli/gzip; a app
web já vem pré-comprimida nos instaladores), os ficheiros dos utilizadores vão tal e qual
(com Range). Os índices de fotos e de texto gravam em lotes numa transação, e a app mostra
logo a última lista de uma pasta já vista enquanto pede a nova.

Detalhes e decisões em [docs/architecture.md](docs/architecture.md).

## Estrutura do repositório

```
meu-cloud/
├── backend/          API em TypeScript (Node.js 24+, Fastify, SQLite)
│   ├── src/          código da aplicação, organizado por módulos (auth, files, trash, ...)
│   └── tests/        testes unitários e de integração (Vitest)
├── frontend/         app Flutter (Android, iOS e Web)
│   ├── lib/          código, organizado por funcionalidade (auth, files, backup, favorites, links, shares, storage, trash)
│   └── test/         testes unitários e de widgets (flutter_test)
├── docs/             arquitetura, API, erros, armazenamento, backup, email
├── scripts/          check.sh (verificações antes de cada commit)
└── .github/          integração contínua (GitHub Actions)
```

## Começar

### Backend

Requisitos: Node.js 24 ou superior. Opcional: [ffmpeg](https://ffmpeg.org) para as
miniaturas de vídeos (sem ele, os vídeos aparecem com um ícone) e
[tesseract](https://github.com/tesseract-ocr/tesseract) para procurar o texto das imagens
(Linux: `sudo apt install tesseract-ocr tesseract-ocr-por`; macOS: `brew install tesseract
tesseract-lang`; Windows: o instalador do UB Mannheim, com o português escolhido).

```bash
cd backend
npm install
npm run dev                       # arranca em http://localhost:3000
```

Na primeira vez **não é preciso configurar nada**: o servidor arranca no **assistente
inicial** e mostra na sua janela um código de uso único (ex.: `K7QP-2M9X`). Abre o endereço
do servidor no browser (ou na app), escreve o código, escolhe o disco (o mais indicado já
vem marcado) e cria a conta de administrador. O servidor guarda a escolha e um segredo gerado
para os tokens em `backend/config/settings.json` (fora do git) e passa logo à app completa.

Quem preferir configurar à mão continua a poder usar um `.env` (`cp .env.example .env`):
`STORAGE_DIR` e `JWT_SECRET` no ambiente têm prioridade, e com o disco já definido o assistente
só pede o administrador (ou nem aparece, se já houver contas). O CLI também continua:
`npm run cli -- init-storage` e `npm run cli -- create-admin <nome>`.

Convidar alguém: `npm run cli -- invite` gera um código, e a pessoa regista-se com ele.

### Interface web

O próprio servidor serve a versão web da app. Basta compilá-la uma vez:

```bash
cd frontend
flutter build web --release --no-web-resources-cdn
```

Depois abre `http://<servidor>:3000` no browser.

### App Android

```bash
cd frontend
flutter build apk --release
```

No primeiro ecrã, escreve o endereço do servidor (ex.: `100.116.60.28:3000`). Fica guardado.

Backup de fotos: menu **⋮ → Backup de fotos**. A app pede acesso às fotos (e à localização
guardada nelas, para a cópia ser igual ao original). Em alguns telemóveis (ex.: Samsung) convém
tirar a app da otimização de bateria, senão o Android atrasa o backup em segundo plano.

## Acesso remoto (Tailscale)

O servidor não fica exposto à internet. A app chega-lhe através de uma rede privada
[Tailscale](https://tailscale.com) (WireGuard), encriptada e com um endereço fixo, em
qualquer rede (Wi-Fi de casa, outra rede, dados móveis).

Para ligar um aparelho novo (ex.: o telemóvel de outro utilizador):

1. O administrador da rede Tailscale partilha o servidor com essa pessoa
   (consola Tailscale → *Share*) ou adiciona-a à rede.
2. A pessoa instala a app Tailscale, inicia sessão e ativa a VPN.
3. Instala a app Meu Cloud, indica o endereço do servidor e regista-se com um código de
   convite.

## Qualidade

Perto de 4000 testes automáticos (cerca de 2200 no backend e 1750 no frontend). A cada push, o CI
do backend corre tipos, lint, formatação e testes em Ubuntu e Windows. O CI da app corre
`flutter analyze`, `flutter test` e os testes no browser.

| Comando (em `backend/`) | O que faz                                       |
| ----------------------- | ----------------------------------------------- |
| `npm test`              | Testes unitários e de integração                |
| `npm run test:coverage` | Testes + relatório de cobertura                 |
| `npm run typecheck`     | Verifica os tipos TypeScript                    |
| `npm run lint`          | ESLint                                          |
| `npm run check`         | Tudo o que está acima (o mesmo que corre no CI) |
| `npm run bench`         | Mede tempos e tamanhos das respostas e dos índices ([tests/bench](backend/tests/bench)) |

No frontend: `flutter analyze`, `flutter test` e, para o código que só existe no browser,
`dart test -p chrome` (ver o [README do frontend](frontend/README.md)).

Antes de um commit, na raiz do repositório:

```bash
scripts/check.sh          # verifica, em paralelo, só as partes com alterações
scripts/check.sh --all    # backend + frontend completos
```

## Documentação

- **[Guia de utilização](docs/guia-utilizador.md)** — para quem usa a app (começar aqui)
- **[User guide (English)](docs/user-guide.en.md)** — the same guide in English
- **[Página de venda (rascunho)](docs/sales/pagina-venda.md)** — texto e informação pré-contratual para a loja
- [Arquitetura e decisões](docs/architecture.md)
- [Referência da API](docs/api.md) (inclui partilhas, links públicos, envios retomáveis, Lixo, quotas, miniaturas, copiar e mover)
- [Catálogo de erros](docs/errors.md)
- [Armazenamento e redundância de discos](docs/storage.md)
- [Envio de emails](docs/email.md)
- [Instalar (Windows, Linux, macOS)](docs/install.md)
- [Plano de testes manuais](docs/test-plan.md)
- [Discos e redundância pela app](docs/disks.md)
- [Acesso de fora de casa (HTTPS)](docs/access.md)
- [Backup do servidor para fora](docs/backup.md)
- [Disco de jogos no servidor (iSCSI)](docs/games-disk.md)

## Roteiro

- [x] Backend: autenticação, convites, recuperação de password, espaços, ficheiros, erros
- [x] App Flutter (Android + Web): login com escolha do servidor, pastas, upload, download,
      fotos e vídeos
- [x] Acesso remoto seguro com Tailscale
- [x] Estado do armazenamento, velocidade das transferências e quotas
- [x] Lista estilo Explorador: vistas, ordenação, miniaturas, seleção, mudar o nome,
      copiar/mover e Lixo
- [x] Pesquisa por nome em todas as subpastas
- [x] Uploads retomáveis (em pedaços, com novas tentativas automáticas)
- [x] Enviar pastas e arrastar-e-largar na web
- [x] Backup automático das fotos do telemóvel (Android, em segundo plano)
- [x] Visualizador: deslizar entre fotos, zoom e PDFs
- [x] Enviar pastas a partir do telemóvel (Android)
- [x] Descarregar pastas e seleções em ZIP
- [x] Recentes e favoritos
- [x] Links públicos (validade, password, revogar)
- [x] Partilhar pastas com outras pessoas da cloud (só ver / pode editar)
- [x] Assistente inicial: código na janela do servidor, escolher o disco, criar o administrador
- [x] Mudar de disco: copiar tudo para o disco novo, verificar e manter o antigo intacto
- [x] Pastas que já existem nos discos: juntá-las à cloud sem as apagar nem copiar, e o admin
      escolhe com quem as partilha
- [x] Ficheiros duplicados e análise de espaço: cópias iguais (pelo conteúdo), o que ocupa mais,
      ficheiros grandes e antigos
- [x] Versões de ficheiros: a versão anterior fica guardada ao substituir; ver e restaurar
- [x] Pedidos de ficheiros: link para alguém sem conta enviar ficheiros para uma pasta
- [x] Fotos: cronologia por data e mapa (dados da câmara, EXIF)
- [x] Saúde dos discos (SMART e ZFS) com alertas por email
- [x] Backup do servidor para fora: cópia automática e agendada para outro disco ou outro sítio,
      com histórico (contra roubo, incêndio ou ransomware) — ver [docs/backup.md](docs/backup.md)
- [x] Cofre encriptado: pasta com password à parte que nem o servidor lê
- [x] Pesquisa dentro dos ficheiros (texto de PDFs e documentos)
- [x] Rede do servidor: tráfego em tempo real e testes de velocidade (app ↔ servidor e
      internet do servidor)
- [x] Apagar a própria conta
- [x] Inglês/Português (língua do dispositivo por defeito)
- Fase 4 — servidor instalável em qualquer sistema (Windows, Linux, macOS), configurado pela app:
  - [x] Acesso de fora de casa com HTTPS pela app: Tailscale e domínio público (Let's Encrypt),
        sem programas extra — ver [docs/access.md](docs/access.md)
  - [x] Discos e redundância pela app: escolher quantos e quais discos e como juntá-los
        (ZFS no Linux, Storage Spaces no Windows, AppleRAID no macOS) — ver [docs/disks.md](docs/disks.md)
  - [x] Instaladores: `.exe` (Windows, serviço), `.deb` + script (Linux, systemd) e `.pkg`
        (macOS, launchd), com o Node incluído, gerados no GitHub Actions — ver
        [docs/install.md](docs/install.md)
  - [ ] Experimentar os instaladores em máquinas reais/VMs e assinar (Windows e Apple)
  - [x] Atualizações pela app, com versões assinadas (repositório público de instaladores)
- [x] Opcional: disco de jogos no servidor por iSCSI, criado pela app (servidor Linux; os
      jogos correm no teu PC) — ver [docs/games-disk.md](docs/games-disk.md)
- [ ] iOS (Codemagic) e publicação nas lojas
- Polimento da app:
  - [x] Modo escuro: claro, escuro ou o do dispositivo (escolhe-se em "A minha conta")
  - [x] Navegação principal: barra em baixo no telemóvel e lateral no ecrã largo (Ficheiros ·
        Fotos · Recentes · Mais), com o resto da app arrumado em grupos no "Mais"
  - [x] Tutorial de boas-vindas na app (primeira vez; revê-se em Mais) e
        [guia de utilização](docs/guia-utilizador.md)
  - [x] Animações: transições nativas entre ecrãs (no Android, o gesto "voltar" mostra o ecrã
        anterior) e passagem suave entre a carregar, erro e conteúdo nos ecrãs principais
  - [ ] Haptics: vibração ao tocar em botões e quando alguma coisa está a acontecer
  - [ ] Animações Lottie (por exemplo, do [LottieFiles](https://lottiefiles.com))
