# Referência da API

Base: `http://<servidor>:3000/api/v1`

Rotas protegidas exigem o cabeçalho `Authorization: Bearer <token>`.
Respostas em JSON (exceto download/visualização). Erros: ver [errors.md](errors.md).

## Sistema

| Método | Rota | Acesso | Descrição |
| --- | --- | --- | --- |
| GET | `/health` | público | `200 {status:"ok"}` ou `503 {status:"degraded"}` se o disco estiver indisponível |
| GET | `/admin/storage` | admin | Espaço total/livre/usado no disco e número de utilizadores |
| GET | `/storage?refresh=false` | sessão | Estado do armazenamento (ver abaixo). `refresh=true` recalcula sem cache |
| PUT | `/admin/storage/quota` | admin | Corpo `{quotaBytes: inteiro \| null}`: quota de toda a cloud (pessoais + partilhado) |

`GET /storage` devolve:

```json
{
  "location": { "available": true, "path": "/mnt/cloud" },
  "disk": { "totalBytes": 0, "freeBytes": 0, "usedBytes": 0 },
  "cloud": { "usedBytes": 0, "files": 0, "personalBytes": 0, "sharedBytes": 0, "sharedFiles": 0, "users": 0, "quotaBytes": null },
  "me": { "bytes": 0, "files": 0, "quotaBytes": null },
  "users": [{ "id": 1, "username": "paulo", "bytes": 0, "files": 0, "quotaBytes": null }],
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

## Autenticação

| Método | Rota | Acesso | Corpo | Resposta |
| --- | --- | --- | --- | --- |
| POST | `/auth/register` | público | `{inviteCode, username, password}` | `201 {token, user}` |
| POST | `/auth/login` | público | `{username, password}` | `200 {token, user}` |
| GET | `/auth/me` | sessão | — | `{user, spaces}` |
| POST | `/auth/change-password` | sessão | `{currentPassword, newPassword}` | `{token}` (as outras sessões terminam) |

Regras: nome com 3–32 caracteres `a-z 0-9 - _` (é convertido para minúsculas);
password com 8–72 caracteres. Login, registo e mudança de password têm limite de
tentativas por minuto (`AUTH_RATE_LIMIT_PER_MINUTE`).

`user` tem a forma `{id, username, role: "user"|"admin", createdAt}`.

## Convites (admin)

| Método | Rota | Corpo | Resposta |
| --- | --- | --- | --- |
| POST | `/invites` | `{role?: "user"\|"admin", expiresInDays?: 1..30}` (defeito: user, 7) | `201 {invite}` — inclui `code`, **só nesta resposta** |
| GET | `/invites` | — | `{invites: [...]}` com `status: active\|used\|expired` |
| DELETE | `/invites/:id` | — | `204` |

## Utilizadores (admin)

| Método | Rota | Resposta |
| --- | --- | --- |
| GET | `/users` | `{users: [...]}` |
| DELETE | `/users/:id?deleteFiles=false` | `204`. Por defeito os ficheiros pessoais ficam no disco. |
| PUT | `/users/:id/quota` | Corpo `{quotaBytes: inteiro \| null}` (null = sem limite). Limita só o espaço pessoal. |

## Ficheiros

Todas as rotas aceitam `space=personal` (defeito) ou `space=shared`, e `path` relativo à
raiz do espaço, sempre com `/` (ex.: `fotos/2024/praia.jpg`).

| Método | Rota | Parâmetros | Resposta |
| --- | --- | --- | --- |
| GET | `/files` | `space, path?` | `{space, path, entries: [FileEntry]}` — pastas primeiro |
| POST | `/files/upload` | `space, path?` + corpo `multipart/form-data` (1–50 ficheiros) | `201 {uploaded: [FileEntry]}` |
| GET | `/files/download` | `space, path` | o ficheiro, como anexo |
| GET | `/files/view` | `space, path` | o ficheiro, `inline`, com o tipo MIME real |
| POST | `/files/folders` | `space` + corpo `{path?, name}` | `201 {folder: FileEntry}` |
| DELETE | `/files` | `space, path` | `204` (pastas são apagadas com o conteúdo) |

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
