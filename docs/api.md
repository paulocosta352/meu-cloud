# Referência da API

Base: `http://<servidor>:3000/api/v1`

Rotas protegidas exigem o cabeçalho `Authorization: Bearer <token>`.
Respostas em JSON (exceto download/visualização). Erros: ver [errors.md](errors.md); as
mensagens vêm na língua do cabeçalho `Accept-Language` (`pt` por defeito, ou `en`).

## Sistema

| Método | Rota                     | Acesso  | Descrição                                                                            |
| ------ | ------------------------ | ------- | ------------------------------------------------------------------------------------ |
| GET    | `/health`                | público | `200 {status:"ok"}` ou `503 {status:"degraded"}` se o disco estiver indisponível     |
| GET    | `/admin/storage`         | admin   | Espaço total/livre/usado no disco e número de utilizadores                           |
| GET    | `/storage?refresh=false` | sessão  | Estado do armazenamento (ver abaixo). `refresh=true` recalcula sem cache             |
| PUT    | `/admin/storage/quota`   | admin   | Corpo `{quotaBytes: inteiro \| null}`: quota de toda a cloud (pessoais + partilhado) |

`GET /storage` devolve:

```json
{
  "location": { "available": true, "path": "/mnt/cloud" },
  "disk": { "totalBytes": 0, "freeBytes": 0, "usedBytes": 0 },
  "cloud": {
    "usedBytes": 0,
    "files": 0,
    "personalBytes": 0,
    "sharedBytes": 0,
    "sharedFiles": 0,
    "users": 0,
    "quotaBytes": null
  },
  "me": { "bytes": 0, "files": 0, "quotaBytes": null },
  "users": [
    { "id": 1, "username": "paulo", "bytes": 0, "files": 0, "quotaBytes": null }
  ],
  "computedAt": "2026-11-25T12:00:00.000Z"
}
```

`location.path` e `users` só aparecem para administradores. `quotaBytes: null` = sem limite.

O uso é calculado percorrendo as pastas (atalhos não são seguidos) e guardado em cache: cada
upload soma, cada apagamento invalida, e ao fim de 10 minutos é recalculado (apanha ficheiros
copiados diretamente para o disco). Os espaços pessoais incluem pastas de contas removidas.

**Quotas:** a do utilizador limita o seu espaço pessoal; a da cloud limita tudo (pessoais +
partilhado). No upload, se o `Content-Length` já ultrapassar o que cabe, o pedido é recusado
logo; caso contrário, o limite exato é aplicado enquanto os dados chegam (o ficheiro parcial é
apagado). Erro: `QUOTA_EXCEEDED`.

## Assistente inicial (`/setup`)

Só existe enquanto o servidor está por configurar (sem disco escolhido ou sem administrador).
Depois, `GET /setup/status` responde `{setup: false}` e as outras rotas deixam de existir.

| Método | Rota             | Código         | Corpo                                             | Resposta                                                                                               |
| ------ | ---------------- | -------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| GET    | `/setup/status`  | —              | —                                                 | `{setup, needsStorage, needsAdmin}`                                                                    |
| POST   | `/setup/verify`  | no corpo       | `{code}`                                          | `204` ou `SETUP_CODE_INVALID`                                                                          |
| GET    | `/setup/disks`   | `X-Setup-Code` | —                                                 | `{disks: [{mount, suggestedPath, totalBytes, freeBytes, isSystem, isNetwork, recommended}]}`           |
| POST   | `/setup/storage` | `X-Setup-Code` | `{path}`                                          | `{path, existing, needsAdmin}`; `STORAGE_PATH_INVALID` (relativa, com outros ficheiros, sem permissão) |
| POST   | `/setup/admin`   | `X-Setup-Code` | `{username, password, email?, acceptTerms: true}` | `201 {token, user}`                                                                                    |

Limite de 10 pedidos por minuto em cada rota com código. Durante o assistente, `GET /health`
responde `{status: "setup"}`.

## Mudar de disco (admin, `/admin/storage`)

| Método | Rota                               | Corpo    | Resposta                                                                                        |
| ------ | ---------------------------------- | -------- | ----------------------------------------------------------------------------------------------- |
| GET    | `/admin/storage/disks`             | —        | `{current, fixedByEnv, disks: [...]}` (como em `/setup/disks`)                                  |
| GET    | `/admin/storage/migration`         | —        | `{state, from, to, totalBytes, copiedBytes, totalFiles, copiedFiles, current, error, previous}` |
| POST   | `/admin/storage/migration`         | `{path}` | `202` com o estado; `MIGRATION_RUNNING`, `STORAGE_PATH_INVALID`                                 |
| DELETE | `/admin/storage/migration`         | —        | `204` (cancela e apaga a cópia incompleta)                                                      |
| POST   | `/admin/storage/migration/dismiss` | —        | `204` (esquece o resultado; a cópia antiga não é apagada)                                       |

`state`: `idle`, `copying`, `verifying`, `done` ou `failed`. Durante `copying`/`verifying`, os
pedidos que alteram dados respondem `STORAGE_READ_ONLY` (503).

## Pastas dos discos (admin, `/admin/external`)

Pastas que já existiam nos discos do servidor, juntadas à cloud **sem as copiar**. Quem tem
acesso usa as rotas normais de ficheiros e envios com `?external=<id>` (como `?share=` nas
partilhas). Não contam para as quotas; apagar lá é definitivo (`POST /files/trash` devolve
`trashed: []`).

