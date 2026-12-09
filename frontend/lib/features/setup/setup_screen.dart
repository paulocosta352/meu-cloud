import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import '../auth/auth_repository.dart';
import '../legal/legal.dart';
import 'setup_repository.dart';

/// Assistente da primeira vez: código do servidor → onde guardar os ficheiros →
/// conta de administrador. Pensado para qualquer pessoa: um passo de cada vez, com o
/// mais indicado já escolhido.
class SetupScreen extends StatefulWidget {
  const SetupScreen({
    super.key,
    required this.setup,
    required this.auth,
    required this.status,
    required this.onDone,
    this.waitForServer = const Duration(milliseconds: 500),
  });

  final SetupRepository setup;
  final AuthRepository auth;
  final SetupStatus status;

  /// Acabou. Com [User] = já entrou como administrador; `null` = ir para o login
  /// (reinstalação: a cloud que já existia tem as suas contas).
  final void Function(User? user) onDone;

  /// Intervalo entre perguntas ao servidor enquanto ele passa para a app completa.
  final Duration waitForServer;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _Step { code, storage, admin }

class _SetupScreenState extends State<SetupScreen> {
  _Step _step = _Step.code;
  bool _busy = false;
  String? _error;

  final _code = TextEditingController();
  final _customPath = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _adminForm = GlobalKey<FormState>();

  List<SetupDisk>? _disks;

  /// Disco escolhido (`null` = "Outra pasta").
  SetupDisk? _disk;
  bool _other = false;

  @override
  void dispose() {
    for (final c in [
      _code,
      _customPath,
      _username,
      _email,
      _password,
      _confirm,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() => _run(() async {
    await widget.setup.verify(_code.text);
    if (!widget.status.needsStorage) {
      setState(() => _step = _Step.admin);
      return;
    }
    final disks = await widget.setup.disks();
    if (!mounted) return;
    setState(() {
      _disks = disks;
      _disk =
          disks.where((d) => d.recommended).firstOrNull ?? disks.firstOrNull;
      _other = disks.isEmpty;
      _step = _Step.storage;
    });
  });

  Future<void> _chooseStorage() => _run(() async {
    final path = _other ? _customPath.text.trim() : _disk!.suggestedPath;
    if (path.isEmpty) {
      setState(() => _error = context.l10n.setupPathRequired);
      return;
    }
    final result = await widget.setup.chooseStorage(path);
    if (!mounted) return;
    if (result.needsAdmin) {
      setState(() => _step = _Step.admin);
    } else {
      // Já lá havia uma cloud com contas: entra-se com elas.
      await _waitForServer();
      widget.onDone(null);
    }
  });

  Future<void> _createAdmin() async {
    if (!_adminForm.currentState!.validate()) return;
    await _run(() async {
      final session = await widget.setup.createAdmin(
        username: _username.text,
        password: _password.text,
        email: _email.text,
      );
      await _waitForServer();
      final user = await widget.auth.startSession(session);
      widget.onDone(user);
    });
  }

  /// O servidor fecha o assistente e arranca a app completa (demora um instante).
  Future<void> _waitForServer() async {
    for (var i = 0; i < 40; i++) {
      try {
        if (await widget.setup.status() == null) return;
      } on ApiException {
        // A meio da troca: ainda não responde.
      }
      await Future<void>.delayed(widget.waitForServer);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final steps = widget.status.needsStorage ? 3 : 2;
    final index = switch (_step) {
      _Step.code => 1,
      _Step.storage => 2,
      _Step.admin => steps,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.setupTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  l.setupStep(index, steps),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: index / steps),
                const SizedBox(height: 24),
                ...switch (_step) {
                  _Step.code => _codeStep(l),
                  _Step.storage => _storageStep(l),
                  _Step.admin => _adminStep(l),
                },
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
  );

  Widget _button(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: FilledButton(
      onPressed: _busy ? null : onPressed,
      child: _busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    ),
  );

  List<Widget> _codeStep(AppLocalizations l) => [
    _title(l.setupWelcome),
    Text(l.setupCodeExplain),
    const SizedBox(height: 16),
    TextField(
      controller: _code,
      autofocus: true,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: l.setupCode,
        hintText: 'ABCD-EFGH',
      ),
      onSubmitted: (_) => _verify(),
    ),
    _button(l.setupContinue, _verify),
  ];

  List<Widget> _storageStep(AppLocalizations l) {
    final disks = _disks ?? const <SetupDisk>[];
    return [
      _title(l.setupWhereTitle),
      Text(l.setupWhereExplain),
      const SizedBox(height: 16),
      RadioGroup<Object>(
        groupValue: _other ? 'other' : _disk,
        onChanged: (v) => setState(() {
          _other = v == 'other';
          if (v is SetupDisk) _disk = v;
        }),
        child: Column(
          children: [
            for (final d in disks) DiskTile(disk: d),
            RadioListTile<Object>(
              value: 'other',
              title: Text(l.setupOtherFolder),
              subtitle: Text(l.setupOtherFolderHelp),
            ),
          ],
        ),
      ),
      if (_other)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: _customPath,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l.setupFolderPath,
              hintText: l.setupFolderPathHint,
            ),
          ),
        )
      else if (_disk?.isSystem ?? false)
        _Note(l.setupSystemDiskWarning)
      else if (_disk?.isNetwork ?? false)
        _Note(l.setupNetworkDiskWarning),
      if (!_other && _disk != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(l.setupWillCreate(_disk!.suggestedPath)),
        ),
      _button(l.setupUseThis, _chooseStorage),
    ];
  }

