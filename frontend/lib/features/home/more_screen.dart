import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../auth/auth_repository.dart';

/// Uma opção do separador "Mais".
class MoreItem {
  const MoreItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Separador "Mais": o que não tem separador próprio, arrumado em grupos
/// (Partilha, Ferramentas, Conta), cada opção com ícone. "Terminar sessão"
/// fica no fim e a vermelho. Grupos vazios não aparecem.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.user,
    required this.sharing,
    required this.tools,
    required this.account,
    required this.onLogout,
  });

  final User user;
  final List<MoreItem> sharing;
  final List<MoreItem> tools;
  final List<MoreItem> account;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget group(String title, List<MoreItem> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(color: colors.primary),
          ),
        ),
        for (final item in items)
          ListTile(
            leading: Icon(item.icon),
            title: Text(item.label),
            onTap: item.onTap,
          ),
      ],
    );

    final groups = [
      if (sharing.isNotEmpty) group(l.moreSharing, sharing),
      if (tools.isNotEmpty) group(l.moreTools, tools),
      if (account.isNotEmpty) group(l.moreAccount, account),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: Text(user.username.characters.first.toUpperCase()),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user.username, overflow: TextOverflow.ellipsis),
                  Text(
                    user.isAdmin ? l.roleAdmin : l.roleUser,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        children: [
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const Divider(indent: 16, endIndent: 16),
            groups[i],
          ],
          // A ação perigosa fica no fim e a vermelho.
          ListTile(
            leading: const Icon(Icons.logout),
            iconColor: colors.error,
            textColor: colors.error,
            title: Text(l.logout(user.username)),
            onTap: onLogout,
          ),
        ],
      ),
    );
  }
}
