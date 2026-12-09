# Auditoria de segurança

Registo das revisões de segurança do meu-cloud: o que se verificou, o que se encontrou e como
ficou resolvido. Serve também de prova da avaliação de riscos pedida pelo Cyber Resilience Act
(UE).

## 2026-12-09 — primeira auditoria (backend)

**Âmbito:** passagem focada nas áreas de maior risco: autenticação e sessões, caminhos de
ficheiros, links públicos, pedidos de ficheiros, extração de texto (pesquisa), atualizações,
comandos do sistema, cabeçalhos HTTP e dependências (`npm audit`). Os módulos de backup, discos
e acesso HTTPS ficam para uma segunda passagem.

### Já estava bem
- Comandos do sistema sempre com `execFile`/`spawn` e argumentos em lista (sem shell): sem
  injeção de comandos.
- SQL sempre com parâmetros.
- Caminhos vindos do cliente presos à pasta da conta (`resolveInside`) e nomes limpos.
- Passwords com bcrypt; o login demora o mesmo quer a conta exista quer não; a recuperação de
  password responde sempre igual e tem limite de tentativas.
- Links públicos: token HMAC que não fica na base de dados; links de ficheiros de 15 minutos que
  não servem de sessão.
- Atualizações assinadas (Ed25519) e verificadas por SHA-256 antes de instalar.
- Ficheiros dos utilizadores servidos com `Content-Security-Policy: sandbox` e `nosniff` (um
  HTML ou SVG malicioso não corre).

### Encontrado e corrigido

| # | Gravidade | Problema | Correção |
| --- | --- | --- | --- |
| 1 | Alta | **Bomba zip** na pesquisa de texto: um `.docx`/`.xlsx`/`.pptx`/`.odt` pequeno podia descomprimir para dezenas de GB e deitar o servidor abaixo (qualquer conta podia enviá-lo). | A descompressão é feita aos bocados e conta os bytes **reais** (o tamanho declarado no ZIP pode mentir); passados 64 MB pára e o ficheiro fica só pesquisável pelo nome. No `.docx` verifica-se o ZIP inteiro antes de o passar ao `mammoth`. |
| 2 | Média | Sem cabeçalhos de segurança na app web e na API. | CSP só com código do próprio servidor, `frame-ancestors 'none'` + `X-Frame-Options: DENY` (clickjacking), `Referrer-Policy: no-referrer` (os links públicos têm o token no endereço), `nosniff`, `Permissions-Policy` e HSTS quando servido por HTTPS. Testado: a app Flutter abre sem violações. |
| 3 | Média | Sessões de 30 dias sem forma de as terminar no servidor (telemóvel perdido). | "A minha conta" → **Terminar sessão nos outros aparelhos** (`POST /auth/logout-others`): invalida todos os tokens e dá um novo a este aparelho. |
| 4 | Média | Atalhos (symlinks/junctions) dentro de uma pasta, ex. numa pasta externa, podiam levar para fora dela. | `resolveInside` confirma também o caminho **real** no disco (incluindo para pastas que ainda vão ser criadas). |
| 5 | Baixa | O limite de logins era só por IP (vários IPs passavam). | 10 passwords erradas seguidas bloqueiam esse nome por 15 minutos, de qualquer IP (também para nomes que não existem, para não revelar contas). Contrapartida aceite: alguém pode bloquear uma conta de propósito durante 15 minutos. |
| 6 | Baixa | `npm audit`: 3 avisos moderados (`minimatch` via `archiver` → `readdir-glob`), não exploráveis no nosso uso. | `overrides` no `package.json` (`readdir-glob` 4, `minimatch` 11.0.12): 0 vulnerabilidades. |

### Fica para depois
- Sessões mais curtas que se renovam sozinhas (hoje: 30 dias, configurável em `JWT_EXPIRES_IN`).
- Revisão da app (armazenamento do token no browser: `localStorage`, agora protegido pela CSP).

## 2026-12-09 — segunda passagem (backup, discos, acesso, cofre, atualizações, rede)

**Âmbito:** quem pode chamar cada rota destes módulos, comandos do sistema com dados vindos
da app, destinos de backup, acesso de fora (HTTPS/domínio), cofre, atualizações, teste de
velocidade, pedidos de ficheiros públicos e o que os erros revelam.

### Já estava bem
- Todas as rotas de backup, discos, acesso, disco de jogos, saúde, atualizações, pastas
  externas e mudança de disco exigem **admin**.
- Discos: nomes validados por expressão regular; discos e membros têm de corresponder ao
  inventário real (não se passa um caminho arbitrário a `zpool`/`diskutil`/PowerShell).
- SFTP: a chave do servidor fica fixada na primeira ligação (contra "homem no meio"); os
  segredos dos destinos ficam encriptados (AES-256-GCM) com uma chave derivada do segredo do
  servidor; os backups são encriptados antes de sair.
- Atualizações: só versões **mais recentes** (não há regressão para versões com falhas),
  manifesto assinado (Ed25519), instalador confirmado por tamanho e SHA-256, nome do ficheiro
  sem caminhos.
- Pedidos de ficheiros públicos: contam para a quota de quem pediu, limite de pedidos,
  password com acesso de curta duração que não serve de sessão, nome de quem envia limpo.
- Erros inesperados: o detalhe vai para os registos, nunca para quem pediu.

### Encontrado e corrigido

| # | Gravidade | Problema | Correção |
| --- | --- | --- | --- |
| 7 | **Alta** | **Modo "domínio só para links públicos" contornável**: a decisão era só pelo cabeçalho `Host`, que quem pede escreve. Da internet, bastava mandar outro `Host` (ex.: o IP) para ter a API toda, incluindo o login. | Com o modo ligado, **qualquer pedido vindo de um IP público** fica só com os links públicos, seja qual for o `Host`. Rede local (10/8, 172.16/12, 192.168/16, link-local) e Tailscale (100.64/10, `fd7a:115c:a1e0::/48`) continuam com acesso completo. O IP é o da ligação (sem `X-Forwarded-For`), por isso não se falsifica. |
| 8 | Média | **O cofre não contava para a quota**: uma conta limitada podia encher o disco do servidor por lá. | Cada bloco do cofre respeita o que resta da quota da conta (e da cloud), descontando o próprio cofre; substituir um bloco liberta o antigo. Acima disso: `QUOTA_EXCEEDED`. |
| 9 | Baixa | Teste de velocidade sem limite: uma conta podia repeti-lo sem parar e ocupar a ligação. | 20 testes por minuto. |
| 10 | Baixa | Nome do conjunto de discos metido num script PowerShell sem escapar plicas (só nomes que já existem no sistema). | Plicas escapadas (`''`). |

### Fica para depois
- Sessões mais curtas que se renovam sozinhas (hoje: 30 dias, configurável em `JWT_EXPIRES_IN`).
- Revisão da app (armazenamento do token no browser: `localStorage`, agora protegido pela CSP).
- O segredo do servidor (`settings.json`) protege as sessões e os segredos dos backups:
  confirmar as permissões do ficheiro em cada instalador (só root/SYSTEM).

