# Acesso de fora de casa (HTTPS)

Na app: **Armazenamento → Acesso de fora de casa** (só o admin). Não é preciso instalar
Caddy, nginx nem certbot: o próprio servidor pede, guarda e renova os certificados.

Há duas maneiras de chegar ao servidor, e podem estar as duas ligadas.

| | Tailscale | Domínio público |
| --- | --- | --- |
| Para quem | Tu e a família (com a app Tailscale) | Qualquer pessoa na internet |
| Endereço | `https://<máquina>.<tailnet>.ts.net` | `https://cloud.exemplo.pt` |
| Certificado | Da Tailscale | Let's Encrypt (grátis) |
| Aberto na internet | Nada | Portas 80 e 443 |
| Por defeito | Tudo | **Só links públicos e pedidos de ficheiros** |

## Tailscale

1. Instala a Tailscale no servidor e entra na tua conta.
2. Em [login.tailscale.com](https://login.tailscale.com) → **DNS**: ativa **MagicDNS** e
   **HTTPS Certificates** (uma vez por rede).
3. Na app, liga o interruptor **Tailscale**. O servidor corre `tailscale cert` e passa a
   responder em `https://<máquina>.<tailnet>.ts.net`.

O certificado da Tailscale dura 90 dias; o servidor renova-o quando faltam 14.

## Domínio público

1. Compra um domínio (ou usa um subdomínio de um que já tenhas).
2. No fornecedor do domínio, cria um **registo A** do domínio para o **IP público de casa**
   (o ecrã mostra para onde o domínio aponta, para confirmares). Se o IP de casa muda, usa
   um serviço de DNS dinâmico.
3. No **router**, reencaminha as portas **80** e **443** (TCP) para o IP do servidor na rede de
   casa.
4. Na app, escreve o domínio e um email e carrega em **Guardar e obter certificado**.

A Let's Encrypt confirma que o domínio é teu pedindo um ficheiro em
`http://<domínio>/.well-known/acme-challenge/…`: é para isso que serve a porta 80 (o resto que
chegue à porta 80 é mandado para HTTPS). O certificado dura 90 dias; o servidor renova-o
quando faltam 30.

### "Só links públicos e pedidos de ficheiros" (ligado por defeito)

Pelo domínio público só funciona:

- abrir um link partilhado (`/s/…`) e enviar ficheiros para um pedido (`/r/…`);
- `/api/v1/public/…` e `/api/v1/health`.

O resto da API (login, ficheiros, admin) **não existe** por esse nome (404). Assim, a internet
inteira não pode sequer tentar adivinhar passwords: para entrar na conta usa-se a Tailscale
(ou a rede de casa). Desliga-o só se precisares mesmo de entrar pela internet sem Tailscale.

## Links públicos com o endereço certo

Depois do login, a app pergunta ao servidor o endereço público e usa-o nos links que copias
(links partilhados e pedidos de ficheiros): primeiro o domínio público, senão o da Tailscale.
Assim, mesmo que estejas em casa (por `http://192.168.…`), o link que envias funciona fora.

## Portas e permissões

- HTTPS na porta 443 (muda-se no ecrã se estiver ocupada); a app continua também em HTTP na
  porta `PORT` (3000) para a rede de casa.
- **Linux:** portas abaixo de 1024 precisam de permissão. O instalador (fase 4, parte 3) dá-a ao
  serviço; à mão: `sudo setcap 'cap_net_bind_service=+ep' $(which node)`.
- **Windows/macOS:** a firewall pode perguntar se deixa o servidor receber ligações: aceita
  para as redes privadas (e públicas, se usares o domínio).
- Os certificados ficam em `<CONFIG_DIR>/certs` (fora do armazenamento), com a chave só legível
  pelo servidor.
