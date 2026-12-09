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
- Segunda passagem: backup (destinos S3/SFTP, kit de recuperação), discos, acesso HTTPS, cofre.
- Revisão da app (armazenamento do token no browser: `localStorage`, agora protegido pela CSP).
