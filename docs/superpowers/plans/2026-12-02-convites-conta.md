# Convites, registo e "A minha conta" — Plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ecrãs Flutter para gerir convites (admin), criar conta com convite e mudar password/email da conta, sobre a API que já existe.

**Architecture:** Só frontend (`frontend/lib`). Um `InvitesRepository` novo sobre o `ApiClient`; `AuthRepository` ganha `changePassword`/`changeEmail`; `AccountScreen` (já existe, só tem "apagar conta") ganha as duas ações; `RegisterScreen` novo aberto do login, no mesmo padrão do `ForgotPasswordScreen` (devolve `User` via `Navigator.pop`).

**Tech Stack:** Flutter, `material_ui`, ARB (pt/en) + `flutter gen-l10n`, nova dependência `share_plus`.

**Spec:** `docs/superpowers/specs/2026-12-02-convites-conta-design.md`

## Global Constraints
- Backend NÃO muda. Endpoints: `POST/GET /invites`, `DELETE /invites/:id`, `POST /auth/register` {inviteCode, username, email, password}, `POST /auth/change-password`, `POST /auth/change-email` {currentPassword, email} (ver `backend/src/modules/auth/auth.routes.ts` para o corpo exato de change-password), `POST /auth/delete-account`.
- Convite: `expiresInDays` 1–30, defeito 7; `role` `user`|`admin`, defeito `user`; estados `active|used|expired`. O `code` só vem na resposta do POST.
- Todo o texto em `lib/l10n/app_pt.arb` e `app_en.arb` (PT-PT), depois `flutter gen-l10n`.
- Botões que chamam a API: `ActionLock`; formulários: `DraftGuard`; erros: `friendlyError`; ações perigosas: `destructiveButtonStyle` (procurar usos existentes e copiar o padrão).
- Testes automáticos adiados (backlog do Paulo): cada tarefa verifica com `flutter analyze` sem avisos novos + verificação manual na app web.
- Commits: mostrar mensagem e ficheiros ao Paulo e esperar "sim".

## Review Focus
1. Código de convite fechado/perdido antes de copiar → o diálogo não fecha ao tocar fora (`barrierDismissible: false`) e avisa que o código não volta a aparecer.
2. Código colado com espaços/minúsculas → `trim()` antes de enviar (o servidor decide o resto).
3. Convite expirado/usado/inválido no registo → mensagem amigável (friendlyError), formulário mantém os dados.
4. Mudar email para um já usado ou password atual errada → erro amigável, sem fechar o diálogo.
5. Utilizador não-admin → item "Convites" não aparece no Mais.

---

### Task 1: InvitesRepository + ecrã Convites (admin)

**Files:**
- Create: `frontend/lib/features/invites/invites_repository.dart`
- Create: `frontend/lib/features/invites/invites_screen.dart`
- Modify: `frontend/pubspec.yaml` (`share_plus`)
- Modify: `frontend/lib/features/files/files_screen.dart` (~1741, item no grupo `account` só `if (widget.user.isAdmin)`), `frontend/lib/main.dart` (criar/passar o repositório como os outros)
- Modify: ARB pt/en

**Interfaces:**
- Produces: `class Invite { int id; String role; String status; DateTime expiresAt; DateTime createdAt; factory Invite.fromJson(Map<String,dynamic>) }`, `class CreatedInvite { Invite invite; String code; }`, `InvitesRepository(ApiClient)` com `Future<List<Invite>> list()`, `Future<CreatedInvite> create({int days = 7, String role = 'user'})`, `Future<void> revoke(int id)`.

- [ ] Step 1: `flutter pub add share_plus`.
- [ ] Step 2: Repositório (campos conforme `invites.repository.ts`/`InviteInfo`).
- [ ] Step 3: `InvitesScreen`: lista com estado+validade, pull-to-refresh, FAB "Novo convite" → diálogo (validade 1/7/30 dias, papel) → diálogo do código (texto selecionável grande, Copiar via `Clipboard`, Partilhar via `SharePlus`, aviso "só aparece agora", `barrierDismissible: false`); revogar só nos `active`, botão vermelho com confirmação.
- [ ] Step 4: Ligar no Mais (só admin) e textos ARB; `flutter gen-l10n`.
- [ ] Step 5: `flutter analyze` → sem problemas novos. Manual: admin cria convite, copia, revoga; conta normal não vê o item.
- [ ] Step 6: Commit `feat(app): manage invites from the app`.

### Task 2: Criar conta com convite

**Files:**
- Create: `frontend/lib/features/auth/register_screen.dart`
- Modify: `frontend/lib/features/auth/login_screen.dart` (TextButton "Tenho um convite" junto ao "Esqueci-me", mesmo fluxo de `_connectServer` + `push<User>` + `onLoggedIn`)
- Modify: ARB pt/en

**Interfaces:**
- Consumes: `AuthRepository.register(inviteCode, username, email, password)` (existe).
- Produces: `RegisterScreen({required AuthRepository auth})` que faz `Navigator.pop(context, user)`.

- [ ] Step 1: Formulário (código, utilizador, email, password, confirmar) com validação local (campos obrigatórios, passwords iguais, email com `@`), `trim()` em código/utilizador/email, DraftGuard, ActionLock, friendlyError.
- [ ] Step 2: Link no login + ARB + gen-l10n.
- [ ] Step 3: `flutter analyze`. Manual: convite da Task 1 → conta criada e entra; código inválido → erro, dados mantêm-se.
- [ ] Step 4: Commit `feat(app): sign up with an invite code`.

### Task 3: A minha conta — mudar password e email

**Files:**
- Modify: `frontend/lib/features/auth/auth_repository.dart`, `frontend/lib/features/auth/account_screen.dart`, `frontend/lib/features/files/files_screen.dart` (`_openAccount` passa callbacks), `frontend/lib/main.dart`
- Modify: ARB pt/en

**Interfaces:**
- Produces: `Future<void> changePassword(String currentPassword, String newPassword)`, `Future<void> changeEmail(String currentPassword, String email)` em `AuthRepository`; `AccountScreen` ganha `onChangePassword` e `onChangeEmail` com essas assinaturas.

- [ ] Step 1: Métodos no repositório (se a resposta trouxer token novo, guardá-lo como `_startSession` faz — verificar a rota).
- [ ] Step 2: Duas ListTiles no `AccountScreen` acima de "Apagar conta", cada uma abre diálogo com scroll (password atual + nova/confirmar, ou password atual + email), ActionLock, erro no próprio diálogo, SnackBar de sucesso.
- [ ] Step 3: Ligar callbacks; item "A minha conta" passa a aparecer mesmo sem `onDeleteAccount` se fizer sentido. ARB + gen-l10n.
- [ ] Step 4: `flutter analyze`. Manual: mudar password → logout/login com a nova; password atual errada → erro; mudar email.
- [ ] Step 5: Commit `feat(app): change account password and email`.

### Task 4: Documentação

**Files:** `docs/guia-utilizador.md`, `README.md`, `docs/test-plan.md` (checks novos na 6b), e no fim agente `atualizar-entrevista`.

- [ ] Step 1: Guia: secções "Convidar a família", "Criar conta com convite", "Mudar password/email"; remover a nota da lacuna se existir.
- [ ] Step 2: README e test-plan.
- [ ] Step 3: Commit `docs: invites, sign-up and account settings`.
