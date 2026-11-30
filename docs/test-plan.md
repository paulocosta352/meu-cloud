# Plano de testes manuais

O que falta experimentar à mão antes de dar o meu-cloud como pronto, **onde** se faz cada teste
e **o que deve acontecer**. Marca `[x]` quando passar; quando falhar, anota o que aconteceu
(print + passos) e abre uma correção.

Os testes automáticos (Vitest e flutter_test) estão noutra lista: os que ficaram para o fim do
projeto são escritos e corridos de uma vez nessa altura.

> **Já automático:** cada instalador (Windows, Linux x64/arm64, macOS Apple Silicon/Intel) é
> instalado, arrancado, atualizado e desinstalado no GitHub Actions a cada versão. À mão fica o
> que uma máquina de CI não mostra: janelas, reinício do computador, outra máquina na rede.

## 0. A tua lista de tarefas (por ordem)

O que só tu podes fazer: correr coisas no GitHub, preparar máquinas, criar contas e decidir
compras. Cada linha aponta para a secção com os passos.

**Já**
- [x] GitHub → Actions → **Release → Run workflow** (2026-11-30): instaladores e testes verdes em
      Windows x64, Linux x64, Linux arm64 e macOS Intel (o .pkg passou; só o upload falhou por timeout do GitHub)
- [ ] macOS Apple Silicon: "Re-run failed jobs" (o GitHub não arranjou máquina — falta de capacidade)
- [ ] VM Ubuntu: ligar a rede em **"Placa em ponte"** (VirtualBox → Definições → Rede)
- [ ] VM Ubuntu: `sudo apt install zfsutils-linux smartmontools targetcli-fb`
- [ ] VM Ubuntu: juntar **3 discos virtuais de 8 GB** (VM desligada → Definições →
      Armazenamento → SATA) e fazer a secção 2 (conjunto, desligar um disco, **Trocar**)
- [ ] VM Ubuntu como servidor + o teu PC: secção 3 (disco de jogos)
- [ ] Tirar um **snapshot** da VM antes de cada teste que apaga discos

**Esta semana**
- [ ] Criar uma **VM Windows 11** (ISO da Microsoft, sem chave) e fazer a parte Windows da
      secção 1 (o `.exe`)
- [ ] Tailscale: login.tailscale.com → DNS → ativar **MagicDNS** e **HTTPS Certificates**;
      depois na app ligar a Tailscale (secção 5)
- [ ] Criar conta grátis na **Backblaze B2** (10 GB) e testar o backup para a nuvem (secção 4)
- [ ] Testar o backup para **SFTP** usando a VM Ubuntu (`sudo apt install openssh-server`)
- [ ] Cofre: criar um cofre novo, **guardar a chave de recuperação**, fechar e recuperar com
      ela (secção 4b)
- [ ] Pesquisa e emails em inglês (secção 5b)

**Quando houver tempo**
- [ ] S8: backup de fotos, "Enviar pasta", links, cofre (secção 6)
- [ ] Comprar um **domínio** (~10 €/ano), registo A para o IP de casa, reencaminhar as portas
      **80 e 443** no router e testar o HTTPS público (secção 5)
- [ ] Configurar o **SMTP** (docs/email.md) para os alertas e a recuperação de password chegarem
      por email

**Decisões de dinheiro (antes de vender)**
- [ ] Conta **Apple Developer** (99 $/ano): assinar o `.pkg` do macOS e publicar a app iOS
- [ ] Certificado de assinatura do **Windows** (tira o aviso do SmartScreen)
- [ ] Um Mac com macOS 13.5+ (ou confiar nos testes automáticos do GitHub para o `.pkg`)

## Onde se testa

