# Armazenamento e redundância de discos

Objetivo: **se um disco do DAS avariar, não se perde nada**, e o servidor nunca escreve
ficheiros fora da zona protegida.

## Três camadas de proteção

| Camada | Protege contra | Onde |
| --- | --- | --- |
| 1. **Redundância (espelho)** | Avaria de um disco | Na app: **Discos e redundância** (ZFS, Storage Spaces ou AppleRAID) — [disks.md](disks.md) |
| 2. **Snapshots** | Apagar por engano, ransomware, bug da app | ZFS, automático — Fase 4 |
| 3. **Backup externo** | Incêndio, roubo, avaria do DAS inteiro, erro humano grave | Na app: **Backup para fora** (nuvem S3, disco ou SFTP, encriptado) — [backup.md](backup.md) |

> **RAID/espelho NÃO é backup.** Se apagares um ficheiro, ele é apagado nos dois discos ao
> mesmo tempo. Por isso as camadas 2 e 3 também são necessárias.

**Saber a tempo.** A app tem uma página "Saúde dos discos" (Armazenamento, só admin) que lê o
SMART de cada disco, o estado dos pools ZFS e o espaço livre, e avisa (na app e por email) quando
um disco começa a falhar, um pool fica `DEGRADED` ou o espaço acaba. Um espelho só protege se a
avaria for vista e o disco trocado antes de falhar o segundo. Para os dados SMART no Linux:
`sudo apt install smartmontools` (o servidor precisa de permissão para ler os discos; no Windows
não é preciso instalar nada).

## Porque a redundância não é feita pela aplicação

Seria possível a app gravar cada ficheiro em dois discos, mas isso é frágil (o que acontece
se falhar a meio? como se reconstrói um disco novo?). Os sistemas de ficheiros com
redundância resolvem isto há décadas, de forma testada:

- escrevem em todos os discos **ao mesmo tempo**;
- quando um disco morre, continuam a funcionar com o outro;
- ao trocar o disco, **reconstroem-no sozinhos**.

A aplicação só vê uma pasta (`STORAGE_DIR`) e não precisa de saber quantos discos há.

## Escolher o disco: assistente inicial

Na primeira vez, sem `STORAGE_DIR`, o servidor arranca em **modo de configuração**:

1. Mostra na sua janela um código de uso único (8 caracteres sem letras que se confundem,
   ex.: `K7QP-2M9X`). Sem ele, nenhum passo do assistente funciona (limite de 10 tentativas
   por minuto). Quem não tem acesso ao servidor não o vê, por isso não o consegue configurar
   nem tornar-se administrador, mesmo chegando à página primeiro. Não há exceção para pedidos
   do próprio PC: atrás de um proxy ou em Docker, todos parecem vir de lá.
2. Lista os discos (`storage/disks.ts`, sem programas externos): letras de disco no Windows,
   `/proc/mounts` no Linux (ext4, XFS, Btrfs, **ZFS**, NTFS, exFAT e pastas de rede NFS/SMB) e
   `/Volumes` no macOS, com o espaço livre de cada. Recomenda o maior disco local que não é o do
   sistema e avisa se se escolher o do sistema ou um de rede. Também aceita uma pasta escrita
   à mão.
3. Cria `<disco>/MeuCloud` (tem de estar vazia ou não existir; o servidor testa se consegue
   escrever). Se já lá estiver uma cloud (o marcador `.meu-cloud-storage`), **reutiliza-a**:
   reinstalar o servidor não perde nada.
4. Cria a conta de administrador e entra logo.

## Pastas que já existem nos discos

Os discos podem já ter dados (fotos antigas, documentos). O assistente nunca os apaga: cria só
a pasta `MeuCloud`. Para os pôr na cloud **sem os copiar**, o admin usa **Armazenamento →
Pastas dos discos**: escolhe o disco e a pasta, dá-lhe um nome e decide quem a vê (todos a ver,
todos a editar, ou pessoa a pessoa). A pasta aparece no separador **Comigo** de quem tem acesso.

- Os pedidos usam `?external=<id>`; a raiz é a própria pasta e `resolveInside` impede sair dela.
  Não se pode juntar uma pasta da cloud (nem uma que a contenha).
- Não conta para as quotas (é outro disco). Os envios retomáveis acabam lá: como o `.part`
  está no disco da cloud, o `rename` passa a cópia + apagar quando os discos são diferentes
  (`EXDEV`).
- **Apagar lá é definitivo**: o Lixo vive no disco da cloud. A app avisa antes, e por defeito o
  admin partilha só para ver.
- Tirar a pasta da cloud só apaga o registo; os ficheiros ficam no disco. Se o disco estiver
  desligado, a pasta aparece como indisponível (`EXTERNAL_UNAVAILABLE`).

