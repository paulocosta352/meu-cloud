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
- [x] macOS Apple Silicon: passou na nova execução do Release (2026-11-30, 23:00)
- [ ] VM Ubuntu: ligar a rede em **"Placa em ponte"** (VirtualBox → Definições → Rede)
- [ ] VM Ubuntu: `sudo apt install zfsutils-linux smartmontools targetcli-fb`
- [ ] VM Ubuntu: juntar **3 discos virtuais de 8 GB** (VM desligada → Definições →
      Armazenamento → SATA) e fazer a secção 2 (conjunto, desligar um disco, **Trocar**)
- [ ] VM Ubuntu como servidor + o teu PC: secção 3 (disco de jogos)
- [ ] Tirar um **snapshot** da VM antes de cada teste que apaga discos

**Atualizações (2026-12-03)** → secção 1b
- [x] Repositório público `meu-cloud-releases`, segredos `RELEASES_TOKEN` e `UPDATE_SIGNING_KEY`
- [ ] Lembrete: renovar o `RELEASES_TOKEN` antes de **2027-12-03**
- [ ] Criar a próxima tag `v*` e confirmar que a versão aparece no `meu-cloud-releases` com o
      `latest.json` e o `latest.json.sig`

**Feito em 2026-12-02**
- [x] Road test da app do PR #1 e #2 (navegação, modo escuro, tutorial, convites...) → secções 6b e 6c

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
- [x] Um Mac com macOS 13.5+ — MacBook Air 2015 (Intel, 4 GB) com Sequoia 15.8.3 via OpenCore

## Onde se testa

| Sítio | O que é | Para quê |
| --- | --- | --- |
| **VM Ubuntu** | VirtualBox no PC, Ubuntu 26.04, 4 GB, rede "Placa em ponte" | instalador Linux, discos (ZFS), disco de jogos, saúde dos discos |
| **VM Windows** | VirtualBox no PC, Windows 11 (sem ativar) | instalador `.exe`, serviço do Windows, Storage Spaces |
| **PC Windows** | o teu PC de sempre (servidor atual) | app web, Tailscale, iniciador iSCSI (cliente do disco de jogos) |
| **Mac com macOS 13.5+** | MacBook Air 2015 (Intel, 4 GB), Sequoia 15.8.3 com OpenCore Legacy Patcher | instalador `.pkg`, AppleRAID |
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

### macOS (MacBook Air 2015, Sequoia 15.8.3 com OpenCore)
- [x] O `.pkg` instala ("Abrir mesmo assim" em Privacidade e segurança), mostra o código e abre o browser (2026-12-09, v0.2.0 x86_64)
- [x] Acesso de outro PC na rede (`http://<ip-do-mac>:3000`)
- [x] Reiniciar: o serviço volta e a conta e os ficheiros mantêm-se
- [x] Bug encontrado e corrigido: o assistente propunha `/MeuCloud` (a raiz do macOS é só de
      leitura); agora propõe `/Users/Shared/MeuCloud` no disco do sistema
- [ ] Safari neste Mac (OpenCore) mostra a página branca (WebGL); o Chrome funciona — confirmar
      num Mac sem OpenCore e mostrar um aviso em vez de página branca
- [ ] `sudo /usr/local/meu-cloud/uninstall.sh` remove o programa e mantém os dados

## 1b. Atualizações pela app (VM Ubuntu com o `.deb`; depois VM Windows)
- [ ] Com a versão anterior instalada: Mais → Definições do servidor → Atualizações mostra
      "Há uma versão nova" e as Novidades
- [ ] **Atualizar agora**: o servidor para 1–2 min, volta sozinho e mostra a versão nova; conta e
      ficheiros mantêm-se (`journalctl -u meu-cloud-update` mostra o `dpkg`)
- [ ] Windows: o mesmo com o `.exe` (tarefa agendada `MeuCloudUpdate`)
- [ ] Ligar **Instalar sozinho de madrugada** e confirmar que fica ligado depois de reiniciar
- [ ] Servidor instalado pelo `.tar.gz` ou em desenvolvimento: só avisa, botão desligado
- [ ] Sem internet: aparece "A última tentativa falhou" e nada se instala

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

## 6b. Road test da app (ramo `feat/dark-mode`, PR #1)

Tudo o que mudou no PR #1, para testar de ponta a ponta antes do merge. Faz primeiro na **web** (PC)
e depois no **S8**. Cada linha diz o que fazer e, depois da seta, o que deve acontecer.

**Preparar**
- [ ] Parar o servidor e arrancá-lo de novo com o código do ramo:
      `cd backend && node --env-file=.env src/server.ts`