  List<Widget> _adminStep(AppLocalizations l) => [
    _title(l.setupAdminTitle),
    Text(l.setupAdminExplain),
    const SizedBox(height: 16),
    Form(
      key: _adminForm,
      child: Column(
        children: [
          TextFormField(
            controller: _username,
            autocorrect: false,
            decoration: InputDecoration(labelText: l.loginUsername),
            validator: (v) =>
                (v ?? '').trim().length < 3 ? l.setupUsernameRule : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _email,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: l.setupEmailOptional,
              helperText: l.setupEmailHelp,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l.password,
              helperText: l.passwordMinLength,
            ),
            validator: (v) => (v ?? '').length < 8 ? l.passwordMinLength : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _confirm,
            obscureText: true,
            decoration: InputDecoration(labelText: l.forgotRepeat),
            validator: (v) => v != _password.text ? l.forgotMismatch : null,
            onFieldSubmitted: (_) => _createAdmin(),
          ),
          const SizedBox(height: 12),
          LegalAcceptField(
            load: widget.setup.legalText,
            docs: const [LegalDoc.license, LegalDoc.terms],
          ),
        ],
      ),
    ),
    _button(l.setupFinish, _createAdmin),
  ];
}

/// Um disco numa lista para escolher (assistente inicial e "Mudar de disco").
class DiskTile extends StatelessWidget {
  const DiskTile({super.key, required this.disk});

  final SetupDisk disk;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final used = disk.totalBytes == 0
        ? 0.0
        : 1 - disk.freeBytes / disk.totalBytes;
    return RadioListTile<Object>(
      value: disk,
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(disk.mount),
          if (disk.recommended)
            Chip(
              label: Text(l.setupRecommended),
              visualDensity: VisualDensity.compact,
            ),
          if (disk.isSystem)
            Chip(
              label: Text(l.setupSystemDisk),
              visualDensity: VisualDensity.compact,
            ),
          if (disk.isNetwork)
            Chip(
              label: Text(l.setupNetworkDisk),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          LinearProgressIndicator(value: used),
          const SizedBox(height: 4),
          Text(
            l.setupDiskFree(
              formatBytes(disk.freeBytes),
              formatBytes(disk.totalBytes),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
