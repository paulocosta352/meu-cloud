# Sistema de erros

## Formato

**Todas** as respostas de erro da API têm este formato:

```json
{
  "error": {
    "code": "FILE_NOT_FOUND",
    "message": "Ficheiro ou pasta não encontrado",
    "details": { "...": "opcional" },
    "requestId": "4f1c9a7e-..."
  }
}
```

- `code` — identificador **estável**. A app decide o que fazer por aqui (e traduz se quiser).
- `message` — texto pronto a mostrar, na língua pedida no cabeçalho `Accept-Language`
  (português ou inglês; português por defeito). Pode mudar: a app decide pelo `code`.
- `details` — opcional; em `VALIDATION_ERROR` é a lista de campos com problemas:
  `[{ "field": "password", "message": "..." }]`.
- `requestId` — o mesmo valor vem no cabeçalho `X-Request-Id` e aparece nos logs do servidor.
  Para investigar um problema, basta procurar este id nos logs.

## Como funciona no código

1. Qualquer parte do código lança um erro conhecido: `throw new AppError('FILE_NOT_FOUND')`.
2. O handler central ([error-handler.ts](../backend/src/errors/error-handler.ts)) apanha **tudo**:
   - `AppError` → resposta com o código e estado do catálogo;
   - erros do Fastify e plugins (validação, JSON inválido, ficheiro grande, limite de pedidos)
     → convertidos para o código correspondente;
   - qualquer outro erro → `INTERNAL_ERROR` (500). O detalhe e a *stack trace* vão para o log,
     **nunca** para o cliente.
3. Erros 5xx são registados como `error`; erros do cliente (4xx) como `info`.

O catálogo completo está em [error-catalog.ts](../backend/src/errors/error-catalog.ts).

### Línguas

As mensagens não estão no código: estão nos ficheiros de frases
[`src/i18n/locales/pt.json`](../backend/src/i18n/locales/pt.json) e `en.json`, com a chave
`error.<CÓDIGO>` (ou outra chave, ex.: `new AppError('INVALID_PATH', { key: 'error.cannotShareRoot' })`).
O handler escolhe a língua pelo `Accept-Language` (`pickLanguage`). Os detalhes dos campos
(`FieldIssue`) também são chaves, traduzidas na resposta. Um teste garante que todas as línguas
têm as mesmas chaves e os mesmos `{parâmetros}`; para juntar uma língua basta um `<código>.json`
e registá-lo em `i18n.ts`.

## Catálogo

