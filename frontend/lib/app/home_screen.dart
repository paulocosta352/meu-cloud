import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_repository.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.user, required this.onLogout});

  final User user;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meu Cloud'),
        actions: [
          IconButton(icon: const Icon(Icons.logout), tooltip: 'Sair', onPressed: onLogout),
        ],
      ),
      body: Center(child: Text('Olá, ${user.username}!')),
    );
  }
}