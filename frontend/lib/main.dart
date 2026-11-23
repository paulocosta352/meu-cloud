import 'package:material_ui/material_ui.dart';

import 'core/api/api_client.dart';
import 'core/api/api_exception.dart';

/// Endereço do servidor. Pode ser trocado sem mexer no código:
///   flutter run --dart-define=API_URL=http://outro-ip:3000
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://192.168.1.71:3000',
);

void main() {
  runApp(MeuCloudApp(api: ApiClient(baseUrl: apiUrl)));
}

class MeuCloudApp extends StatelessWidget {
  const MeuCloudApp({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Meu Cloud',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: Scaffold(
        appBar: AppBar(title: const Text('Meu Cloud')),
        body: Center(
          child: FutureBuilder<Map<String, dynamic>>(
            future: api.get('/health'),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const CircularProgressIndicator();
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                final message = error is ApiException ? error.message : '$error';
                return Text('❌ $message');
              }
              return Text('✅ Servidor: ${snapshot.data!['status']}');
            },
          ),
        ),
      ),
    );
  }
}