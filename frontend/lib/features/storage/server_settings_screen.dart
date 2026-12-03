import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../access/access_repository.dart';
import '../access/access_screen.dart';
import '../disks/disks_repository.dart';
import '../disks/disks_screen.dart';
import '../external/external_folders_screen.dart';
import '../external/external_repository.dart';
import '../gamedisk/gamedisk_repository.dart';
import '../gamedisk/gamedisk_screen.dart';
import '../health/health_repository.dart';
import '../health/health_screen.dart';
import '../network/network_repository.dart';
import '../network/network_screen.dart';
import '../server_backup/server_backup_repository.dart';
import '../server_backup/server_backup_screen.dart';
import '../updates/updates_repository.dart';
import '../updates/updates_screen.dart';
import 'migration_screen.dart';
import 'storage_repository.dart';

/// "Definições do servidor" (admin): todas as ferramentas do servidor numa lista, com uma
/// frase a explicar cada uma (em vez de ícones escondidos).
class ServerSettingsScreen extends StatelessWidget {
  const ServerSettingsScreen({
    super.key,
    required this.storage,
    this.disks,
    this.external,
    this.health,
    this.serverBackup,
    this.access,
    this.network,
    this.games,
    this.updates,
  });

  final StorageRepository storage;
  final DisksRepository? disks;
  final ExternalRepository? external;
  final HealthRepository? health;
  final ServerBackupRepository? serverBackup;
  final AccessRepository? access;
  final NetworkRepository? network;
  final GameDiskRepository? games;
  final UpdatesRepository? updates;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    void open(Widget screen, {String? name}) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (_) => screen,
      ),
    );
    Widget tile(
      IconData icon,
      String title,
      String subtitle,
      VoidCallback onTap,
    ) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.serverSettingsTitle)),
      body: ListView(
        children: [
          section(l.serverSettingsStorage),
          if (disks != null)
            tile(
              Icons.dns_outlined,
              l.disksTitle,
              l.serverSettingsDisksHelp,
              () => open(DisksScreen(disks: disks!, storage: storage)),
            ),
          tile(
            Icons.drive_file_move_outline,
            l.migrationOpen,
            l.serverSettingsMoveHelp,
            () => open(MigrationScreen(storage: storage)),
          ),
          if (external != null)
            tile(
              Icons.storage,
              l.externalTitle,
              l.serverSettingsExternalHelp,
              () => open(ExternalFoldersScreen(repository: external!)),
            ),
          if (games != null)
            tile(
              Icons.sports_esports_outlined,
              l.gameDiskTitle,
              l.serverSettingsGamesHelp,
              () => open(GameDiskScreen(games: games!)),
            ),
          section(l.serverSettingsProtection),
          if (health != null)
            tile(
              Icons.monitor_heart_outlined,
              l.healthTitle,
              l.serverSettingsHealthHelp,
              () => open(HealthScreen(health: health!)),
            ),
          if (serverBackup != null)
            tile(
              Icons.cloud_sync_outlined,
              l.serverBackupTitle,
              l.serverSettingsBackupHelp,
              () => open(
                ServerBackupScreen(backup: serverBackup!),
                name: ServerBackupScreen.routeName,
              ),
            ),
          section(l.serverSettingsNetwork),
          if (access != null)
            tile(
              Icons.public,
              l.accessTitle,
              l.serverSettingsAccessHelp,
              () => open(AccessScreen(access: access!)),
            ),
          if (network != null)
            tile(
              Icons.network_check,
              l.networkTitle,
              l.serverSettingsNetworkHelp,
              () => open(NetworkScreen(network: network!)),
            ),
          if (updates != null) ...[
            section(l.updatesTitle),
            tile(
              Icons.system_update_alt,
              l.updatesTitle,
              l.serverSettingsUpdatesHelp,
              () => open(UpdatesScreen(updates: updates!)),
            ),
          ],
        ],
      ),
    );
  }
}