| Código | HTTP | Quando |
| --- | --- | --- |
| `VALIDATION_ERROR` | 400 | Pedido com forma errada (campos em falta, tipos, JSON inválido, nome/password fora das regras) |
| `INVALID_PATH` | 400 | Caminho tenta sair do espaço (`../`) |
| `INVALID_NAME` | 400 | Nome de ficheiro/pasta inválido (`..`, `CON`, vazio, demasiado longo) |
| `NOT_A_FOLDER` | 400 | Listar/enviar para algo que é um ficheiro |
| `NOT_A_FILE` | 400 | Descarregar/ver algo que é uma pasta |
| `NO_FILES_UPLOADED` | 400 | Upload sem nenhum ficheiro |
| `INVITE_INVALID` | 400 | Convite inexistente, expirado ou já usado |
| `CANNOT_DELETE_ROOT` | 400 | Tentar apagar a raiz do espaço |
| `INVALID_DESTINATION` | 400 | Copiar/mover para um destino impossível (ex.: uma pasta para dentro dela própria, ou a raiz) |
| `CANNOT_RENAME_ROOT` | 400 | Tentativa de mudar o nome da raiz do espaço |
| `STORAGE_PATH_INVALID` | 400 | Pasta do assistente impossível: caminho relativo, com outros ficheiros, ou sem permissão de escrita |
| `VERSIONS_UNAVAILABLE` | 400 | Pedir versões numa pasta de disco (lá não se guardam) |
| `CANNOT_DELETE_SELF` | 400 | Admin a tentar remover a própria conta |
| `CANNOT_SHARE_WITH_SELF` | 400 | Partilhar uma pasta consigo próprio |
| `UNAUTHENTICATED` | 401 | Sem token, token inválido/expirado, ou sessão terminada |
| `SETUP_CODE_INVALID` | 401 | Código do assistente inicial errado (está na janela do servidor) |
| `INVALID_CREDENTIALS` | 401 | Login falhado (o mesmo erro para nome ou password errados) |
| `INVALID_CURRENT_PASSWORD` | 401 | Password atual errada ao mudar de password |
| `FORBIDDEN` | 403 | Rota só para administradores, ou alterar uma pasta partilhada só para ver |
| `LINK_PASSWORD_REQUIRED` | 401 | Link público com password, sem o acesso dado por `/unlock` (ou com ele expirado) |
| `LINK_PASSWORD_WRONG` | 401 | Password errada ao abrir um link público |
| `ROUTE_NOT_FOUND` | 404 | Rota inexistente |
| `FILE_NOT_FOUND` | 404 | Ficheiro ou pasta inexistente |
| `USER_NOT_FOUND` | 404 | Utilizador inexistente |
| `INVITE_NOT_FOUND` | 404 | Convite inexistente |
| `TRASH_ITEM_NOT_FOUND` | 404 | Item não existe no Lixo deste espaço (ou é de outro utilizador) |
| `LINK_NOT_FOUND` | 404 | Link público inexistente, falsificado, expirado, revogado, ou o item já não está no sítio |
| `SHARE_NOT_FOUND` | 404 | Partilha inexistente, de outra pessoa, retirada, ou a pasta já não existe |
| `UPLOAD_NOT_FOUND` | 404 | Envio retomável inexistente, de outra pessoa ou expirado (24 h sem atividade) |
| `UPLOAD_CONFLICT` | 409 | `Upload-Offset` diferente do que o servidor tem (`details.offset`), ou o envio já está a receber outro pedaço |
| `GAMEDISK_INVALID_INITIATOR` | 400 | Nome iSCSI do PC inválido |
| `GAMEDISK_INVALID_LOCATION` | 400 | Conjunto ZFS ou pasta inválidos |
| `DISKS_POOL_NOT_FOUND` | 404 | O conjunto de discos não existe neste servidor |
| `GAMEDISK_NOT_FOUND` | 404 | Disco de jogos inexistente |
| `GAMEDISK_UNSUPPORTED` | 409 | Servidor não é Linux ou falta o `targetcli` |
| `GAMEDISK_EXISTS` | 409 | Já há um disco de jogos com esse nome |
| `GAMEDISK_IN_USE` | 409 | O PC está ligado ao disco que se quer apagar |
| `GAMEDISK_FAILED` | 502 | Um comando do `targetcli`/`zfs` falhou; `{reason}` na mensagem |
| `DISKS_INVALID_NAME` | 400 | Nome do conjunto inválido (3–24 minúsculas e números) |
| `DISKS_INVALID_CHOICE` | 400 | Tipo impossível para esse número de discos neste sistema |
| `DISKS_HAS_DATA` | 400 | Disco com dados não confirmado em `wipe` |
| `DISKS_CONFIRM_MISMATCH` | 400 | O nome escrito não é o do conjunto |
| `DISKS_WRONG_PASSWORD` | 400 | Password do admin errada ao criar o conjunto |
| `ACCESS_DOMAIN_INVALID` | 400 | Domínio mal escrito (ou um nome `.ts.net`) |
| `BACKUP_WRONG_PASSWORD` | 400 | O destino já tem um backup com outra password |
| `BACKUP_INSIDE_STORAGE` | 400 | Pasta de backup dentro do próprio armazenamento |
| `BACKUP_NOT_FOUND` | 404 | Destino de backup inexistente |
| `BACKUP_SNAPSHOT_NOT_FOUND` | 404 | Backup (ou caminho dentro dele) inexistente |
| `DISKS_NOT_ALLOWED` | 409 | Disco do sistema, montado ou noutro conjunto |
| `DISKS_CHANGED` | 409 | Os discos mudaram entre o plano e a criação |
| `DISKS_PLAN_EXPIRED` | 409 | Plano com mais de 10 minutos (ou substituído) |
| `DISKS_BUSY` | 409 | Já está a ser criado um conjunto |
| `DISKS_NOT_PRIVILEGED` | 409 | O servidor não corre como administrador |
| `ACCESS_TAILSCALE_MISSING` | 409 | Tailscale não instalada no servidor |
| `ACCESS_TAILSCALE_OFF` | 409 | Tailscale instalada mas desligada |
| `ACCESS_TAILSCALE_HTTPS_OFF` | 409 | "HTTPS Certificates" desligado na consola da Tailscale |
| `ACCESS_PORT80_BUSY` | 409 | A porta 80 (desafio da Let's Encrypt) não abriu |
| `BACKUP_BUSY` | 409 | Já há um backup ou restauro a decorrer |
| `BACKUP_SECRETS_UNREADABLE` | 409 | Destino guardado por outro servidor (restaurado de um backup): remover e juntar de novo |
| `LAST_ADMIN` | 409 | O único admin a tentar apagar a própria conta |
| `SETUP_DONE` | 409 | Passo do assistente inicial que já não se aplica (o disco ou o admin já existem) |
| `MIGRATION_RUNNING` | 409 | Já há uma mudança de disco a decorrer |
| `MIGRATION_NOT_RUNNING` | 409 | Cancelar sem nenhuma mudança a decorrer |
| `VERSION_NOT_FOUND` | 404 | Versão inexistente ou já apagada pelo prazo |
| `REQUEST_NOT_FOUND` | 404 | Pedido de ficheiros inexistente, expirado ou desativado (token errado também) |
| `VAULT_NOT_FOUND` | 404 | Enviar para o cofre antes de o criar |
| `ALREADY_EXISTS` | 409 | Já existe uma pasta com esse nome |
| `USERNAME_TAKEN` | 409 | Nome de utilizador já usado |
| `FILE_TOO_LARGE` | 413 | Ficheiro acima de `MAX_FILE_SIZE_MB` |
| `TOO_MANY_FILES` | 413 | Mais de 50 ficheiros num envio |
| `QUOTA_EXCEEDED` | 413 | O envio ultrapassa a quota. `details.limitedBy`: `user` (quota pessoal) ou `cloud` (quota de toda a cloud) |
| `PREVIEW_UNAVAILABLE` | 415 | Sem miniatura para este ficheiro (não é foto/vídeo, está danificado ou não há ffmpeg) |
| `RANGE_NOT_SATISFIABLE` | 416 | `Range` fora do tamanho do ficheiro |
| `RATE_LIMITED` | 429 | Demasiadas tentativas; `details.retryAfterSeconds` |
| `INTERNAL_ERROR` | 500 | Erro inesperado (ver logs pelo `requestId`) |
| `STORAGE_READ_ONLY` | 503 | A cloud está a mudar de disco: só ver e descarregar |
| `EXTERNAL_UNAVAILABLE` | 503 | O disco de uma pasta juntada pelo admin não está ligado (ou a pasta mudou de sítio) |
| `BACKUP_TARGET_FAILED` | 502 | Não foi possível usar o destino (rede, chaves, permissões); `{reason}` na mensagem |
| `INTERNET_TEST_FAILED` | 502 | O servidor não chegou ao serviço de teste da internet |
| `STORAGE_UNAVAILABLE` | 503 | Disco do armazenamento não montado/desligado |

## Sugestão de tratamento na app

| Código | Ação na app |
| --- | --- |
| `UNAUTHENTICATED` | Apagar o token guardado e ir para o ecrã de login |
| `VALIDATION_ERROR` | Mostrar `details[].message` junto a cada campo |
| `RATE_LIMITED` | Mostrar "tenta daqui a N segundos" |
| `STORAGE_UNAVAILABLE` | Aviso "servidor em manutenção" |
| `INTERNAL_ERROR` | Mensagem genérica + `requestId` para reportar |
