# Discos e redundância pela app

Na app: **Armazenamento → Discos e redundância** (só o admin). Escolhe-se **quantos e quais**
discos e **como juntá-los**; o servidor usa a ferramenta do próprio sistema:

| Sistema | Ferramenta | Tipos |
| --- | --- | --- |
| Linux | **ZFS** (`zpool`) — `sudo apt install zfsutils-linux` | um disco, espelho, RAIDZ1, RAIDZ2 |
| Windows | **Storage Spaces** (vem com o Windows) | um disco, espelho (2 cópias), paridade |
| macOS | **AppleRAID** (`diskutil`) | um disco, espelho |

| Tipo | Discos | Espaço útil | Aguenta avarias de |
| --- | --- | --- | --- |
| Um disco | 1 | o disco | 0 (o backup para fora é o que salva) |
| Espelho | 2+ | o disco mais pequeno (Windows: metade do total) | todos menos 1 (Windows: 1) |
| Paridade | 3+ | (n − 1) × o mais pequeno | 1 |
| Paridade dupla (Linux) | 4+ | (n − 2) × o mais pequeno | 2 |

Discos de tamanhos diferentes contam todos como o mais pequeno.

## Como funciona

1. **Ver:** os discos físicos (modelo, tamanho, tipo, número de série, partições) e os
   conjuntos que já existem.
2. **Escolher** os discos e o tipo; a app mostra logo o espaço útil e quantas avarias aguenta.
3. **Rever o plano:** o servidor valida tudo e devolve os discos que vão ser **apagados** e os
   **comandos exatos** que vão correr (ex.: `zpool create … raidz1 /dev/disk/by-id/…`).
   Nada é apagado aqui.
4. **Confirmar:** escrever o nome do conjunto e a password do admin.
5. O servidor corre os comandos por ordem e mostra cada um (e o resultado). Em Linux o
   conjunto fica em `/srv/<nome>`, em macOS em `/Volumes/<nome>`, no Windows numa letra nova.
6. **Usar para o meu-cloud:** começa a [mudança de disco](storage.md) para `<conjunto>/MeuCloud`
   — copia tudo e o armazenamento atual fica intacto.

## Proteções (no servidor, não só na app)

- **Nunca** se escolhe o disco do sistema, um disco montado (inclui o do armazenamento atual
  e os das pastas dos discos) nem um disco que já está noutro conjunto (ZFS, RAID).
  No macOS, por cautela, um disco interno com APFS conta como do sistema.
- **Discos com dados** (partições) ficam bloqueados até o admin marcar, disco a disco, "sei que
  tem dados e quero apagá-los"; a app mostra as partições (nome, tipo, tamanho).
- **Plano com prazo** (10 minutos; um plano novo anula o anterior) e com a identidade de cada
  disco (caminho, número de série, tamanho, modelo). Ao confirmar, o servidor lê os discos outra
  vez: se algum mudou (trocado de porta, desligado, montado entretanto), recusa.
- **Password do admin** e o **nome do conjunto** escrito à mão; no máximo 5 tentativas por
  minuto.
- Só um conjunto a ser criado de cada vez; cada comando fica no registo que a app mostra.
- Precisa de **administrador** (root no Linux/macOS, "Executar como administrador" no
  Windows). Sem isso, a app explica e não deixa avançar.

Os comandos usados:

- **Linux:** `wipefs -a <disco>` (só nos discos com dados confirmados) e
  `zpool create -f -o ashift=12 -O compression=lz4 -O atime=off -O xattr=sa -m /srv/<nome> <nome> [mirror|raidz1|raidz2] /dev/disk/by-id/…`
  (nomes `by-id`: não mudam se os discos trocarem de porta).
- **Windows:** `Clear-Disk -RemoveData` (discos com dados confirmados); um disco:
  `Initialize-Disk` + `New-Partition` + `Format-Volume NTFS`; vários: `New-StoragePool` +
  `New-VirtualDisk -ResiliencySettingName Mirror|Parity` + formatar em NTFS.
- **macOS:** um disco: `diskutil eraseDisk APFS <nome> GPT <disco>`; espelho:
  `diskutil appleRAID create mirror <nome> JHFS+ <discos…>`.

## Trocar um disco (avariado ou não)

Em **Discos e redundância**, tocar num conjunto abre-o: o estado, cada disco (✓ ou ✗) e a
**reconstrução** em curso (percentagem e tempo que falta), atualizados a cada poucos segundos.

1. Liga um disco novo (do mesmo tamanho ou maior).
2. No disco avariado (ou noutro que queiras substituir, ex.: por um maior), **Trocar** → escolhe
   o disco novo (só discos livres; com dados, só depois de marcar "sei que tem dados").
3. **Rever o plano** (os comandos exatos) → escrever o nome do conjunto e a password, como ao
   criar.
4. O sistema reconstrói os dados no disco novo; os ficheiros continuam acessíveis. Quando acaba,
   o conjunto volta a ONLINE.

Comandos: no Linux `zpool replace -f <conjunto> <disco antigo> <disco novo>` (o disco antigo
pode ser o número interno que o ZFS mostra quando o disco desapareceu); no Windows
`Add-PhysicalDisk` (novo), `Set-PhysicalDisk -Usage Retired` + `Repair-VirtualDisk` e
`Remove-PhysicalDisk` (antigo); no macOS `diskutil appleRAID repairMirror <conjunto> <disco novo>`
(apaga o disco novo, junta-o ao espelho e reconstrói) e `diskutil appleRAID remove <disco antigo>
<conjunto>`, usando os UUID que o `diskutil appleRAID list` mostra. No macOS só se troca um disco
**avariado ou em falta**: tirar um disco bom de um espelho enquanto o novo reconstrói deixava os
dados com uma cópia só.

## Experimentar antes, numa máquina virtual (recomendado)

Os testes automáticos usam discos a fingir: **nunca** correm estes comandos. Antes de usar em
discos com coisas tuas, experimenta numa VM com discos virtuais:

1. VirtualBox (ou Hyper-V/UTM): cria uma VM com o sistema que vais usar e junta-lhe **3 discos
   virtuais** pequenos (ex.: 8 GB cada), além do disco do sistema.
2. Instala o meu-cloud na VM e arranca o servidor como administrador.
3. Na app: Discos e redundância → escolhe os 3 discos → Paridade (ou Espelho) → Rever o plano →
   confirmar. Confirma que o conjunto aparece e que "Usar para o meu-cloud" muda o armazenamento.
4. Desliga um disco virtual: a **Saúde dos discos** deve mostrar o conjunto `DEGRADED` e os
   ficheiros continuam lá.

## Limitações

- Ainda não se aumenta um conjunto pela app (juntar mais discos).
- No macOS, a troca pela app é só para discos avariados ou em falta (um disco ainda bom
  troca-se à mão: `diskutil appleRAID add member`, esperar a reconstrução, depois `remove`).
- AppleRAID não tem paridade; Storage Spaces faz espelho de 2 cópias.
- A identificação dos discos no macOS não tem número de série (usa o identificador, o modelo e o
  tamanho).