| Método | Rota                                 | Corpo                          | Resposta                                                                                    |
| ------ | ------------------------------------ | ------------------------------ | ------------------------------------------------------------------------------------------- |
| GET    | `/admin/external`                    | —                              | `{folders: [{id, name, path, everyone, available, access: [{userId, username, canEdit}]}]}` |
| GET    | `/admin/external/browse?path=`       | —                              | sem `path`: `{disks}`; com `path`: `{path, folders: [{name, path}]}`                        |
| POST   | `/admin/external`                    | `{name, path, everyone?}`      | `201 {folder}`. `everyone`: `none` (defeito), `view` ou `edit`                              |
| PUT    | `/admin/external/:id`                | `{name?, everyone?}`           | `{folder}`                                                                                  |
| DELETE | `/admin/external/:id`                | —                              | `204` (os ficheiros no disco ficam)                                                         |
| PUT    | `/admin/external/:id/access/:userId` | `{canEdit: true\|false\|null}` | `{folder}` (`null` retira o acesso)                                                         |

`GET /shares/incoming` devolve também `disks: [{id, name, canEdit, available}]`.

## Análise de espaço (`/analysis`)

Aceita os mesmos `space`, `share` e `external` das rotas de ficheiros. Corre em segundo plano;
para apagar duplicados usa-se o `POST /files/trash` normal.

| Método | Rota                      | Resposta                                                               |
| ------ | ------------------------- | ---------------------------------------------------------------------- |
| POST   | `/analysis`               | `202` com o estado (começa ou recomeça)                                |
| GET    | `/analysis`               | `{state, scannedFiles, hashedBytes, bytesToHash, error, result}`       |
| GET    | `/analysis/folders?path=` | `{folders: [{path, bytes, files}]}` (subpastas, da maior para a menor) |

`state`: `idle`, `scanning`, `hashing`, `done` ou `failed`. `result`: `{totalBytes, totalFiles,
byKind: {image, video, audio, document, archive, other: {bytes, files}}, largest, oldest,
duplicates: [{size, wastedBytes, files: [{path, size, modifiedAt}]}], duplicateBytes, finishedAt}`
(os ficheiros de cada grupo vêm do mais antigo para o mais recente).

## Versões de ficheiros (`/versions`)

Aceita `space` e `share` como as rotas de ficheiros (nas pastas de discos não há versões:
`VERSIONS_UNAVAILABLE`). Um ficheiro passa a ter versões quando é substituído: envio retomável
com `replace: true` no `POST /uploads`, ou ao restaurar uma versão.

| Método | Rota                           | Corpo        | Resposta                                                                   |
| ------ | ------------------------------ | ------------ | -------------------------------------------------------------------------- |
| GET    | `/versions?path=`              | —            | `{versions: [{id, size, modifiedAt, createdAt}]}` (mais recentes primeiro) |
| GET    | `/versions/download?path=&id=` | —            | o conteúdo dessa versão (com `Range`)                                      |
| POST   | `/versions/restore`            | `{path, id}` | `204`. O atual passa a versão e a escolhida fica no lugar                  |

Guarda as últimas `VERSIONS_KEEP` (10) de cada ficheiro durante `VERSIONS_DAYS` (30) dias, em
`system/versions/<id>`; não contam para as quotas. As versões ficam presas ao caminho: mudar o
nome ou mover o ficheiro deixa as antigas para trás (saem pelo prazo).

## Pedidos de ficheiros (`/file-requests` e `/public/requests`)

Um link para alguém **sem conta** enviar ficheiros para uma pasta do teu espaço, sem ver o que
lá está. Token `<id>.<HMAC>` (não guardado na BD), como nos links públicos. A página web é
`/r/<token>`.

| Método | Rota                                           | Acesso  | Corpo                                                     | Resposta                                                                            |
| ------ | ---------------------------------------------- | ------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| POST   | `/file-requests?space=`                        | sessão  | `{path, title, expiresInDays: 1\|7\|30\|null, password?}` | `201 {request: {id, token, space, path, title, hasPassword, createdAt, expiresAt}}` |
| GET    | `/file-requests`                               | sessão  | —                                                         | `{requests: [...]}`                                                                 |
| DELETE | `/file-requests/:id`                           | sessão  | —                                                         | `204` (o link deixa de funcionar; os ficheiros ficam)                               |
| GET    | `/public/requests/:token?access=`              | público | —                                                         | `{title, owner, needsPassword, expiresAt}`                                          |
| POST   | `/public/requests/:token/unlock`               | público | `{password}`                                              | `{access}` (1 h)                                                                    |
| POST   | `/public/requests/:token/upload?from=&access=` | público | `multipart/form-data`                                     | `201 {received: [nomes]}`                                                           |

Com `from`, os ficheiros ficam numa subpasta com esse nome. Contam para a quota do dono;
`unlock` e `upload` têm limite de pedidos por minuto (`AUTH_RATE_LIMIT_PER_MINUTE`).

## Fotos: cronologia e mapa (`/photos`)

Só no espaço pessoal ou no partilhado (`?space=`). Um índice na BD guarda, para cada foto e
vídeo, a data em que foi tirada e o local, lidos do EXIF (`exifr`, só os primeiros 256 KB do
ficheiro). Vídeos e fotos sem EXIF ficam com a data do ficheiro.

