import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import 'access_repository.dart';
import '../../core/ui/action_lock.dart';

String _day(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}';
}

/// "Access" (admin): how the server is reached from outside the home, over HTTPS.
///  - Tailscale: only people on your Tailscale network (the most secure).
///  - Public domain: anyone on the internet; by default only for public links.
class AccessScreen extends StatefulWidget {
  const AccessScreen({
    super.key,
    required this.access,
    this.pollEvery = const Duration(seconds: 2),
  });

  final AccessRepository access;
  final Duration pollEvery;

  @override
  State<AccessScreen> createState() => _AccessScreenState();
}

class _AccessScreenState extends State<AccessScreen> with ActionLock {
  AccessStatus? _status;
  String? _error;
  Timer? _poll;
  final _domain = TextEditingController();
  final _email = TextEditingController();
  bool _publicOnly = true;

  @override
  void initState() {
    super.initState();
    _run(widget.access.status);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _domain.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _run(Future<AccessStatus> Function() action) =>
      runLocked('run', () async {
        try {
          final s = await action();
          if (!mounted) return;
          setState(() {
            _status = s;
            _error = null;
          });
          // While a certificate is being requested, keep polling.
          if (s.busy) {
            _poll ??= Timer.periodic(widget.pollEvery, (_) => _refresh());
          } else {
            _poll?.cancel();
            _poll = null;
          }
        } on ApiException catch (e) {
          if (mounted) setState(() => _error = e.message);
        }
      });

  Future<void> _refresh() => _run(widget.access.status);

  Future<void> _saveDomain() => runLocked('saveDomain', () async {
    final domain = _domain.text.trim();
    final email = _email.text.trim();
    if (domain.isEmpty || email.isEmpty) {
      setState(() => _error = context.l10n.accessDomainNeedsBoth);
      return;
    }
    await _run(
      () => widget.access.setDomain(
        domain: domain,
        email: email,
        publicOnly: _publicOnly,
      ),
    );
  });

  Future<void> _removeDomain() => runLocked('removeDomain', () async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.accessRemoveDomainTitle),
        content: Text(l.accessRemoveDomainBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.accessRemoveDomain),
          ),
        ],
      ),
    );
    if (ok == true) await _run(widget.access.removeDomain);
  });

  Future<void> _editPort(AccessStatus s) => runLocked('editPort', () async {
    final port = await showDialog<int>(
      context: context,
      builder: (_) => _PortDialog(current: s.httpsPort),
    );
    if (port != null && port > 0 && port < 65536) {
      await _run(() => widget.access.update(httpsPort: port));
    }
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = _status;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.accessTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l.accessRefresh,
            onPressed: _refresh,
          ),
        ],
      ),
      body: s == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                _summary(s),
                const SizedBox(height: 16),
                _tailscaleCard(s),
                const SizedBox(height: 16),
                _domainCard(s),
              ],
            ),
    );
  }

  Widget _summary(AccessStatus s) {
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(
              s.httpsListening ? Icons.lock : Icons.lock_open,
              color: s.httpsListening
                  ? context.appColors.success
                  : colors.outline,
            ),
            title: Text(
              s.httpsListening
                  ? l.accessHttpsOn(s.httpsPort)
                  : l.accessHttpsOff,
            ),
            subtitle: s.httpsError == null
                ? null
                : Text(
                    l.accessHttpsError(s.httpsError!),
                    style: TextStyle(color: colors.error),
                  ),
            trailing: TextButton(
              onPressed: () => _editPort(s),
              child: Text(l.accessChangePort),
            ),
          ),
          if (s.publicUrl != null)
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(l.accessPublicUrl),
              subtitle: SelectableText(s.publicUrl!),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                tooltip: l.accessCopy,
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: s.publicUrl!)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _jobLine(CertJob job, String? error, DateTime? validTo) {
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return switch (job) {
      CertJob.working => Row(
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(l.accessRequesting)),
        ],
      ),
      CertJob.error => Text(
        l.accessCertError(error ?? ''),
        style: TextStyle(color: colors.error),
      ),
      _ =>
        validTo != null
            ? Text(l.accessCertValid(_day(validTo)))
            : const SizedBox.shrink(),
    };
  }

  Widget _tailscaleCard(AccessStatus s) {
    final l = context.l10n;
    final theme = Theme.of(context);
    String state;
    if (!s.tailscaleInstalled) {
      state = l.accessTailscaleMissing;
    } else if (!s.tailscaleRunning) {
      state = l.accessTailscaleOff;
    } else if (!s.tailscaleHttpsEnabled) {
      state = l.accessTailscaleNoHttps;
    } else {
      state = l.accessTailscaleReady(s.tailscaleHost ?? '');
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.vpn_lock),
              title: Text(
                l.accessTailscale,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(l.accessTailscaleExplain),
              value: s.tailscaleEnabled,
              onChanged: s.tailscaleJob == CertJob.working
                  ? null
                  : (v) => _run(() => widget.access.setTailscale(v)),
            ),
            Text(state),
            const SizedBox(height: 4),
            if (s.tailscaleEnabled)
              _jobLine(s.tailscaleJob, s.tailscaleError, s.tailscaleValidTo),
            if (s.tailscaleInstalled && !s.tailscaleHttpsEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l.accessTailscaleHowTo,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _domainCard(AccessStatus s) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (s.domain == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.public),
                title: Text(l.accessDomain, style: theme.textTheme.titleMedium),
                subtitle: Text(l.accessDomainExplain),
              ),
              Text(l.accessDomainSteps, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _domain,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: l.accessDomainName,
                  hintText: 'cloud.exemplo.pt',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _email,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: l.accessDomainEmail,
                  helperText: l.accessDomainEmailHelp,
                  border: const OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.accessPublicOnly),
                subtitle: Text(l.accessPublicOnlyHelp),
                value: _publicOnly,
                onChanged: (v) => setState(() => _publicOnly = v),
              ),
              FilledButton.icon(
                onPressed: _saveDomain,
                icon: const Icon(Icons.verified_user),
                label: Text(l.accessGetCertificate),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.public),
              title: Text(s.domain!, style: theme.textTheme.titleMedium),
              subtitle: Text(
                s.resolvesTo.isEmpty
                    ? l.accessDomainNoDns
                    : l.accessDomainPointsTo(s.resolvesTo.join(', ')),
              ),
            ),
            _jobLine(s.domainJob, s.domainError, s.domainValidTo),
            if (!s.port80Listening && s.port80Error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l.accessPort80Error(s.port80Error!),
                  style: TextStyle(color: colors.error),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.accessPublicOnly),
              subtitle: Text(l.accessPublicOnlyHelp),
              value: s.domainPublicOnly,
              onChanged: (v) =>
                  _run(() => widget.access.update(domainPublicOnly: v)),
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: s.domainJob == CertJob.working
                      ? null
                      : () => _run(
                          () => widget.access.setDomain(
                            domain: s.domain!,
                            email: s.email ?? '',
                            publicOnly: s.domainPublicOnly,
                          ),
                        ),
                  icon: const Icon(Icons.refresh),
                  label: Text(l.accessTryAgain),
                ),
                TextButton.icon(
                  onPressed: _removeDomain,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(l.accessRemoveDomain),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// HTTPS port dialog. The controller lives with the dialog (and is only disposed when the
/// dialog leaves the screen, after the exit animation).
class _PortDialog extends StatefulWidget {
  const _PortDialog({required this.current});

  final int current;

  @override
  State<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends State<_PortDialog> {
  late final _port = TextEditingController(text: '${widget.current}');

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true, // with the keyboard open, the dialog scrolls
      title: Text(l.accessHttpsPort),
      content: TextField(
        controller: _port,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(helperText: l.accessHttpsPortHelp),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, int.tryParse(_port.text.trim())),
          child: Text(l.save),
        ),
      ],
    );
  }
}
