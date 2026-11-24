import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'core/api/api_client.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/token_storage.dart';
import 'features/files/files_repository.dart';
import 'features/files/files_screen.dart';

/// Endereço do servidor (alterável com --dart-define=API_URL=...).
/// Telemóvel: por defeito, o IP fixo do servidor na rede privada Tailscale.
/// Browser: o próprio servidor que serviu a página (o site e a API vêm do mesmo sítio).
const _apiUrlOverride = String.fromEnvironment('API_URL');
const _mobileDefaultApiUrl = 'http://100.116.60.28:3000';

String get apiUrl {
  if (_apiUrlOverride.isNotEmpty) return _apiUrlOverride;
  return kIsWeb ? Uri.base.origin : _mobileDefaultApiUrl;
}

void main() {
  final api = ApiClient(baseUrl: apiUrl);
  final auth = AuthRepository(api, TokenStorage());
  final files = FilesRepository(api);
  runApp(MeuCloudApp(auth: auth, files: files));
}

class MeuCloudApp extends StatefulWidget {
  const MeuCloudApp({super.key, required this.auth, required this.files});

  final AuthRepository auth;
  final FilesRepository files;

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
        onLoggedIn: (user) => setState(() => _user = user),
      );
    } else {
      screen = FilesScreen(
        files: widget.files,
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