| Método | Rota                                  | Resposta                                                                               |
| ------ | ------------------------------------- | -------------------------------------------------------------------------------------- |
| POST   | `/photos/scan`                        | `202` com o estado. Atualiza o índice (só lê o que mudou; o que desapareceu sai)       |
| GET    | `/photos/status`                      | `{state, scannedFiles, indexed, error, finishedAt}`                                    |
| GET    | `/photos?year=&month=&limit=&offset=` | `{items: [{path, kind, mimeType, takenAt, lat, lon}], total}` (mais recentes primeiro) |
| GET    | `/photos/months`                      | `{months: [{year, month, count}]}`                                                     |
| GET    | `/photos/places`                      | `{places: [...]}` (só as que têm local; no máximo 10 000)                              |

## Pesquisa dentro dos ficheiros (`/content`)

Só no espaço pessoal ou no partilhado (`?space=`). O texto de PDF (`unpdf`), Word `.docx`
(`mammoth`), Excel `.xlsx` (textos das células), PowerPoint `.pptx` (diapositivos e notas),
LibreOffice `.odt`/`.ods`/`.odp` (o XML de dentro do ZIP, lido com `jszip`) e ficheiros de texto
(txt, md, csv, log, json, xml, html) vai para um índice
**FTS5** do SQLite com `remove_diacritics` (acentos ignorados). Ficheiros com mais de 50 MB não
são lidos; guardam-se no máximo 2 milhões de caracteres por ficheiro.

**OCR das imagens (opcional):** se o `tesseract` estiver instalado (variável `TESSERACT_PATH`,
por defeito `tesseract` no PATH), as imagens `.jpg`/`.png`/`.tif`/`.bmp`/`.webp` até 20 MB
também entram no índice, com o texto lido por OCR (`por+eng`, ou as línguas que houver).
Cada atualização volta a ver se o programa existe: instalá-lo depois não obriga a reiniciar.
Cada imagem tem no máximo 60 s; uma imagem sem texto fica no índice vazia, para não ser
relida. Limitações: HEIC e PDFs digitalizados (só imagem) não passam pelo OCR; a 1.ª
atualização com muitas fotos demora (1–3 s por foto).

| Método | Rota                       | Resposta                                                                                                  |
| ------ | -------------------------- | --------------------------------------------------------------------------------------------------------- |
| POST   | `/content/scan`            | `202` com o estado. Atualiza o índice (só lê o que mudou; o que desapareceu sai)                          |
| GET    | `/content/status`          | `{state, scannedFiles, indexed, error}`                                                                   |
| GET    | `/content/search?q=&path=` | `{results: [{path, name, snippet}]}` (até 50, os melhores primeiro; palavras encontradas entre `«` e `»`) |

Todas as palavras têm de aparecer; cada uma pode ser o início de uma palavra (`"relat"*`).

## Cofre encriptado (`/vault`)

Tudo é encriptado **na app** antes de ser enviado; o servidor guarda dados que não consegue
ler. Os blocos ficam em `vaults/<id do utilizador>/`, fora dos espaços (não aparecem na lista,
na pesquisa, nas fotos nem na análise). Apagar a conta apaga o cofre.

| Método | Rota               | Corpo                                   | Resposta                                                                          |
| ------ | ------------------ | --------------------------------------- | --------------------------------------------------------------------------------- |
| GET    | `/vault`           | —                                       | `{vault: {meta, updatedAt} \| null}`                                              |
| PUT    | `/vault`           | `{meta}` (JSON opaco da app, até 64 KB) | `{vault}`                                                                         |
| DELETE | `/vault`           | —                                       | `204` (apaga o cofre todo)                                                        |
| GET    | `/vault/blobs`     | —                                       | `{blobs: [{id, size}]}`                                                           |
| PUT    | `/vault/blobs/:id` | `application/octet-stream`              | `201 {id, size}` (em stream; até 4 GB + a encriptação; a app envia-o aos bocados) |
| GET    | `/vault/blobs/:id` | —                                       | o bloco, tal como foi enviado                                                     |
| DELETE | `/vault/blobs/:id` | —                                       | `204`                                                                             |

Formato (na app, `vault_crypto.dart`): `meta = {v, kdf: "pbkdf2-sha256", salt, iterations,
wrappedKey}`; a chave do cofre (32 bytes aleatórios) vai em `wrappedKey`, encriptada com AES-GCM
com a chave derivada da password. Cada ficheiro: `"MCV2"` + tamanho do bocado + bocados de 1 MB
(nonce 12 + dados + etiqueta 16). Cada bocado é autenticado com AAD = índice (uint32 big-endian)

- 1 byte "último bocado" (1/0), por isso trocar, repetir ou cortar bocados é detetado. A app
  ainda lê o formato antigo `"MCV1"` (sem AAD), mas só escreve `"MCV2"`. A lista dos ficheiros (nomes, tamanhos) é o bloco `index`,
  também encriptado.

## Disco de jogos (`/admin/game-disks`, só admin, servidor Linux)

