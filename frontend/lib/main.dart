import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'core/api/api_client.dart';
import 'core/api/server_settings.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/token_storage.dart';
import 'features/files/files_repository.dart';
import 'features/files/files_screen.dart';
import 'features/storage/storage_repository.dart';
import 'features/trash/trash_repository.dart';

/// Endereço inicial do servidor (alterável com --dart-define=API_URL=...).
/// Telemóvel: por defeito, o IP fixo do servidor na rede privada Tailscale;
/// o utilizador pode mudá-lo no ecrã de login (fica guardado).
/// Browser: o próprio servidor que serviu a página (o site e a API vêm do mesmo sítio).
const _apiUrlOverride = String.fromEnvironment('API_URL');
const _mobileDefaultApiUrl = 'http://100.116.60.28:3000';

String get apiUrl {
  if (_apiUrlOverride.isNotEmpty) return _apiUrlOverride;
  return kIsWeb ? Uri.base.origin : _mobileDefaultApiUrl;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient(baseUrl: apiUrl);
  ServerSettings? server;
  if (!kIsWeb && _apiUrlOverride.isEmpty) {
    server = ServerSettings(api, ServerStorage());
    await server.load();
  }
  final auth = AuthRepository(api, TokenStorage());
  final files = FilesRepository(api);
  final storage = StorageRepository(api);
  final trash = TrashRepository(api);
  runApp(
    MeuCloudApp(
      auth: auth,
      files: files,
      storage: storage,
      trash: trash,
      server: server,
    ),
  );
}

class MeuCloudApp extends StatefulWidget {
  const MeuCloudApp({
    super.key,
    required this.auth,
    required this.files,
    this.storage,
    this.trash,
    this.server,
  });

  final AuthRepository auth;
  final FilesRepository files;
  final StorageRepository? storage;
  final TrashRepository? trash;

  /// `null` na web (o servidor é o que serviu a página).
  final ServerSettings? server;

  @override
  State<MeuCloudApp> createState() => _MeuCloudAppState();
}

class _MeuCloudAppState extends State<MeuCloudApp> {
  User? _user;
  bool _restoring = true;

  @override
  void initState() {
    super.initState();
    widget.auth.restoreSession().then((user) {
      setState(() {
        _user = user;
        _restoring = false;
      });
    });
  }

  Future<void> _logout() async {
    await widget.auth.logout();
    setState(() => _user = null);
  }

  @override
  Widget build(BuildContext context) {
    final Widget screen;
    if (_restoring) {
      screen = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (_user == null) {
      screen = LoginScreen(
        auth: widget.auth,
        server: widget.server,
        onLoggedIn: (user) => setState(() => _user = user),
      );
    } else {
      screen = FilesScreen(
        files: widget.files,
        storage: widget.storage,
        trash: widget.trash,
        user: _user!,
        onLogout: _logout,
      );
    }

    return MaterialApp(
      title: 'Meu Cloud',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: screen,
    );
  }
}
