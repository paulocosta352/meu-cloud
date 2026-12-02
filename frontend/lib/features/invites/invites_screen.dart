import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/errors/friendly_error.dart';
import '../../core/ui/action_lock.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import 'invites_repository.dart';

/// "Convites" (só admin): ver os convites, criar um novo e revogar os ativos.
/// O código de um convite só aparece no momento em que é criado.
class InvitesScreen extends StatefulWidget {
  const InvitesScreen({super.key, required this.invites});

  final InvitesRepository invites;

  @override
  State<InvitesScreen> createState() => _InvitesScreenState();
}

class _InvitesScreenState extends State<InvitesScreen>
    with ActionLock<InvitesScreen> {
  List<Invite>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.invites.list();
      // Mais recentes primeiro.
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } catch (e, s) {
      if (!mounted) return;
      // Com a lista já à vista, uma falha ao atualizar não a esconde: só avisa.
      if (_items != null) {
        _snack(friendlyError(e, s));
      } else {
        setState(() => _error = friendlyError(e, s));
      }
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _create() => runLocked('create', () async {
    final options = await showDialog<(int, String)>(
      context: context,
      builder: (_) => const _NewInviteDialog(),
    );
    if (options == null || !mounted) return;
    try {
      final created = await widget.invites.create(
        days: options.$1,
        role: options.$2,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        // Fechar por engano perdia o código para sempre.
        barrierDismissible: false,
        builder: (_) => _InviteCodeDialog(code: created.code),
      );
      await _load();
    } catch (e, s) {
      if (mounted) _snack(friendlyError(e, s));
    }
  });

  Future<void> _revoke(Invite invite) => runLocked(invite.id, () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.invitesRevokeConfirm),
        content: Text(l.invitesRevokeText),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.invitesRevoke),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.invites.revoke(invite.id);
      await _load();
    } catch (e, s) {
      if (mounted) _snack(friendlyError(e, s));
    }
  });

  String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: Text(l.tryAgain)),
            ],
          ),
        ),
      );
    } else if (_items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.invitesIntro),
            ),
            if (_items!.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l.invitesEmpty),
              ),
            for (final invite in _items!)
              ListTile(
                leading: Icon(
                  invite.isActive ? Icons.mail_outline : Icons.mail,
                  color: invite.isActive ? colors.primary : colors.outline,
                ),
                title: Text(switch (invite.status) {
                  'active' => l.invitesActive(_date(invite.expiresAt)),
                  'used' => l.invitesUsed,
                  _ => l.invitesExpired,
                }),
                subtitle: Text(
                  '${invite.role == 'admin' ? l.roleAdmin : l.roleUser}'
                  ' · ${l.invitesCreated(_date(invite.createdAt))}',
                ),
                trailing: invite.isActive
                    ? IconButton(
                        icon: Icon(Icons.block, color: colors.error),
                        tooltip: l.invitesRevoke,
                        onPressed: isRunning(invite.id)
                            ? null
                            : () => _revoke(invite),
                      )
                    : null,
              ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.invitesTitle)),
      body: body,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: isRunning('create') ? null : _create,
        icon: const Icon(Icons.person_add),
        label: Text(l.invitesNew),
      ),
    );
  }
}

/// Pergunta a validade e o papel do novo convite. Devolve `(dias, papel)`.
class _NewInviteDialog extends StatefulWidget {
  const _NewInviteDialog();

  @override
  State<_NewInviteDialog> createState() => _NewInviteDialogState();
}

class _NewInviteDialogState extends State<_NewInviteDialog> {
  int _days = InvitesRepository.defaultDays;
  String _role = 'user';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l.invitesNew),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.invitesValidity),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final d in const [1, 7, InvitesRepository.maxDays])
                ButtonSegment(value: d, label: Text(l.invitesDays(d))),
            ],
            selected: {_days},
            onSelectionChanged: (s) => setState(() => _days = s.first),
          ),
          const SizedBox(height: 16),
          Text(l.invitesRole),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'user', label: Text(l.roleUser)),
              ButtonSegment(value: 'admin', label: Text(l.roleAdmin)),
            ],
            selected: {_role},
            onSelectionChanged: (s) => setState(() => _role = s.first),
          ),
          if (_role == 'admin') ...[
            const SizedBox(height: 8),
            Text(
              l.invitesAdminWarning,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (_days, _role)),
          child: Text(l.invitesCreate),
        ),
      ],
    );
  }
}

/// Mostra o código acabado de criar, com Copiar e Partilhar.
class _InviteCodeDialog extends StatefulWidget {
  const _InviteCodeDialog({required this.code});

  final String code;

  @override
  State<_InviteCodeDialog> createState() => _InviteCodeDialogState();
}

class _InviteCodeDialogState extends State<_InviteCodeDialog> {
  /// O aviso de "copiado" fica no próprio botão: uma SnackBar ficaria por
  /// baixo da barreira escura do diálogo.
  bool _copied = false;

  String get code => widget.code;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final message = l.invitesShareText(code);
    return AlertDialog(
      scrollable: true,
      title: Text(l.invitesCodeTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(
            code,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontFamily: 'monospace', letterSpacing: 2),
          ),
          const SizedBox(height: 16),
          Text(l.invitesCodeOnce),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: Icon(_copied ? Icons.check : Icons.copy),
                label: Text(_copied ? l.invitesCopied : l.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (mounted) setState(() => _copied = true);
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.share),
                label: Text(l.shareAction),
                onPressed: () =>
                    SharePlus.instance.share(ShareParams(text: message)),
              ),
            ],
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.close),
        ),
      ],
    );
  }
}
