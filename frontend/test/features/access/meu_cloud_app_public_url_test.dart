import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/main.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

const _user = {'id': 1, 'username': 'ana', 'role': 'user'};

void main() {
  late FakeApiClient api;
  late FakeTokenStorage tokens;
  late Future<Map<String, dynamic>> Function(RecordedRequest r) publicUrl;

  MeuCloudApp app() => MeuCloudApp(
    api: api,
    auth: AuthRepository(api, tokens),
    files: FilesRepository(api),
  );

  setUp(() {
    api = FakeApiClient();
    tokens = FakeTokenStorage();
    publicUrl = (_) async => {'publicUrl': 'https://cloud.exemplo.pt'};
    api.responder = (r) async {
      switch (r.path) {
        case '/auth/login':
          return {'token': 't', 'user': _user};
        case '/auth/me':
          return {'user': _user};
        case '/access/public-url':
          return publicUrl(r);
        default:
          return {'entries': [], 'items': []};
      }
    };
  });

  void usePortuguese(WidgetTester tester) {
    tester.platformDispatcher.localesTestValue = const [Locale('pt')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  }

  Future<void> login(WidgetTester tester) async {
    usePortuguese(tester);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Utilizador'),
      'ana',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'x');
    await tester.tap(find.text('Entrar').last);
    await tester.pumpAndSettle();
  }

  int publicUrlRequests() =>
      api.requests.where((r) => r.path == '/access/public-url').length;

  testWidgets('depois do login vai buscar o endereço público ao servidor', (
    tester,
  ) async {
    await login(tester);
    expect(publicUrlRequests(), 1);
    expect(
      api.requests.firstWhere((r) => r.path == '/access/public-url').method,
      'GET',
    );
    expect(api.publicBaseUrl, 'https://cloud.exemplo.pt');
    expect(api.shareBaseUrl, 'https://cloud.exemplo.pt');
  });

  testWidgets('sem endereço público (null) os links usam o do servidor', (
    tester,
  ) async {
    publicUrl = (_) async => {'publicUrl': null};
    await login(tester);
    expect(publicUrlRequests(), 1);
    expect(api.publicBaseUrl, isNull);
    expect(api.shareBaseUrl, 'http://fake');
  });

  testWidgets('se o pedido falha, esquece um endereço antigo e continua', (
    tester,
  ) async {
    api.publicBaseUrl = 'https://antigo.exemplo.pt';
    publicUrl = (_) async => throw const ApiException(
      code: 'INTERNAL',
      message: 'erro',
      statusCode: 500,
    );
    await login(tester);
    expect(api.publicBaseUrl, isNull);
    expect(api.shareBaseUrl, 'http://fake');
    expect(find.text('Entrar'), findsNothing); // entrou na mesma
  });

  testWidgets(
    'ao abrir a app com a sessão guardada também vai buscar o endereço',
    (tester) async {
      tokens.token = 'guardado';
      usePortuguese(tester);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(api.requests.any((r) => r.path == '/auth/me'), isTrue);
      expect(publicUrlRequests(), 1);
      expect(api.shareBaseUrl, 'https://cloud.exemplo.pt');
    },
  );
}