- [ ] Compilar a web: `cd frontend && flutter build web --release --no-web-resources-cdn`
- [ ] Instalar a app no S8: `flutter build apk --release` → copiar e instalar o APK
- [ ] Ter uma conta **admin** e uma conta **normal**, e algumas pastas com fotos, PDFs e uma
      pasta com muitos ficheiros (100+)

**Navegação (Ficheiros · Fotos · Recentes · Mais)**
- [ ] Web com a janela larga → barra **lateral** à esquerda com os 4 separadores
- [ ] Estreitar a janela para menos de 600 px → passa a barra **em baixo**
- [ ] S8 → barra em baixo; os 4 separadores cabem e lê-se o nome de cada um
- [ ] Abrir uma pasta → ir a Fotos → voltar a Ficheiros → **continua na mesma pasta**
- [ ] Fotos com o espaço **Partilhado** aberto → mostra as fotos do partilhado
- [ ] Fotos com **Comigo** aberto → mostra as fotos pessoais
- [ ] Recentes → tocar num ficheiro → volta a Ficheiros, **na pasta do ficheiro**
- [ ] Recentes → separador Favoritos → tocar numa pasta favorita → abre-a
- [ ] S8: em Fotos, Recentes ou Mais, botão **"Voltar"** → regressa a Ficheiros (não fecha a app)
- [ ] S8: em Ficheiros, dentro de uma pasta, "Voltar" → sobe uma pasta; na raiz → fecha a app

**Separador Mais**
- [ ] Conta normal → grupos Partilha, Ferramentas e Conta, cada opção com ícone;
      **não aparece** "Definições do servidor"
- [ ] Conta admin → aparece "Definições do servidor" e abre o ecrã
- [ ] Abrir cada opção (Os meus links, Pedidos, Backup de fotos (S8), Cofre, Lixo, Análise,
      Armazenamento, A minha conta) → abre o ecrã certo; "voltar" regressa ao Mais
- [ ] "Terminar sessão" está no fim, **a vermelho**, e termina a sessão
- [ ] Barra de cima de Ficheiros no S8: só backup (quando há), Pesquisar, Ordenar, Vista e
      "Mais opções" (Nova pasta, Enviar pasta, Selecionar)

**Modo escuro**
- [ ] Mais → A minha conta → **Escuro** → a app muda logo, sem reiniciar
- [ ] Percorrer em escuro: Ficheiros, Fotos, Recentes, Mais, Lixo, Cofre, Armazenamento,
      Saúde dos discos, Backup para fora, Discos → **todo o texto se lê**, sem fundos brancos
- [ ] Ícones de pasta (amarelos), estados verde/laranja e botões vermelhos legíveis em escuro
- [ ] "Do dispositivo" → segue o tema do sistema (mudar o tema do Windows/Android e ver)
- [ ] Fechar e abrir a app → **o tema escolhido mantém-se**

**Animações**
- [ ] Abrir um ecrã (ex.: Lixo) → entra com transição suave (no S8, a do Android)
- [ ] S8: gesto "voltar" a meio → vê-se o ecrã anterior por trás (pré-visualização)
- [ ] Entrar numa pasta → o conteúdo **aparece suavemente** depois do carregamento, sem saltos
- [ ] Voltar a uma pasta já vista → a lista aparece **logo**, sem círculo a rodar
- [ ] Apagar um ficheiro → **não** volta a aparecer por instantes depois de apagado

**Ações perigosas e erros**
- [ ] Menu de um ficheiro → "Apagar" está **no fim, separado e a vermelho**
- [ ] Confirmar apagar → o botão de confirmar é **vermelho** (também: esvaziar/apagar de vez no
      Lixo, revogar link, revogar pedido, remover destino de backup, sair de uma partilha)
