import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/legal/legal.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

void main() {
  late FakeApiClient api;
  late FakeTokenStorage tokens;
  late AuthRepository repo;

  setUp(() {
    api = FakeApiClient()..currentToken = 'velho';
    tokens = FakeTokenStorage('velho');
    repo = AuthRepository(api, tokens);
  });

  group('logoutOthers', () {
    test('envia POST /auth/logout-others', () async {
      api.responder = (_) async => {'token': 'novo'};
      await repo.logoutOthers();
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/auth/logout-others');
    });

    test('guarda o token novo no cliente e no armazenamento', () async {
      api.responder = (_) async => {'token': 'novo'};
      await repo.logoutOthers();
      expect(api.currentToken, 'novo');
      expect(tokens.token, 'novo');
    });

    test('se o servidor falha, mantém o token atual', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'X', message: 'erro');
      await expectLater(repo.logoutOthers(), throwsA(isA<ApiException>()));
      expect(api.currentToken, 'velho');
      expect(tokens.token, 'velho');
    });
  });

  group('acceptLegal', () {
    test('envia POST /auth/accept-legal e devolve o utilizador', () async {
      api.responder = (_) async => {
        'user': {
          'id': 3,
          'username': 'rui',
          'role': 'user',
          'legalAccepted': true,
        },
      };
      final user = await repo.acceptLegal();
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/auth/accept-legal');
      expect(user.username, 'rui');
      expect(user.legalAccepted, isTrue);
    });

    test('propaga o erro da API', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'X', message: 'erro');
      expect(repo.acceptLegal(), throwsA(isA<ApiException>()));
    });
  });

  group('legalText', () {
    test('pede o documento na língua indicada', () async {
      api.responder = (_) async => {'text': 'olá'};
      expect(await repo.legalText(LegalDoc.license, 'pt'), 'olá');
      expect(api.requests.single.path, '/legal/license');
      expect(api.requests.single.query, {'lang': 'pt'});
    });
  });

  group('User.legalAccepted', () {
    test('servidores antigos sem o campo contam como aceite', () {
      final u = User.fromJson({'id': 1, 'username': 'a', 'role': 'user'});
      expect(u.legalAccepted, isTrue);
    });

    test('lê false quando ainda não aceitou', () {
      final u = User.fromJson({
        'id': 1,
        'username': 'a',
        'role': 'user',
        'legalAccepted': false,
      });
      expect(u.legalAccepted, isFalse);
    });
  });
}
