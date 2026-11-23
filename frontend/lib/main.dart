import 'package:material_ui/material_ui.dart';

import 'app/home_screen.dart';
import 'core/api/api_client.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/token_storage.dart';

/// Endereço do servidor (alterável com --dart-define=API_URL=...).
const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://192.168.1.71:3000');

void main() {
  final auth = AuthRepository(ApiClient(baseUrl: apiUrl), TokenStorage());
  runApp(MeuCloudApp(auth: auth));
}

class MeuCloudApp extends StatefulWidget {
  const MeuCloudApp({super.key, required this.auth});

  final AuthRepository auth;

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
      screen = HomeScreen(user: _user!, onLogout: _logout);
    }

    return MaterialApp(
      title: 'Meu Cloud',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: screen,
    );
  }
}