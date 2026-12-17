import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/setup/setup_repository.dart';
import 'package:meu_cloud/main.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

void main() {
  late FakeApiClient api;

  MeuCloudApp app({SetupRepository? setup}) => MeuCloudApp(
    api: api,
    auth: AuthRepository(api, FakeTokenStorage()),
    files: FilesRepository(api),
    setup: setup,
  );

  setUp(() => api = FakeApiClient());

  /// The app follows the device language: Portuguese is pinned.
  void usePortuguese(WidgetTester tester) {
    tester.platformDispatcher.localesTestValue = const [Locale('pt')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  }

  testWidgets('servidor em modo de configuração mostra o assistente', (
    tester,
  ) async {
    api.responder = (_) async => {
      'setup': true,
      'needsStorage': true,
      'needsAdmin': true,
    };
    usePortuguese(tester);
    await tester.pumpWidget(app(setup: SetupRepository(api)));
    await tester.pumpAndSettle();
    expect(find.text('Configurar o Meu Cloud'), findsOneWidget);
    expect(find.text('Bem-vindo!'), findsOneWidget);
    expect(find.text('Entrar'), findsNothing);
  });

  testWidgets('servidor já configurado mostra o login', (tester) async {
    api.responder = (_) async => {'setup': false};
    usePortuguese(tester);
    await tester.pumpWidget(app(setup: SetupRepository(api)));
    await tester.pumpAndSettle();
    expect(find.text('Configurar o Meu Cloud'), findsNothing);
    expect(find.text('Entrar'), findsWidgets);
  });

  testWidgets('sem SetupRepository vai direto para o login', (tester) async {
    usePortuguese(tester);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Configurar o Meu Cloud'), findsNothing);
    expect(find.text('Entrar'), findsWidgets);
    expect(api.requests.where((r) => r.path.startsWith('/setup')), isEmpty);
  });
}
