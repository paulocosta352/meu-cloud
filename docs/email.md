# Envio de emails

O servidor envia emails para a **recuperação de password**: um código de 6 dígitos, válido
15 minutos e de uso único.

Sem configuração (`SMTP_HOST` vazio), os emails não são enviados: o conteúdo aparece nos
logs do servidor. Isto é útil em desenvolvimento, mas não serve em produção.

## Língua dos emails

Cada email vai na língua da app de quem o recebe: o código de recuperação na língua de quem o
pede, e os alertas da saúde dos discos na língua com que cada admin entrou pela última vez
(guardada na conta ao fazer login). Os textos estão nos ficheiros de frases do servidor
(`email.reset.*`, `health.email.*`).

## Configurar com Gmail

### 1. Usar uma conta só para o servidor (recomendado)

Cria uma conta Gmail nova, só para o servidor (ex.: `meucloud.avisos@gmail.com`).

**Porquê:** a password de aplicação fica guardada no servidor. Se o servidor for
comprometido, quem a tiver acede à caixa de correio dessa conta. Com uma conta dedicada,
o teu email pessoal nunca fica em risco.

### 2. Ativar a verificação em 2 passos

As passwords de aplicação só existem com a verificação em 2 passos ativa:
<https://myaccount.google.com/signinoptions/two-step-verification>

### 3. Criar uma password de aplicação

<https://myaccount.google.com/apppasswords>

Dá-lhe um nome (ex.: "Meu Cloud") e copia os **16 caracteres** que aparecem (sem espaços).
Só são mostrados uma vez.

### 4. Pôr no `.env` do backend

```env
SMTP_HOST=smtp.gmail.com
SMTP_PORT=465
SMTP_SECURE=true
SMTP_USER=meucloud.avisos@gmail.com
SMTP_PASS=os16caracteres
MAIL_FROM=Meu Cloud <meucloud.avisos@gmail.com>
```

O `.env` nunca vai para o git. Reinicia o servidor depois de o alterar.

### 5. Testar

```bash
npm run cli -- test-email o-teu-email@exemplo.com
```

## Outros fornecedores

Qualquer serviço SMTP funciona (Outlook, Brevo, Mailgun, o do teu domínio...): muda
`SMTP_HOST`, `SMTP_PORT` e `SMTP_SECURE` conforme a documentação do fornecedor.
Porta 465 → `SMTP_SECURE=true`; porta 587 → `SMTP_SECURE=false` (usa STARTTLS).

## Se a password de aplicação for exposta

Apaga-a em <https://myaccount.google.com/apppasswords>, cria uma nova e atualiza o `.env`.