| Método | Rota                             | Resposta                                                                                                                                                                      |
| ------ | -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/admin/game-disks`              | `{platform, supported, reason (platform/targetcli), privileged, disks: [{name, target, backing: {kind, path}, sizeBytes, initiator, chapUser, connected}], pools, addresses}` |
| POST   | `/admin/game-disks`              | `{name, sizeGb (10–262144), backing: {kind: zvol, pool} \| {kind: file, dir}, initiator}` → 201 `{disk, secret, addresses}` (o segredo CHAP só aparece aqui)                  |
| POST   | `/admin/game-disks/:name/delete` | `{confirmName, password}` → 204; apaga o disco e os jogos                                                                                                                     |

Ver [games-disk.md](games-disk.md).

## Discos e redundância (`/admin/disks`, só admin)

| Método | Rota                                    | Resposta                                                                                                                                                                |
| ------ | --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/admin/disks`                          | `{platform, privileged, missingTool, disks: [{id, stableId, model, serial, sizeBytes, kind, partitions, hasData, blocked}], pools: [{name, health, sizeBytes, mount}]}` |
| POST   | `/admin/disks/plan`                     | `{diskIds, layout (single/mirror/parity/parity2), name, wipe}` → `{planId, name, layout, disks, usableBytes, tolerates, commands, mount, expiresAt}`. Não apaga nada    |
| POST   | `/admin/disks/create`                   | `{planId, confirmName, password}` → 202 com o trabalho; **apaga os discos** (máx. 5 por minuto)                                                                         |
| GET    | `/admin/disks/job`                      | `{job: {state (running/done/error), name, log: [{label, command, ok, output}], mount, error}}`                                                                          |
| GET    | `/admin/disks/pools/:name`              | `{name, state, members: [{id, name, state, ok}], resilver: {active, percent, eta} \| null}`                                                                             |
| POST   | `/admin/disks/pools/:name/replace-plan` | `{member, newDiskId, wipe}` → plano (como o de criar); depois `POST /admin/disks/create` com o nome do conjunto e a password                                            |
| POST   | `/admin/disks/job/dismiss`              | 204                                                                                                                                                                     |
| POST   | `/admin/disks/job/use`                  | 202: começa a mudança de disco para `<mount>/MeuCloud`                                                                                                                  |

`blocked`: `system`, `mounted`, `pool` ou `null`. Discos com `hasData` só entram se estiverem em
`wipe`. Ver [disks.md](disks.md).

## Acesso de fora de casa (`/admin/access`, só admin)