| Sítio | O que é | Para quê |
| --- | --- | --- |
| **VM Ubuntu** | VirtualBox no PC, Ubuntu 26.04, 4 GB, rede "Placa em ponte" | instalador Linux, discos (ZFS), disco de jogos, saúde dos discos |
| **VM Windows** | VirtualBox no PC, Windows 11 (sem ativar) | instalador `.exe`, serviço do Windows, Storage Spaces |
| **PC Windows** | o teu PC de sempre (servidor atual) | app web, Tailscale, iniciador iSCSI (cliente do disco de jogos) |
| **Mac com macOS 13.5+** | (não temos: o MacBook Air 2015 fica no 12) | instalador `.pkg`, AppleRAID |
| **Telemóvel (S8)** | app Android | backup de fotos, "Enviar pasta", links e pedidos |
| **Router + domínio** | o router de casa e um domínio comprado | acesso de fora com HTTPS (Let's Encrypt) |

Antes de cada teste destrutivo na VM: **Máquina → Tirar snapshot**, para poder voltar atrás.

## 1. Instaladores

### Linux (VM Ubuntu)
- [x] `.deb` instala pelo Centro de Aplicações e o serviço arranca sozinho
- [x] O assistente abre em `http://localhost:3000`; o código está em `/etc/meu-cloud/setup-code.txt`
- [x] Assistente completo (pasta, administrador) e entrar na app
- [x] Atualizar instalando o `.deb` novo por cima: mesma conta, ficheiros mantêm-se
- [ ] Reiniciar a VM: `systemctl status meu-cloud` → `active (running)` e a app abre
- [ ] `sudo apt install ./meu-cloud_*.deb` pelo terminal mostra o código no fim
- [ ] Desinstalar (`sudo apt remove meu-cloud`): a app deixa de abrir; `/etc/meu-cloud` e os ficheiros continuam lá
- [ ] `.tar.gz` noutra distribuição (ex.: Fedora): `sudo ./install.sh` instala e mostra o código

### Windows (VM Windows)
- [ ] O `.exe` instala (SmartScreen: "Mais informações → Executar mesmo assim")
- [ ] No fim aparece o código e abre o browser
- [ ] Serviço "meu-cloud" em `services.msc`, a arrancar com o Windows
- [ ] `C:\ProgramData\MeuCloud` só acessível a administradores (um utilizador normal não abre)
- [ ] De outro PC na rede abre `http://<ip-da-vm>:3000` (regra da firewall)
- [ ] Reiniciar: o serviço volta sozinho
- [ ] Instalar a versão nova por cima: dados mantêm-se
- [ ] Desinstalar: o serviço e a regra da firewall desaparecem; `C:\ProgramData\MeuCloud` fica

### macOS (Mac com 13.5+ — quando houver)
- [ ] O `.pkg` instala (botão direito → Abrir), mostra o código e abre o browser
- [ ] Reiniciar: o serviço volta (`sudo launchctl print system/pt.meucloud.server`)
- [ ] `sudo /usr/local/meu-cloud/uninstall.sh` remove o programa e mantém os dados

## 2. Discos e redundância (VM Ubuntu com 3 discos virtuais de 8 GB)

Preparar: VM desligada → Definições → Armazenamento → SATA → 3 discos novos;
`sudo apt install zfsutils-linux smartmontools targetcli-fb`.

- [ ] Definições do servidor → Discos e redundância: aparecem os 3 discos; o do sistema está bloqueado
- [ ] Escolher os 3 → Paridade → o espaço útil (~16 GB) e "aguenta 1 avaria" fazem sentido
- [ ] Rever o plano mostra os comandos (`zpool create … raidz1 …`) e os discos a apagar
- [ ] Nome errado ou password errada são recusados
- [ ] Criar: o registo mostra cada comando com ✓; `zpool status` mostra o conjunto ONLINE
- [ ] "Usar para o meu-cloud": a mudança de disco copia tudo e a app continua a funcionar
- [ ] Desligar 1 disco virtual (VM desligada → remover o disco) → Saúde dos discos mostra o conjunto DEGRADED e alerta; os ficheiros continuam lá
- [ ] Trocar o disco desligado: ligar um 4.º disco virtual → tocar no conjunto → "Trocar" no disco em falta → o novo → confirmar → a reconstrução aparece com percentagem e o conjunto volta a ONLINE
- [ ] macOS (sem Mac compatível: quando houver): espelho AppleRAID com 2 discos USB, desligar um, "Trocar" → `repairMirror` + `remove`, reconstrução com percentagem
- [ ] Um disco com dados (partição criada antes) só se escolhe depois de marcar "sei que tem dados"
- [ ] Windows (VM Windows com 2 discos extra): espelho com Storage Spaces e nova letra de disco

## 3. Disco de jogos (VM Ubuntu como servidor + PC Windows como cliente)

Preparar: rede da VM em **"Placa em ponte"**; `sudo apt install targetcli-fb`.

- [ ] Definições do servidor → Disco de jogos: sem avisos (Linux, targetcli, administrador)
- [ ] Criar "jogos", 20 GB, numa pasta (`/srv/jogos`) com o nome iSCSI do PC
- [ ] Aparecem o endereço, o destino e o segredo CHAP (só uma vez)
- [ ] No PC: Iniciador iSCSI → liga com CHAP → aparece um disco novo → formatar NTFS → letra
- [ ] A app mostra "PC ligado agora"; apagar é recusado enquanto está ligado
- [ ] Copiar um ficheiro grande para o disco: velocidade razoável no cabo
- [ ] Desligar no PC → apagar na app (nome + password) → o disco desaparece

## 4. Proteção dos ficheiros

### Saúde dos discos (VM Ubuntu e PC Windows)
- [ ] Linux com smartmontools: aparecem os discos (em VM o SMART pode vir vazio — é normal)
- [ ] Windows: aparecem os discos sem instalar nada
- [ ] Encher um disco até < 10 % livre → alerta e email ao admin (com SMTP configurado)

### Backup para fora
- [x] Pasta/disco (testado no desenvolvimento): backup, incremental, restaurar, verificar
- [ ] Nuvem S3 (Backblaze B2 com 10 GB grátis): juntar o destino, backup, Verificar
- [ ] SFTP (ex.: a VM Ubuntu com `openssh-server`): juntar, backup, a chave fica fixada
- [ ] Restaurar um ficheiro apagado pela app; um ficheiro diferente fica ao lado "(restaurado …)"
- [ ] Kit de recuperação (menu do destino): pede a password da conta (errada = recusa), grava o `.json` com as instruções e sem a password do backup
- [ ] Servidor perdido: `node src/cli/cli.ts backup-restore <kit>.json /srv/restauro` numa máquina nova e arrancar com esse armazenamento

## 4b. Cofre (chave de recuperação)
- [ ] Criar um cofre: aparece a chave de recuperação e a janela só fecha depois de marcar "Guardei"
- [ ] Fechar o cofre → "Esqueci-me da password: usar a chave de recuperação" → chave + password nova → abre com os ficheiros
- [ ] Menu ⋮ → "Mudar a password": a antiga deixa de servir, a nova serve
- [ ] Menu ⋮ → "Nova chave de recuperação": a anterior deixa de servir
- [ ] Um cofre criado antes desta versão: menu ⋮ → "Criar chave de recuperação"
- [ ] Pôr no cofre um ficheiro de mais de 100 MB (ex.: um vídeo de 1 GB): entra sem a app ficar lenta nem sem memória
- [ ] Botão 👁 numa foto e num `.txt` do cofre: abre dentro da app

## 5. Rede e acesso

### Tailscale (PC Windows)
- [ ] login.tailscale.com → DNS → ativar MagicDNS e HTTPS Certificates
- [ ] Acesso de fora → ligar Tailscale → certificado obtido; `https://<máquina>.<tailnet>.ts.net` abre com cadeado
- [ ] Os links copiados na app usam o endereço `https://…ts.net`

### Domínio público (router + domínio)
- [ ] Registo A do domínio → IP de casa; o ecrã mostra "Aponta para …" certo
- [ ] Portas 80 e 443 reencaminhadas no router para o servidor
- [ ] Obter certificado → válido; `https://cloud.<domínio>` abre de fora (dados móveis)
- [ ] "Só links públicos": pelo domínio o login não existe (404), um link `/s/…` abre

### Rede do servidor (PC Windows)
- [ ] Tráfego em tempo real mexe ao enviar um ficheiro grande
- [ ] Teste app ↔ servidor e teste de internet dão valores plausíveis

## 5b. Pesquisa e emails
- [ ] Enviar um `.xlsx`, um `.pptx` e um `.odt` com uma palavra rara → a pesquisa encontra-os em "Dentro dos ficheiros"
- [ ] OCR (na VM Ubuntu: `sudo apt install tesseract-ocr tesseract-ocr-por`): enviar a foto de uma fatura → abrir a pesquisa → procurar uma palavra da fatura → aparece em "Dentro dos ficheiros"
- [ ] App em inglês → "Esqueci-me da password" → o email chega em inglês
- [ ] Admin com a app em inglês → um alerta da saúde dos discos chega em inglês

## 6. Telemóvel (S8, app Android)
- [ ] Backup de fotos automático (só Wi-Fi) e em segundo plano
- [ ] "Enviar pasta" com muitos ficheiros
- [ ] Abrir um link público e enviar para um pedido de ficheiros sem conta
- [ ] Cofre: criar, enviar, abrir, fechar

## 7. Antes de vender

- [ ] Assinar o instalador do Windows (certificado de assinatura de código)
- [ ] Assinar e notarizar o `.pkg` (conta Apple Developer)
- [ ] iOS: compilar no Codemagic, TestFlight, App Store
- [ ] Escrever e correr os testes automáticos que ficaram para o fim
