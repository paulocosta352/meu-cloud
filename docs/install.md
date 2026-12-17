# Instalar o meu-cloud

Há um instalador para cada sistema, na página **Releases** do repositório. Cada um leva o
**próprio Node** e a **app web**, por isso não é preciso instalar mais nada. O meu-cloud fica a
correr como **serviço**: arranca sozinho com o computador, mesmo sem ninguém ter sessão aberta.

| Sistema | Ficheiro | Serviço |
| --- | --- | --- |
| Windows 10/11 (x64) | `MeuCloud-Setup-<versão>-x64.exe` | Serviço do Windows "meu-cloud" |
| Ubuntu / Debian / Raspberry Pi OS | `meu-cloud_<versão>_amd64.deb` ou `_arm64.deb` | systemd `meu-cloud.service` |
| Outros Linux com systemd | `meu-cloud-<versão>-linux-<arch>.tar.gz` | systemd `meu-cloud.service` |
| macOS (Apple Silicon / Intel) | `MeuCloud-<versão>-macos-<arm64/x86_64>.pkg` | LaunchDaemon `pt.meucloud.server` |

Computadores antigos servem (ex.: um portátil de 2013 com AMD E2-1800 e Ubuntu Server). Num
processador sem SSE4.2 as **miniaturas** ficam desligadas (a biblioteca de imagens não corre lá);
o resto funciona igual. Num PC lento o 1.º arranque pode demorar até 2 minutos.

Cada versão publica também a lista de componentes (`meu-cloud-<versão>-sbom.cdx.json`, formato
CycloneDX) e cada instalador leva `THIRD-PARTY-NOTICES.txt` com a licença de cada componente
(ver [conformidade legal](legal/compliance.md)).

O `SHA256SUMS.txt` da versão tem o SHA-256 de cada instalador, para confirmares que o ficheiro
descarregado é o certo.

## Depois de instalar

1. O instalador mostra o **código do assistente** e abre `http://localhost:3000`.
2. No assistente: escreves o código, escolhes onde ficam os ficheiros e crias o administrador.
3. Na app (Armazenamento):
   - **Discos e redundância**: juntar discos num espelho ou paridade ([disks.md](disks.md));
   - **Acesso de fora de casa**: Tailscale e/ou domínio com HTTPS ([access.md](access.md));
   - **Backup para fora** ([backup.md](backup.md)) e **Saúde dos discos**.

Para ver o código outra vez (até o assistente acabar):

| Sistema | Onde está |
| --- | --- |
| Windows | `C:\ProgramData\MeuCloud\config\setup-code.txt` (só administradores) |
| Linux | `sudo cat /etc/meu-cloud/setup-code.txt` |
| macOS | `sudo cat "/Library/Application Support/MeuCloud/setup-code.txt"` |

### Linux

```bash
sudo apt install ./meu-cloud_1.0.0_amd64.deb     # mostra o código no fim
# ou, noutras distribuições:
tar -xzf meu-cloud-1.0.0-linux-x64.tar.gz && cd meu-cloud && sudo ./install.sh
```

Recomendado: `sudo apt install zfsutils-linux smartmontools` (conjuntos de discos e saúde dos
discos).

## Onde fica cada coisa

| | Windows | Linux | macOS |
| --- | --- | --- | --- |
| Programa | `C:\Program Files\MeuCloud` | `/opt/meu-cloud` | `/usr/local/meu-cloud` |
| Definições (segredo, HTTPS, …) | `C:\ProgramData\MeuCloud\config` | `/etc/meu-cloud` | `/Library/Application Support/MeuCloud` |
| Registos | `C:\ProgramData\MeuCloud\logs` | `journalctl -u meu-cloud` | `/Library/Logs/MeuCloud` |
| Os teus ficheiros | onde escolheste no assistente | idem | idem |

As definições só são legíveis por administradores/root (têm o segredo dos tokens).

## Porque corre como administrador

Para criar conjuntos de discos (ZFS, Storage Spaces, AppleRAID), ler a saúde dos discos e usar as
portas 80 e 443 (HTTPS). O serviço é: LocalSystem no Windows, root no Linux e no macOS.

## Atualizar e desinstalar

- **Atualizar pela app** (admin): **Mais → Definições do servidor → Atualizações**. O servidor
  procura uma versão nova uma vez por dia e avisa; **Atualizar agora** instala-a (o servidor para
  1–2 minutos). Opção **Instalar sozinho de madrugada** (04:00–05:00). Só funciona em servidores
  instalados pelo `.exe`, `.deb` ou `.pkg`; com o `.tar.gz` ou em desenvolvimento só avisa.
- **Atualizar à mão:** instalar a versão nova por cima. O serviço para, os ficheiros do programa são
  trocados e o serviço volta a arrancar; definições e ficheiros ficam.