| Método | Rota                      | Resposta                                                                                                                                                                                           |
| ------ | ------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/admin/access`           | `{settings, https: {listening, port, error}, tailscale: {installed, backendState, hostname, httpsEnabled, state, error, validTo}, domain: {state, error, validTo, port80, resolvesTo}, publicUrl}` |
| PUT    | `/admin/access/tailscale` | `{enabled}`; ligar pede o certificado em segundo plano (`state: working → ok/error`)                                                                                                               |
| PUT    | `/admin/access/domain`    | `{domain, email, publicOnly (true)}`; pede o certificado Let's Encrypt em segundo plano (máx. 5 por minuto)                                                                                        |
| DELETE | `/admin/access/domain`    | deixa de responder pelo domínio                                                                                                                                                                    |
| PATCH  | `/admin/access`           | `{domainPublicOnly?, httpsPort?}`                                                                                                                                                                  |
| GET    | `/access/public-url`      | (qualquer sessão) `{publicUrl}`: base dos links públicos, ou `null`                                                                                                                                |

Com o domínio "só links públicos", pedidos com esse `Host` só chegam a `/api/v1/public/*`,
`/api/v1/health` e à app web; o resto dá `ROUTE_NOT_FOUND`. Ver [access.md](access.md).

## Backup para fora (`/admin/backup`, só admin)

| Método | Rota                                                     | Resposta                                                                                                                                                                                                                     |
| ------ | -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/admin/backup/targets`                                  | `{targets: [{id, name, kind, settings, scheduleHour, keep, createdAt, lastRunAt, lastSuccessAt, lastError, snapshots, lastSnapshot}]}` (sem segredos)                                                                        |
| POST   | `/admin/backup/targets`                                  | `{name, kind (s3/folder/sftp), settings, secrets, password (≥ 10), scheduleHour (0–23 ou null; 3), keep (30)}` → 201 `{target, existing}`. Liga ao destino e abre o backup que lá estiver (`existing: true`) ou cria um novo |
| PATCH  | `/admin/backup/targets/:id`                              | `{name?, scheduleHour?, keep?}`                                                                                                                                                                                              |
| DELETE | `/admin/backup/targets/:id`                              | 204; o que está no destino fica lá                                                                                                                                                                                           |
| POST   | `/admin/backup/targets/:id/run`                          | 202 com o estado; o backup corre em segundo plano                                                                                                                                                                            |
| GET    | `/admin/backup/status`                                   | `{job, last}`: o que está a decorrer (`phase`, ficheiros e bytes feitos/total, `bytesUploaded`) e como acabou o último                                                                                                       |
| POST   | `/admin/backup/targets/:id/recovery-kit`                 | corpo `{currentPassword}` → `{fileName, kit}`: o destino com as chaves de acesso e as instruções (sem a password do backup); serve de `destino.json` no `cli.ts backup-restore` (máx. 5 por minuto)                          |
| POST   | `/admin/backup/targets/:id/verify`                       | `{snapshot, chunks, missing, checked, damaged}` (máx. 6 por minuto)                                                                                                                                                          |
| GET    | `/admin/backup/targets/:id/snapshots`                    | `{snapshots: [{id, createdAt, files, bytes}]}`, do mais recente                                                                                                                                                              |
| GET    | `/admin/backup/targets/:id/snapshots/:snap/browse?path=` | `{items: [{name, path, folder, size}]}`; no topo `cloud`, `external`, `database`                                                                                                                                             |
| POST   | `/admin/backup/targets/:id/snapshots/:snap/restore`      | `{path}` → 202; restaura para o sítio original sem substituir nada (o diferente fica ao lado com "(restaurado AAAA-MM-DD)")                                                                                                  |

`settings`: pasta `{path}` (absoluto, fora do armazenamento); S3 `{endpoint, region, bucket,
prefix}` + `secrets {accessKeyId, secretAccessKey}`; SFTP `{host, port, username, path}` +
`secrets {password | privateKey}` (a chave do servidor SSH fica fixada em `settings.hostKey`).
Formato e restauro completo: [backup.md](backup.md).

## Saúde dos discos (`/admin/health`, só admin)

| Método | Rota                         | Resposta                                                                                                                                    |
| ------ | ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/admin/health`              | a última verificação (faz uma se ainda não houve): `{checkedAt, source, storageAvailable, disks, pools, space, alerts: {active, resolved}}` |
| GET    | `/admin/health/alerts/count` | `{warning, critical}` (alertas ativos)                                                                                                      |
| POST   | `/admin/health/check`        | verifica agora (máx. 6 por minuto); mesma resposta do GET                                                                                   |

- `source`: `smartctl`, `windows` ou `null` (o servidor não consegue ler os discos).
- `disks[]`: `{id, name, serial, kind (hdd/ssd/nvme/unknown), sizeBytes, status
(ok/warning/critical/unknown), temperatureC, powerOnHours, wearPercent, badSectors}`; `null` =
  o sistema não deu esse valor.
- `pools[]`: `{name, state, capacityPercent}` (de `zpool list`); `space[]`: `{name, path,
totalBytes, freeBytes, status}` (um por disco físico).
- Alertas: `{id, key, severity, message, firstSeen, lastSeen, resolvedAt}`, com `message` na
  língua do `Accept-Language`. Os 20 resolvidos mais recentes.

Limites: espaço livre < 10% aviso, < 5% crítico; pool ZFS ≠ `ONLINE` crítico, ≥ 80% cheio aviso,
≥ 90% crítico; SMART a falhar crítico; setores estragados > 0, SSD com desgaste ≥ 90% ou disco a
≥ 60 °C aviso. Verificação automática a cada `HEALTH_CHECK_MINUTES` (15; 0 = desliga) e email aos
admins com email quando aparece um problema novo ou um aviso passa a crítico.

## Rede (`/network`)

| Método | Rota                                 | Acesso | Resposta                                                                          |
| ------ | ------------------------------------ | ------ | --------------------------------------------------------------------------------- |
| GET    | `/network/speedtest/download?bytes=` | sessão | `bytes` de teste (zeros, em stream; até 200 MB). A app mede o tempo               |
| PUT    | `/network/speedtest/upload`          | sessão | corpo `application/octet-stream`; `{bytes, serverMs}` (não é guardado)            |
| GET    | `/network/traffic`                   | admin  | `{available, samples: [{at, rxPerSecond, txPerSecond}]}` (últimos 60 s)           |
| POST   | `/network/internet-test`             | admin  | `{latencyMs, downloadMbps, uploadMbps, server, testedAt}`; `INTERNET_TEST_FAILED` |

O tráfego vem dos contadores do sistema (todas as placas, sem a interna): `/proc/net/dev` no
Linux, `netstat -e` no Windows e `netstat -ib` no macOS. Só se mede enquanto alguém pergunta (30 s
sem pedidos desliga). O teste de internet usa `speed.cloudflare.com` (latência = o melhor de 5
pedidos vazios; 25 MB a descarregar e 10 MB a enviar) e está limitado a 3 por minuto.

## Autenticação

| Método | Rota                              | Acesso  | Corpo                                                        | Resposta                                                                        |
| ------ | --------------------------------- | ------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------- |
| POST   | `/auth/register`                  | público | `{inviteCode, username, email, password, acceptTerms: true}` | `201 {token, user}`                                                             |
| POST   | `/auth/login`                     | público | `{username, password}`                                       | `200 {token, user}`                                                             |
| GET    | `/auth/me`                        | sessão  | —                                                            | `{user, spaces}`                                                                |
| POST   | `/auth/change-password`           | sessão  | `{currentPassword, newPassword}`                             | `{token}` (as outras sessões terminam)                                          |
| POST   | `/auth/accept-legal`              | sessão  | —                                                            | `{user}` (aceita a versão atual dos Termos)                                     |
| POST | `/auth/export-link` | sessão | — | `{access, expiresIn}` (link assinado de 15 min, só para a exportação) |
| GET | `/auth/export` | sessão ou `?access=` | — | ZIP com todos os dados da conta (ver `docs/legal/compliance.md`) |
| GET    | `/legal/license` · `/legal/terms` | —       | `?lang=pt\|en`                                               | `{version, text}` (Markdown)                                                    |
| POST   | `/auth/logout-others`             | sessão  | —                                                            | `{token}` (termina a sessão nos outros aparelhos)                               |
| POST   | `/auth/delete-account`            | sessão  | `{currentPassword}`                                          | `204`. Apaga a conta e os ficheiros pessoais; `LAST_ADMIN` se for o único admin |

Regras: nome com 3–32 caracteres `a-z 0-9 - _` (é convertido para minúsculas);
password com 8–72 caracteres. Login, registo e mudança de password têm limite de
tentativas por minuto (`AUTH_RATE_LIMIT_PER_MINUTE`).

`user` tem a forma `{id, username, role: "user"|"admin", createdAt}`.

## Convites (admin)

| Método | Rota           | Corpo                                                                | Resposta                                               |
| ------ | -------------- | -------------------------------------------------------------------- | ------------------------------------------------------ |
| POST   | `/invites`     | `{role?: "user"\|"admin", expiresInDays?: 1..30}` (defeito: user, 7) | `201 {invite}` — inclui `code`, **só nesta resposta**  |
| GET    | `/invites`     | —                                                                    | `{invites: [...]}` com `status: active\|used\|expired` |
| DELETE | `/invites/:id` | —                                                                    | `204`                                                  |

## Utilizadores (admin)

| Método | Rota                           | Resposta                                                                               |
| ------ | ------------------------------ | -------------------------------------------------------------------------------------- |
| GET    | `/users`                       | `{users: [...]}`                                                                       |
| DELETE | `/users/:id?deleteFiles=false` | `204`. Por defeito os ficheiros pessoais ficam no disco.                               |
| PUT    | `/users/:id/quota`             | Corpo `{quotaBytes: inteiro \| null}` (null = sem limite). Limita só o espaço pessoal. |

## Ficheiros

Todas as rotas aceitam `space=personal` (defeito) ou `space=shared`, e `path` relativo à
raiz do espaço, sempre com `/` (ex.: `fotos/2024/praia.jpg`).

| Método | Rota              | Parâmetros                                                    | Resposta                                                |
| ------ | ----------------- | ------------------------------------------------------------- | ------------------------------------------------------- |
| GET    | `/files`          | `space, path?`                                                | `{space, path, entries: [FileEntry]}` — pastas primeiro |
| POST   | `/files/upload`   | `space, path?` + corpo `multipart/form-data` (1–50 ficheiros) | `201 {uploaded: [FileEntry]}`                           |
| GET    | `/files/download` | `space, path`                                                 | o ficheiro, como anexo                                  |
| GET    | `/files/view`     | `space, path`                                                 | o ficheiro, `inline`, com o tipo MIME real              |
| POST   | `/files/folders`  | `space` + corpo `{path?, name}`                               | `201 {folder: FileEntry}`                               |
| DELETE | `/files`          | `space, path`                                                 | `204` (pastas são apagadas com o conteúdo)              |

```ts
FileEntry = {
  name: string;          // "praia.jpg"
  path: string;          // "fotos/praia.jpg"
  type: 'file' | 'folder';
  size: number | null;   // bytes (null em pastas)
  mimeType: string | null;
  modifiedAt: string;    // ISO 8601
}
```

Notas:

- Se já existir um ficheiro com o mesmo nome, o novo é guardado como `nome (1).ext`.
- A pasta de destino do upload é criada se não existir.
- `download` e `view` suportam `Range: bytes=início-fim` → `206 Partial Content`
  (vídeo com avanço rápido, retomar downloads).

## Exemplos (PowerShell)

```powershell
$api = 'http://localhost:3000/api/v1'
$r = Invoke-RestMethod -Method Post "$api/auth/login" -ContentType 'application/json' `
  -Body '{"username":"paulo","password":"..."}'
$h = @{ Authorization = "Bearer $($r.token)" }

(Invoke-RestMethod "$api/files?space=shared" -Headers $h).entries

curl.exe -X POST "$api/files/upload?space=shared&path=fotos" `
  -H "Authorization: Bearer $($r.token)" -F "file=@C:\fotos\praia.jpg"

Invoke-WebRequest "$api/files/download?space=shared&path=fotos/praia.jpg" -Headers $h -OutFile praia.jpg
```

## Lixo

Apagar (`DELETE /files` ou `POST /files/trash`) **não apaga logo**: o item vai para o Lixo do
espaço, de onde pode ser restaurado durante **2 horas** por defeito (`TRASH_RETENTION_HOURS`; `GET /trash` devolve-o em `retentionHours`). Depois disso é apagado de vez
automaticamente (verificação a cada minuto). O Lixo pessoal só é visto pelo dono; o
partilhado por todos. O Lixo não conta para as quotas.

| Método | Rota                    | Corpo                     | Resposta                                                             |
| ------ | ----------------------- | ------------------------- | -------------------------------------------------------------------- |
| POST   | `/files/trash?space=`   | `{paths: [...]}` (1–1000) | `{trashed: [item]}`. Valida todos antes de mover algum.              |
| GET    | `/trash?space=`         | —                         | `{items: [item]}` (mais recentes primeiro)                           |
| POST   | `/trash/restore?space=` | `{ids: [...]}`            | `{restored: [{id, path}]}`. Recria pastas; nome ocupado → `nome (1)` |
| POST   | `/trash/delete?space=`  | `{ids: [...]}`            | `204` (apaga de vez)                                                 |
| DELETE | `/trash?space=`         | —                         | `{deleted: n}` (esvazia)                                             |

`item`: `{id, name, originalPath, type, size, files, deletedAt, expiresAt}`.

Na listagem de ficheiros, as pastas têm `itemCount` (número de itens dentro) para a app poder
avisar antes de apagar uma pasta com conteúdo.

## Miniaturas

`GET /files/thumbnail?space=&path=&size=256` (`size`: 128, 256 ou 512) devolve uma miniatura
WebP de uma foto ou vídeo, sem aumentar imagens pequenas e respeitando a orientação EXIF.
São guardadas em cache em `<storage>/system/thumbnails` e geradas no máximo 3 de cada vez.

- Fotos: com a biblioteca **sharp**.
- Vídeos: imagem ao 1.º segundo, com **ffmpeg** (variável `FFMPEG_PATH`, por defeito `ffmpeg`
  no PATH). Sem ffmpeg, a resposta é `415 PREVIEW_UNAVAILABLE` e a app mostra um ícone.
- Processadores antigos sem SSE4.2 (ex.: AMD E2-1800): a biblioteca `sharp` não corre lá
  ("Illegal instruction"). O servidor testa-a num processo à parte na 1.ª miniatura; se falhar,
  arranca na mesma e todas as miniaturas (fotos e vídeos) respondem `415 PREVIEW_UNAVAILABLE`.
- Outros ficheiros ou imagens danificadas: `415 PREVIEW_UNAVAILABLE`.

## Copiar e mover

`POST /files/copy?space=<origem>` e `POST /files/move?space=<origem>` com o corpo
`{paths: [...], to: {space: "personal"|"shared", path: "pasta/destino"}}` → `{items: [entry]}`.

- Funciona entre pastas e entre espaços (pessoal ↔ partilhado).
- Valida tudo antes de mexer em algum item. Nome ocupado no destino → `nome (1)`.
- Uma pasta não pode ir para dentro dela própria (`400 INVALID_DESTINATION`).
- Mover para a pasta onde já está não muda nada.
- Quota: copiar ocupa espaço novo; mover só conta se mudar de espaço (`413 QUOTA_EXCEEDED`).

## Mudar o nome

`POST /files/rename?space=` com `{path, name}` → `{item: entry}`. Fica na mesma pasta (barras no
nome são ignoradas). Mudar só maiúsculas/minúsculas é permitido. Nome já usado →
`409 ALREADY_EXISTS`; nome inválido → `400 INVALID_NAME`; raiz → `400 CANNOT_RENAME_ROOT`.

## Pesquisa

`GET /files/search?space=&path=&q=` → `{space, path, query, entries: [entry], truncated}`.
Procura em `path` e em todas as subpastas. Cada palavra de `q` tem de aparecer no nome, por
qualquer ordem, sem distinguir maiúsculas nem acentos. Os resultados mais perto da pasta
atual vêm primeiro (pesquisa em largura). No máximo 200 resultados: `truncated: true` indica
que há mais.

## Envios retomáveis

É o envio que a app usa: o ficheiro vai em pedaços e, se a ligação cair, continua de onde
parou (o mesmo princípio do protocolo [tus](https://tus.io)). O envio multipart
(`POST /files/upload`) continua disponível.

| Método | Rota              | Corpo / cabeçalhos                                                                   | Resposta                                                 |
| ------ | ----------------- | ------------------------------------------------------------------------------------ | -------------------------------------------------------- |
| POST   | `/uploads?space=` | `{path, name, size}`                                                                 | `201 {id, name, folder, size, offset: 0, chunkSize}`     |
| GET    | `/uploads/:id`    | —                                                                                    | estado, com `offset` = bytes já recebidos                |
| PATCH  | `/uploads/:id`    | `Content-Type: application/offset+octet-stream`, `Upload-Offset: n`, bytes do pedaço | estado + `done` e `item` (a entrada final quando `done`) |
| DELETE | `/uploads/:id`    | —                                                                                    | `204` (cancela e apaga o temporário)                     |

- A quota e o tamanho máximo verificam-se logo ao criar (`413 QUOTA_EXCEEDED` / `FILE_TOO_LARGE`).
- `Upload-Offset` tem de ser igual ao que o servidor já tem; senão `409 UPLOAD_CONFLICT` com
  `details.offset` (a app pergunta com `GET` e continua daí).
- Os bytes ficam em `<storage>/system/uploads/<id>.part`. O que chegou antes de uma falha de
  rede conta. No último byte, o ficheiro vai para a pasta de destino (rename atómico; nome
  ocupado → `nome (1)`).
- Cada envio é só de quem o criou. Envios sem atividade há 24 h são apagados.
- **Enviar pastas:** `path` pode incluir subpastas que ainda não existem (ex.:
  `docs/Fotos/2024`). São criadas logo ao criar o envio; as partes novas ficam com o nome
  limpo como os ficheiros (ex.: `Fotos: 2024` → `Fotos_ 2024`), as que já existem ficam
  como estão. Se uma delas for um ficheiro → `400 NOT_A_FOLDER`. Pastas vazias criam-se
  com `POST /files/folders`.

## Links públicos

Um link dá acesso a UM ficheiro ou pasta a quem o tiver, **sem conta**. A página pública é a
versão web da app em `/s/<token>`.

| Método | Rota            | Corpo                                                                    | Resposta                                                     |
| ------ | --------------- | ------------------------------------------------------------------------ | ------------------------------------------------------------ |
| POST   | `/links?space=` | `{path, expiresInDays?: 1\|7\|30\|null, password?}` (por defeito 7 dias) | `201 {link}`                                                 |
| GET    | `/links`        | —                                                                        | `{links: [...]}` os links de quem pede (incluindo expirados) |
| DELETE | `/links/:id`    | —                                                                        | `204` revogado (só o dono ou um admin)                       |

`link`: `{id, token, space, path, name, type, hasPassword, createdAt, expiresAt}`.

- O token é `<id>.<assinatura>`: um HMAC do id com um segredo do servidor. **Não fica guardado
  na BD**: quem vê a BD não consegue abrir os links. O dono pode copiá-lo outra vez a qualquer
  momento, e revogar apaga a linha.
- O link aponta para o caminho: se o item mudar de nome, sair do sítio ou for apagado, o link
  deixa de funcionar (`404 LINK_NOT_FOUND`). Links expirados são apagados de minuto a minuto.

**Sem sessão** (quem abre o link). `access` só é preciso em links com password:

| Método | Rota                                           | Resposta                                                                                                                   |
| ------ | ---------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| GET    | `/public/:token`                               | `{name, type, size, mimeType, expiresAt, needsPassword}`; com password e sem acesso: só `{needsPassword: true, expiresAt}` |
| POST   | `/public/:token/unlock`                        | Corpo `{password}` → `{access, expiresIn: "1h"}` (limite de tentativas por minuto)                                         |
| GET    | `/public/:token/files?path=&access=`           | Conteúdo da pasta partilhada (`path` relativo a ela)                                                                       |
| GET    | `/public/:token/view?path=&access=`            | Ver (com Range)                                                                                                            |
| GET    | `/public/:token/download?path=&access=`        | Descarregar (com Range)                                                                                                    |
| GET    | `/public/:token/thumbnail?path=&size=&access=` | Miniatura WebP                                                                                                             |

- `path` nunca sai da pasta partilhada (`../` → `400 INVALID_PATH`). Os caminhos devolvidos são
  relativos a ela: quem abre o link não vê as pastas do dono.
- O `access` do `/unlock` é um token de 1 h só para esse link; não serve como sessão da API.

## Partilhar pastas com pessoas da cloud

Uma pasta do espaço **pessoal** pode ser partilhada com outras pessoas do servidor, com
permissão de "só ver" ou "pode editar".

| Método | Rota               | Corpo                               | Resposta                                                                     |
| ------ | ------------------ | ----------------------------------- | ---------------------------------------------------------------------------- |
| POST   | `/shares`          | `{path, username, canEdit?: false}` | `201 {share}`. Se já estiver partilhada com essa pessoa, só muda a permissão |
| GET    | `/shares`          | —                                   | `{shares}` as que eu criei (com `path`)                                      |
| GET    | `/shares/incoming` | —                                   | `{shares}` as partilhadas comigo (sem `path`: não revela onde a pasta está)  |
| PUT    | `/shares/:id`      | `{canEdit}`                         | `{share}` (só o dono)                                                        |
| DELETE | `/shares/:id`      | —                                   | `204`: o dono deixa de partilhar, ou quem recebeu sai da pasta               |

`share`: `{id, name, path?, owner, user, canEdit, createdAt}`.

**Trabalhar na pasta:** as rotas de `/files` e `/uploads` aceitam `?share=<id>`. Os caminhos
passam a ser relativos à pasta partilhada (`''` = a própria pasta) e `../` não sai dela.

- "Só ver": listar, pesquisar, ver, descarregar e miniaturas. O resto → `403 FORBIDDEN`.
- "Pode editar": também enviar, criar pastas, mudar o nome, apagar, copiar e mover (só dentro
  da pasta partilhada).
- O que se envia fica no espaço do dono e **conta para a quota do dono**. O que se apaga vai
  para o **Lixo do dono**, que o pode restaurar.
- Se a pasta for apagada ou mudar de nome, a partilha deixa de funcionar (`404 SHARE_NOT_FOUND`).

## Descarregar em ZIP

| Método | Rota              | Parâmetros                                                         | Resposta                                                               |
| ------ | ----------------- | ------------------------------------------------------------------ | ---------------------------------------------------------------------- |
| GET    | `/files/zip`      | `space`, `share?`, `paths` (repetido: `paths=a&paths=b`, até 1000) | `application/zip`                                                      |
| POST   | `/files/zip-link` | Query `space`, `share?`; corpo `{paths}`                           | `{access, expiresIn}`: link assinado de 15 min, só para ESTES caminhos |

- Pastas vão com tudo o que têm dentro (incluindo pastas vazias); envios a meio (`.part`) não.
- Os nomes no ZIP começam no item escolhido (ex.: `Férias/2024/mar.txt`); itens com o mesmo
  nome ficam `nome (1)`. Nome do ficheiro: `<item>.zip` se for um só, senão `meu-cloud.zip`.
- Gerado **em stream** (os bytes saem à medida que os ficheiros são lidos), sem compressão
  (fotos e vídeos já vêm comprimidos) e com ZIP64 (mais de 4 GB). Máximo 50 000 ficheiros.
- Na web usa-se `?access=` do `/zip-link` (o browser não envia o cabeçalho `Authorization`).

## Recentes e favoritos

| Método | Rota            | Parâmetros        | Resposta                                                                                     |
| ------ | --------------- | ----------------- | -------------------------------------------------------------------------------------------- |
| GET    | `/files/recent` | `space`, `share?` | `{entries}`: os 50 ficheiros modificados há menos tempo em todo o espaço                     |
| GET    | `/favorites`    | —                 | `{favorites: [{space, entry, createdAt}]}` os favoritos de quem pede, mais recentes primeiro |
| POST   | `/favorites`    | `space`, `path`   | `201 {favorite}` (marcar outra vez não duplica)                                              |
| DELETE | `/favorites`    | `space`, `path`   | `204`                                                                                        |

- Os recentes percorrem o disco (como a pesquisa): só ficheiros, sem envios a meio.
- Os favoritos guardam o caminho: se o item mudar de nome ou for apagado, sai da lista sozinho
  na próxima vez que ela é pedida.