- [ ] Restaurar uma versão → o botão **não** é vermelho (não apaga nada)
- [ ] Desligar o servidor → tentar abrir uma pasta → mensagem clara ("Não foi possível contactar
      o servidor…"), **nunca** texto técnico (Exception, stack, SQL)
- [ ] Com o servidor desligado, tocar na **estrela** → muda logo e **volta atrás** com uma mensagem

**Toque duplo e formulários**
- [ ] Tocar 2-3 vezes muito depressa em "Nova pasta" → criar → só aparece **uma** pasta
- [ ] Selecionar ficheiros → tocar duas vezes em apagar → só **um** pedido de confirmação
- [ ] Criar link público e tocar duas vezes em "Criar" → só **um** link em "Os meus links"
- [ ] S8: diálogo "Nova pasta" com o teclado aberto → o campo e o botão **ficam visíveis**
- [ ] S8: diálogo "Partilhar com pessoas" com o teclado aberto → dá para fazer scroll
- [ ] Recuperar password (login) → escrever o código → "Voltar" → pergunta **"Descartar o que
      escreveste?"**; "Continuar a editar" mantém o texto
- [ ] Admin → Backup para fora → Adicionar → preencher um campo → "Voltar" → pergunta o mesmo;
      sem nada preenchido sai logo
- [ ] Guardar um destino de backup com sucesso → o ecrã fecha **sem** perguntar

**Tutorial de boas-vindas e guia**
- [ ] Navegador em janela privada (ou limpar os dados do site) → entrar → aparece o **tutorial**
      antes da lista de ficheiros
- [ ] Deslizar e "Seguinte" → 4 ecrãs (conta normal) ou **5** (admin); os pontos acompanham
- [ ] S8 → o ecrã das fotos fala do **backup automático**; na web **não**
- [ ] "Saltar" ou "Começar" → vai para a lista; fechar e voltar a entrar → **não aparece outra vez**
- [ ] Mais → **Como usar a Meu Cloud** → abre o tutorial; "Começar" fecha e volta ao Mais
- [ ] App em inglês → o tutorial está em inglês
- [ ] Modo escuro → o tutorial lê-se bem
- [ ] Ler o [guia de utilização](guia-utilizador.md) do início ao fim com a app aberta → cada passo
      bate certo com o que se vê (nomes dos botões, sítios)

**Backup de fotos (S8)**
- [ ] Com fotos por enviar → aparece o **indicador** na barra de Ficheiros com o número das que faltam
- [ ] Tocar no indicador → abre "Backup de fotos"
- [ ] Desligar o Wi-Fi a meio (backup só com Wi-Fi) → o indicador passa a **nuvem riscada**
- [ ] Backup terminado → o indicador **desaparece**

**Performance**
- [ ] Web, F12 → Rede → abrir uma pasta → a resposta de `/files` tem `content-encoding: br` (ou gzip)
- [ ] Rede → descarregar um ficheiro → **sem** `content-encoding` e com a barra de progresso normal
- [ ] Vídeo grande → avançar para o meio → começa logo (pedidos com `Range` continuam a funcionar)
- [ ] Recentes com muitos ficheiros → abre em menos de 1 s
- [ ] Abrir a app (S8, com sessão) → a lista aparece mais depressa do que antes (impressão geral)
- [ ] `cd backend && npm run bench` → os tempos batem com os do PR (Recentes ~85 ms, índices ~1,6 s)

**Fim**
- [ ] Tudo passou → merge do PR #1 no GitHub
- [ ] O que falhou: anotar aqui (passos + print) e pedir a correção

## 6c. Convites e "A minha conta" (ramo `feat/account-invites`)

Depois do merge do PR #1. Usar a conta **admin** e um browser/aparelho sem sessão para a conta nova.

- [ ] Conta normal → Mais **não** mostra "Convites"
- [ ] Admin → Mais → **Convites** → lista vazia com a explicação
- [ ] **Novo convite** → 7 dias, Utilizador → aparece o código com o aviso "não volta a aparecer"
- [ ] Tocar fora do diálogo → **não fecha**; **Copiar** → "Código copiado" e colar noutro sítio bate certo
- [ ] S8: **Partilhar** → abre a folha de partilha com a mensagem e o código
- [ ] Fechar → a lista mostra "Por usar · válido até …"
- [ ] Escolher **Administrador** no novo convite → aparece o aviso a vermelho
- [ ] Ecrã de entrada → **Tenho um convite** → código em minúsculas e com espaços → conta criada e entra
- [ ] Usar o mesmo código outra vez → erro claro, os campos mantêm-se
- [ ] Na lista do admin, o convite passa a **Usado**
- [ ] Revogar um convite por usar → pede confirmação (botão vermelho) → desaparece dos ativos; usar
      esse código → erro
- [ ] Conta nova → Mais → A minha conta → **Mudar password** com a atual errada → erro no diálogo
- [ ] Mudar password a sério → "Password mudada"; continua com sessão aqui; noutro aparelho a sessão
      termina; entrar com a nova funciona
- [ ] **Mudar email** → "Email mudado."; "Esqueci-me da password" envia o código para o email novo
- [ ] App em inglês → todos estes ecrãs em inglês

## 7. Antes de vender

- [ ] Assinar o instalador do Windows (certificado de assinatura de código)
- [ ] Assinar e notarizar o `.pkg` (conta Apple Developer)
- [ ] iOS: compilar no Codemagic, TestFlight, App Store
- [ ] Escrever e correr os testes automáticos que ficaram para o fim
