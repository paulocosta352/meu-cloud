# Backup do servidor para fora

O espelho (ZFS) protege de **um disco** avariar. Não protege de incêndio, roubo, um raio na
fonte que queima os discos todos, ou de apagar sem querer. Para isso é preciso uma cópia
**fora de casa**: é isto.

Na app: **Armazenamento → Backup para fora** (só o admin).

## O que entra

- Os ficheiros de toda a gente (pessoais e partilhados), as versões e o cofre (que já vai
  encriptado pela app).
- A **base de dados** (contas, partilhas, links, …), numa cópia consistente feita com o
  servidor ligado (`VACUUM INTO`).
- As **pastas dos discos** que o admin juntou ao meu-cloud.
- Fica de fora o que se refaz sozinho: miniaturas, envios a meio e o Lixo.

## Destinos

| Destino | Para quê | Notas |
| --- | --- | --- |
| **Nuvem S3** | Backblaze B2, Cloudflare R2, Wasabi, AWS, MinIO | Cria um bucket e uma chave **só para esse bucket**. Endpoint vazio = AWS. |
| **Pasta/disco** | Disco USB, pasta de rede montada (NAS de um familiar por SMB/NFS) | Caminho absoluto no servidor; não pode ser dentro do armazenamento. |
| **SFTP** | Qualquer máquina com SSH (Raspberry Pi em casa de alguém, VPS) | Password ou chave privada. A chave do servidor SSH fica **fixada** na 1.ª ligação: se mudar, o backup recusa (proteção contra um servidor falso pelo meio). |

Pode haver vários destinos (ex.: um disco USB em casa **e** a nuvem). Cada um tem horário
próprio (por defeito todos os dias às 03:00; se o servidor estava desligado, corre logo que
puder) e guarda os últimos 30 backups.

## Como funciona (e porque é seguro)

1. **Encriptado antes de sair do servidor.** Na 1.ª vez são criadas duas chaves aleatórias
   (AES-256) e guardadas no destino, no ficheiro `config`, encriptadas com a **password do
   backup** (scrypt, N = 2¹⁷ — adivinhar passwords sai caro). Quem tiver o destino vê só bytes
   sem sentido, nem os nomes dos ficheiros.
2. **Em blocos de ~4 MB (entre 1 e 12 MB), cortados pelo conteúdo, cada um guardado uma vez.**
   O corte é onde um hash rolante dos últimos 32 bytes calha num padrão (FastCDC): depois de
   uma alteração no meio de um ficheiro, os cortes voltam a cair nos mesmos sítios e só os
   blocos à volta da alteração mudam. A tabela do hash vem de uma chave secreta do backup
   (como no Borg), para os tamanhos dos blocos não denunciarem ficheiros conhecidos. O nome de cada bloco é um HMAC do conteúdo
   (com uma chave secreta: o destino não consegue saber se tens um ficheiro conhecido). Blocos
   iguais — o mesmo ficheiro em duas pastas, ou um ficheiro que não mudou — enviam-se uma vez.
3. **Incremental.** Ficheiros com o mesmo tamanho e data do último backup nem são relidos.
   Normalmente um backup diário só envia o que mudou nesse dia.
4. **Cada backup é uma "fotografia" completa:** uma lista (comprimida e encriptada) de todos os
   ficheiros e dos seus blocos, em `snapshots/<data>`. Apagar backups antigos apaga só os blocos
   que nenhum outro usa.
5. **Tudo autenticado (AES-GCM).** Um bloco estragado ou trocado de sítio não se desencripta:
   o restauro falha em vez de devolver um ficheiro errado. **Verificar** (no menu do destino)
   confirma que todos os blocos do último backup existem e descarrega e desencripta uma amostra.
6. Os segredos (password do backup, chaves S3, password SFTP) ficam na base de dados do servidor
   encriptados com uma chave derivada do segredo do servidor (`config/settings.json`), para os
   backups automáticos funcionarem sem ninguém.

No destino fica:

```
config              as chaves, encriptadas com a password
data/ab/ab12…       os blocos (encriptados)
snapshots/2026-…    a lista de ficheiros de cada backup (encriptada)
```

## Kit de recuperação

Se o servidor se perder (ou arder), a configuração do destino perde-se com ele. Por isso, logo
depois de juntar um destino, descarrega o **kit de recuperação**: no menu do destino (⋮) →
**Kit de recuperação**. A app pede a password da tua conta (o kit leva as chaves de acesso ao
destino) e grava `meu-cloud-recuperacao-<nome>.json`, com:

