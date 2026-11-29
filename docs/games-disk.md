# Disco de jogos no servidor (iSCSI)

Usar o servidor (mesmo um PC velho e fraco) como **disco externo pela rede** para instalar
jogos. O jogo **corre no teu PC**, com o processador e a placa gráfica dele; o servidor só
guarda os ficheiros. É como ter um disco externo grande ligado por cabo de rede.

## Pela app (recomendado)

Em **Armazenamento → Disco de jogos** (só o admin, **servidor Linux**):

1. Instala o servidor iSCSI uma vez: `sudo apt install targetcli-fb`.
2. **Novo disco de jogos**: nome, tamanho, onde fica (um **conjunto ZFS** — cria um volume ZFS
   — ou um ficheiro numa pasta) e o **nome iSCSI do teu PC** (Windows: "Iniciador iSCSI" →
   separador "Configuração").
3. A app mostra o que escrever no PC: o endereço do servidor, o destino, e o **nome e segredo
   CHAP** (password gerada pelo servidor; aparece só uma vez). Só esse PC, com esse segredo, se
   liga.
4. A lista mostra se o PC está **ligado agora**. Apagar pede o nome escrito e a tua password, e
   recusa enquanto o PC estiver ligado.

O Windows 10/11 e o macOS **não têm servidor iSCSI**, por isso o disco de jogos só existe com o
servidor em Linux. O PC dos jogos pode ser um Windows normal (é o cliente).

Por dentro, a app usa o `targetcli` (LIO, o servidor iSCSI do próprio Linux): cria o volume
(`zfs create -V … -o volblocksize=64K`) ou um ficheiro esparso, o destino
`iqn.2026-11.pt.meucloud:<nome>`, uma ACL só para o teu PC com CHAP e `saveconfig`. Os discos
criados à mão (com outros nomes) não aparecem nem são mexidos.

## À mão (o que a app faz por ti)

## Porquê iSCSI e não uma pasta de rede

| | Pasta de rede (Samba/SMB) | **iSCSI** |
| --- | --- | --- |
| Como aparece no Windows | `\\servidor\jogos` | um disco normal (ex.: `G:`) |
| Steam / Epic / outros | o Steam **não aceita** bibliotecas em pastas de rede | funciona como um disco local |
| Jogos com anti-batota | alguns recusam correr | funcionam |
| Usar em vários PCs ao mesmo tempo | sim | **não** (um PC de cada vez) |

## O que é preciso para valer a pena

- **Cabo de rede de 1 Gbps (ou mais)**, nos dois PCs. Dá ~110 MB/s, mais ou menos a
  velocidade de um disco rígido: os jogos carregam como se estivessem num HDD. Por Wi-Fi fica
  lento e instável; pela Tailscale (fora de casa) não serve.
- **Um disco rápido no servidor**, de preferência um **SSD só para jogos**. Separado dos
  ficheiros da cloud (um disco à parte, ou um volume próprio no ZFS).
- **Um PC de cada vez.** Um disco iSCSI ligado a dois PCs ao mesmo tempo estraga os dados (é
  como ligar o mesmo disco externo a dois computadores).

## 1. No servidor (Ubuntu)

Com ZFS, cria um volume (zvol) só para os jogos (ex.: 500 GB no pool `tank`):

```bash
sudo zfs create -V 500G -o volblocksize=64K tank/jogos
```

Sem ZFS, serve também um ficheiro grande ou uma partição inteira de um disco à parte.

Instala o servidor iSCSI e partilha o volume:

```bash
sudo apt install targetcli-fb
sudo targetcli
```

Dentro do `targetcli` (troca o nome do PC do Windows em `initiator`):

```
/backstores/block create jogos /dev/zvol/tank/jogos
/iscsi create iqn.2026-01.pt.meucloud:jogos
/iscsi/iqn.2026-01.pt.meucloud:jogos/tpg1/luns create /backstores/block/jogos
/iscsi/iqn.2026-01.pt.meucloud:jogos/tpg1/acls create iqn.1991-05.com.microsoft:o-meu-pc
saveconfig
exit
```

A linha `acls` deixa ligar **só o teu PC** (o nome `iqn.1991-05.com.microsoft:...` aparece no
Windows, no passo seguinte, no separador "Configuração" do Iniciador iSCSI).

Abre a porta 3260 só para a rede de casa (ex.: `sudo ufw allow from 192.168.1.0/24 to any port 3260`).

## 2. No PC (Windows)

1. Procura **"Iniciador iSCSI"** no menu Iniciar (já vem com o Windows).
2. Em **Destino**, escreve o IP do servidor na rede de casa e carrega em **Ligação rápida**.
3. Abre **Gestão de Discos**: aparece um disco novo. Inicializa-o (GPT), cria uma partição
   **NTFS** e dá-lhe uma letra (ex.: `G:`).
4. No Steam: **Definições → Armazenamento → Adicionar disco** e escolhe `G:`. A partir daqui
   instalas os jogos lá.

O Windows volta a ligar o disco sozinho ao arrancar (fica nos "Destinos favoritos").

## Cuidados

- **Não ligues o mesmo disco iSCSI a dois PCs.** Se quiseres jogos em dois PCs, cria um volume
  para cada um.
- Se o servidor ou a rede caírem a meio de um jogo, o jogo bloqueia (como tirar um disco
  externo). Os dados normalmente aguentam-se, mas não é para trabalho importante.
- Faz parte da cópia de segurança? Normalmente não vale a pena: os jogos voltam a descarregar-se.
  Os **jogos guardados** costumam estar na pasta do utilizador do Windows ou na cloud do Steam.