- **Desinstalar** nunca apaga os teus ficheiros, as definições nem o armazenamento:
  - Windows: Definições → Aplicações → meu-cloud → Desinstalar;
  - `.deb`: `sudo apt remove meu-cloud`; `.tar.gz`: `sudo /opt/meu-cloud/uninstall.sh`;
  - macOS: `sudo /usr/local/meu-cloud/uninstall.sh`.

## Como funcionam as atualizações

O código é privado, por isso os instaladores são publicados também num repositório **público só
de instaladores**: [meu-cloud-releases](https://github.com/paulocosta352/meu-cloud-releases).

1. Na tag `v*`, o workflow Release corre `packaging/release-manifest.mjs`: gera o `latest.json`
   (versão, notas e, por plataforma, ficheiro, tamanho e SHA-256) e assina-o com **Ed25519**
   (`latest.json.sig`). A chave privada só existe no segredo `UPDATE_SIGNING_KEY` do GitHub.
2. Publica os instaladores, o `latest.json` e a assinatura no repositório público (segredo
   `RELEASES_TOKEN`: token só com *Contents: write* nesse repositório, válido até 2027-12-03).
   Se o GitHub não conseguir fazer um dos instaladores (ex.: sem Mac ARM livre), publica-se
   na mesma o resto: essa plataforma só não vê a atualização até à versão seguinte.
3. O servidor lê `.../releases/latest/download/latest.json`, **confirma a assinatura** com a chave
   pública embutida (`backend/src/modules/updates/updates.service.ts`) e, ao atualizar, confirma o
   tamanho e o SHA-256 do instalador. Quem conseguisse escrever no repositório público não
   conseguia fazer instalar uma versão falsa.
4. O instalador corre **fora do serviço** (senão o serviço, ao reiniciar, matava-o a meio):
   `systemd-run … dpkg -i` (Linux), tarefa agendada como SYSTEM com `/VERYSILENT` (Windows),
   `launchctl submit … installer -pkg` (macOS).

Se o segredo `UPDATE_SIGNING_KEY` se perder, os servidores já instalados só se atualizam à mão
(uma chave nova precisa de uma versão com a nova chave pública).

## Avisos de "aplicação não verificada"

Os instaladores ainda **não estão assinados**:

- **Windows:** o SmartScreen pode avisar → "Mais informações" → "Executar mesmo assim". Para
  tirar o aviso é preciso um certificado de assinatura de código.
- **macOS:** o Gatekeeper bloqueia à primeira. No macOS 15 (Sequoia) ou mais recente: abrir o
  `.pkg`, carregar em OK, ir a Definições do Sistema → Privacidade e segurança → "Abrir mesmo
  assim" (nas versões antigas: botão direito no `.pkg` → Abrir). Para tirar o aviso é preciso uma conta Apple Developer (99 $/ano) para assinar e notarizar.

## Como os instaladores são feitos

1. `packaging/build-bundle.mjs` monta o pacote **no próprio sistema**: descarrega o Node 26
   oficial e **confirma o SHA-256** com o `SHASUMS256.txt` da nodejs.org, copia o backend e
   instala só as dependências de produção (as nativas, como o `sharp`, ficam desse sistema), e
   junta a app web.
2. Cada sistema embrulha o pacote: **Inno Setup** + **WinSW** (com SHA-256 fixado) no Windows,
   `dpkg-deb` no Linux, `pkgbuild` no macOS.
3. O GitHub Actions ([.github/workflows/release.yml](../.github/workflows/release.yml)) faz tudo
   isto em Windows, Linux x64/arm64 e macOS Apple Silicon/Intel quando se cria uma tag `v*`, e
   publica os instaladores e o `SHA256SUMS.txt` na versão.
4. **Cada instalador é testado na própria máquina do GitHub antes de ser publicado:** instala-o
   sem janelas, confirma que o serviço arranca, que o código do assistente fica no ficheiro e
   que a app web abre, instala outra vez por cima (atualização) e desinstala, confirmando que as
   definições ficam. No Linux testa também o `.tar.gz` com `install.sh`/`uninstall.sh`. Se
   algum passo falhar, a versão não é publicada.

Para criar uma versão:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Para experimentar sem publicar: Actions → Release → Run workflow (os instaladores ficam como
artefactos dessa execução).

Para montar o pacote à mão (no sistema de destino):

```bash
cd frontend && flutter build web --release --no-web-resources-cdn && cd ..
node packaging/build-bundle.mjs --web frontend/build/web --out dist/meu-cloud
dist/meu-cloud/bin/meu-cloud            # Linux/macOS (Windows: dist\meu-cloud\bin\meu-cloud.cmd)
```