- o destino (tipo, bucket/pasta/servidor, a chave SFTP fixada) e as chaves de acesso;
- as instruções para restaurar, em português e inglês.

**Não leva a password do backup**, de propósito: guarda o kit e a password em sítios diferentes
(ex.: o kit numa pen noutra casa, a password no gestor de passwords). Quem encontrar só o kit
chega ao destino mas não consegue ler nada.

O kit é o próprio `destino.json` da secção "Servidor perdido": usa-se diretamente no comando.
Se mudares as chaves de acesso do destino, descarrega um kit novo.

## A password do backup

**Sem ela não se recupera nada** — nem tu, nem ninguém. Guarda-a num gestor de passwords **e**
em papel, fora de casa (se a casa arder, o papel que estava ao lado do servidor também arde).

## Alertas

Na **Saúde dos discos** aparece um aviso (e email aos admins) se o último backup de um destino
falhou ou se um destino com horário está há mais de 2 dias sem um backup bem-sucedido.

## Restaurar pela app

Em **Ver e restaurar** escolhe-se o backup (data) e navega-se pelas pastas. **Restaurar** num
ficheiro ou pasta põe-nos de volta onde estavam:

- o que não existe é reposto;
- o que lá está igual fica;
- o que lá está **diferente não é tocado**: a versão do backup fica ao lado, com
  `(restaurado AAAA-MM-DD)` no nome.

Nada é apagado nem substituído. A base de dados não se restaura pela app (substituí-la com o
servidor ligado estragava tudo) — ver a seguir.

## Servidor perdido: restaurar tudo

Numa máquina nova, com o meu-cloud instalado (sem configurar):

1. Usa o **kit de recuperação** como `destino.json` (ver acima). Sem kit, cria o ficheiro à mão:

   ```json
   { "kind": "s3",
     "settings": { "endpoint": "https://s3.eu-central-003.backblazeb2.com",
                   "region": "eu-central-003", "bucket": "o-meu-bucket", "prefix": "meu-cloud" },
     "secrets": { "accessKeyId": "…", "secretAccessKey": "…" } }
   ```

   ```json
   { "kind": "folder", "settings": { "path": "/mnt/usb/meu-cloud-backup" } }
   ```

   ```json
   { "kind": "sftp",
     "settings": { "host": "pi.exemplo.pt", "port": 22, "username": "backup", "path": "meu-cloud" },
     "secrets": { "password": "…" } }
   ```

2. Vê os backups e restaura (pede a password do backup):

   ```bash
   cd backend
   node src/cli/cli.ts backup-list destino.json
   node src/cli/cli.ts backup-restore destino.json /srv/restauro            # o mais recente
   node src/cli/cli.ts backup-restore destino.json /srv/restauro --snapshot 2026-11-29T03-00-00-000Z
   ```

   (Sem `.env` nem configuração: numa máquina nova o `npm run cli` não serve, por isso usa-se o
   `node` diretamente.) Fica `/srv/restauro/storage` (o armazenamento, já com a base de dados e o marcador) e
   `/srv/restauro/discos` (as pastas dos discos, uma pasta cada).

3. Aponta `STORAGE_DIR` para `/srv/restauro/storage` (ou copia-a para o disco novo) e arranca o
   servidor. As contas, partilhas e ficheiros voltam como estavam. As sessões antigas deixam de
   valer (o segredo do servidor é novo): toda a gente volta a entrar com a sua password.
4. Na app, em Backup para fora, **remove** o destino antigo (os segredos dele foram guardados
   com o segredo do servidor antigo e já não se leem) e **junta-o outra vez** com a mesma
   password: os backups antigos aparecem e o próximo backup continua de onde estava.

## Limitações

- Backups feitos antes dos blocos variáveis (blocos fixos de 4 MB) continuam a ler-se e os
  ficheiros que não mudaram reaproveitam esses blocos; um ficheiro alterado passa a ser
  guardado com os blocos novos (uma vez, a 1.ª vez que muda).
- Um backup de cada vez (os destinos com o mesmo horário correm um a seguir ao outro).
- A 1.ª cópia para a nuvem de muitos GB demora o que a internet deixar (ex.: 1 TB a 50 Mbps
  de envio ≈ 2 dias). Os seguintes são rápidos.