## Mudar de disco

Em **Armazenamento → Mudar de disco** (só admin). O servidor:

1. Põe a cloud **só de leitura**: ver e descarregar continua; enviar, apagar e mudar o nome
   respondem `STORAGE_READ_ONLY` até ao fim. A limpeza do Lixo e dos envios abandonados
   também pára, para nada mudar a meio.
2. Faz a lista de todos os ficheiros e **copia-os**, mantendo as datas. A base de dados é
   copiada com `VACUUM INTO`: uma cópia consistente mesmo com ela aberta.
3. **Verifica** que cada ficheiro existe no disco novo com o mesmo tamanho.
4. Só então escreve o marcador no disco novo, guarda a escolha em `settings.json` e reabre
   tudo a partir dele, **sem desligar o processo** (a app nota uma pausa de um instante).

O disco antigo **nunca é alterado**: se algo falhar, a cloud continua lá; se correr bem, a
cópia antiga fica para voltar atrás e o admin apaga-a quando quiser. Cancelar a meio apaga só a
cópia incompleta. Com `STORAGE_DIR` no ambiente (`.env`, Docker), quem manda é o ambiente e a app
explica que é preciso mudá-lo lá.

A escolha fica em `CONFIG_DIR/settings.json` (por defeito `backend/config/`), **fora** do
armazenamento: é esse ficheiro que diz onde ele está. `STORAGE_DIR` no ambiente tem sempre
prioridade (Docker, systemd).

## Opções (decidir na Fase 4, conforme os discos)

| Discos | Recomendação | Notas |
| --- | --- | --- |
| **2 iguais** | **ZFS mirror** ⭐ | Cada ficheiro existe nos 2 discos. Deteta e **corrige** corrupção silenciosa (checksums). Snapshots incluídos. |
| 3–4 iguais | ZFS RAIDZ1 | Perde-se só 1 disco de espaço. Aguenta 1 avaria. |
| 5+ | ZFS RAIDZ2 | Aguenta 2 avarias em simultâneo. |
| Tamanhos diferentes | Btrfs RAID1 ou mergerfs + SnapRAID | Btrfs aproveita melhor discos desiguais; SnapRAID protege só após cada `sync` (não é em tempo real). |

### Exemplo: ZFS mirror com 2 discos (Ubuntu)

```bash
sudo apt install zfsutils-linux smartmontools

# Usar SEMPRE os ids estáveis dos discos (não /dev/sdX, que pode mudar)
ls -l /dev/disk/by-id/

sudo zpool create -o ashift=12 -m /mnt/cloud cloud mirror \
  /dev/disk/by-id/usb-DISCO_A /dev/disk/by-id/usb-DISCO_B
sudo zfs set compression=lz4 atime=off cloud

# Verificar integridade de todos os dados (agendar mensalmente)
sudo zpool scrub cloud
zpool status cloud
```

Se um disco avariar, `zpool status` mostra `DEGRADED` e tudo continua a funcionar.
Para substituir: `sudo zpool replace cloud <disco-antigo> /dev/disk/by-id/<disco-novo>`.

### Cuidados com DAS por USB

- A caixa deve mostrar os discos **individualmente** (modo JBOD/"single"), sem RAID por hardware.
- Preferir USB 3 com **UASP**, ligado diretamente ao PC (sem hubs).
- Monitorizar os discos com `smartctl -a` (algumas caixas USB escondem o SMART).

## Proteção contra disco desmontado (já implementada)

Em Linux, se o DAS se desligar, `/mnt/cloud` continua a existir mas **vazia, no disco do
sistema**. Sem proteção, o servidor aceitaria uploads para lá — ficheiros fora da redundância,
que "desapareceriam" quando o DAS voltasse.

Por isso, `npm run cli -- init-storage` cria o ficheiro-marcador `.meu-cloud-storage` na
raiz do armazenamento (que fica dentro do volume ZFS). O servidor:

- **recusa arrancar** se o marcador não existir;
- verifica-o **em cada operação de ficheiros** e responde `503 STORAGE_UNAVAILABLE` se faltar;
- reporta `status: "degraded"` em `/api/v1/health`.

Na Fase 4 junta-se ainda, no serviço systemd: `RequiresMountsFor=/mnt/cloud`.

## Organização no disco

```
/mnt/cloud/                    (STORAGE_DIR)
├── .meu-cloud-storage         marcador
├── system/meu-cloud.db        base de dados (utilizadores, convites)
├── users/<id>/                espaço pessoal de cada utilizador
└── shared/                    espaço partilhado
```

A base de dados fica **dentro** do armazenamento para estar também protegida pelo espelho.
Os ficheiros são guardados com os nomes originais: mesmo sem a aplicação, ligando um dos
discos a outro PC Linux, consegue-se recuperar tudo.
