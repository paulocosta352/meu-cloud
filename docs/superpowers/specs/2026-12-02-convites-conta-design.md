# Convites, registo e "A minha conta" — desenho

Data: 2026-12-02 · Ramo: `feat/account-invites` (a partir de `feat/dark-mode`)

## Porquê
A app não deixa criar contas nem gerir a própria conta: o servidor já tem `/auth/register`,
`/auth/change-password`, `/auth/change-email`, `/auth/delete-account` e `/invites`, mas só a CLI
(`npm run cli -- create-admin`) cria contas. Sem isto o produto não é "configurado todo pela app".

## Objetivos
1. **Convites** (Mais → Conta, só admin): listar (ativo/usado/expirado, validade), criar
   (validade 1–30 dias, defeito 7; papel utilizador/admin), revogar ativos (ação a vermelho).
   O código aparece **uma única vez** ao criar (o servidor guarda só o hash): mostrar com
   Copiar e Partilhar e aviso de que não volta a aparecer.
2. **Criar conta**: link "Tenho um convite" no login → código, utilizador, email (obrigatório
   no servidor), password + confirmação; no fim fica com sessão iniciada.
3. **A minha conta** (Mais → Conta): mudar password, mudar email (ambos pedem a password
   atual), apagar a conta (vermelho + confirmação).

## Não-objetivos
- Links de convite / deep links (decisão do Paulo: código para copiar/partilhar).
- Alterações ao backend.

## Abordagens
- **Escolhida:** só ecrãs Flutter sobre a API existente.
- Link de convite: rejeitado pelo Paulo (mais cómodo, mas exige deep links em Android/iOS/web).
- Mudar o backend: desnecessário, já cobre tudo.

## Regras do projeto a seguir
PT/EN nos ARB; ActionLock nos botões; DraftGuard nos formulários; friendlyError nos erros;
destructiveButtonStyle nas ações perigosas; atualizar guia-utilizador, README, test-plan e
ENTREVISTA. Testes automáticos ficam para o fim (backlog).

## Ao critério de quem implementa
Disposição exata dos ecrãs, nomes de ficheiros dentro de `features/auth` e `features/invites`.
