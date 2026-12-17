import 'package:material_ui/material_ui.dart';

import '../../core/errors/friendly_error.dart';
import '../../core/ui/action_lock.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import 'updates_repository.dart';

String _when(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

/// "Updates" (admin): installed version, latest version, the Update button and the option to
/// install automatically overnight. The server only accepts versions signed with the official key.
class UpdatesScreen extends StatefulWidget {
  const UpdatesScreen({super.key, required this.updates});

  final UpdatesRepository updates;

  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen> with ActionLock {
  UpdateStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Show what the server already knows right away; if it never checked, check now.
    _load(() async {
      final s = await widget.updates.status();
      return s.checkedAt == null ? widget.updates.check() : s;
    });
  }

  Future<void> _load(Future<UpdateStatus> Function() action) async {
    try {
      final s = await action();
      if (mounted) {
        setState(() {
          _status = s;
          _error = null;
        });
      }
    } catch (e, st) {
      if (mounted) setState(() => _error = friendlyError(e, st));
    }
  }

  Future<void> _check() =>
      runLocked('check', () => _load(widget.updates.check));

  Future<void> _setAuto(bool v) =>
      runLocked('auto', () => _load(() => widget.updates.setAuto(v)));

  Future<void> _install() => runLocked('install', () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.updatesInstallConfirmTitle(_status!.latestVersion ?? '')),
        content: SingleChildScrollView(
          child: Text(l.updatesInstallConfirmBody),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.updatesInstall),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _load(widget.updates.install);
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = _status;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.updatesTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l.updatesCheckNow,
            onPressed: isRunning('check') || (s?.installing ?? false)
                ? null
                : _check,
          ),
        ],
      ),
      body: s == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
            )
          : _body(context, s),
    );
  }

  Widget _body(BuildContext context, UpdateStatus s) {
    final l = context.l10n;
    final app = context.appColors;
    final theme = Theme.of(context);
    final (icon, color, headline) = s.installing
        ? (Icons.downloading, theme.colorScheme.primary, l.updatesInstalling)
        : s.updateAvailable
        ? (
            Icons.new_releases_outlined,
            app.warning,
            l.updatesAvailable(s.latestVersion ?? ''),
          )
        : (Icons.check_circle, app.success, l.updatesUpToDate);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: Icon(icon, color: color, size: 32),
            title: Text(headline),
            subtitle: Text(
              [
                l.updatesCurrent(s.currentVersion),
                s.checkedAt == null
                    ? l.updatesNeverChecked
                    : l.updatesCheckedAt(_when(s.checkedAt!)),
              ].join('\n'),
            ),
            isThreeLine: true,
          ),
        ),
        if (_error != null || s.state == 'failed')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error ?? l.updatesLastFailed,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (s.updateAvailable && !s.installing) ...[
          const SizedBox(height: 16),
          if (s.canInstall)
            FilledButton.icon(
              icon: const Icon(Icons.system_update_alt),
              label: Text(l.updatesInstall),
              onPressed: isRunning('install') ? null : _install,
            )
          else
            Text(l.updatesManual),
          if (s.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(l.updatesNotes, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            SelectableText(s.notes.trim()),
          ],
        ],
        const SizedBox(height: 16),
        const Divider(),
        SwitchListTile(
          title: Text(l.updatesAuto),
          subtitle: Text(s.canInstall ? l.updatesAutoHelp : l.updatesManual),
          value: s.auto,
          onChanged: !s.canInstall || isRunning('auto') ? null : _setAuto,
        ),
        const SizedBox(height: 8),
        Text(l.updatesSignedNote, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
