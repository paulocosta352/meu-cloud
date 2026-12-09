import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

const _userJson = {'id': 1, 'username': 'paulo', 'role': 'admin'};

void main() {
  late FakeApiClient api;
  late FakeTokenStorage tokens;
  late AuthRepository repo;

  setUp(() {
    api = FakeApiClient();
    tokens = FakeTokenStorage();
    repo = AuthRepository(api, tokens);
  });

  group('User', () {
    test('fromJson lê id, username e role', () {
      final u = User.fromJson(_userJson);
      expect(u.id, 1);
      expect(u.username, 'paulo');
      expect(u.role, 'admin');
    });

    test('isAdmin só é true para role admin', () {
      expect(User.fromJson(_userJson).isAdmin, isTrue);
      final normal = User.fromJson({'id': 2, 'username': 'a', 'role': 'user'});
      expect(normal.isAdmin, isFalse);
    });
  });

  group('login', () {
    test('envia POST /auth/login com username e password', () async {
      api.responder = (_) async => {'token': 'tk', 'user': _userJson};
      await repo.login('paulo', 'segredo');
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/auth/login');
      expect(r.data, {'username': 'paulo', 'password': 'segredo'});
    });

    test(
      'guarda o token, define-o no cliente e devolve o utilizador',
      () async {
        api.responder = (_) async => {'token': 'tk', 'user': _userJson};
        final user = await repo.login('paulo', 'segredo');
        expect(user.username, 'paulo');
        expect(tokens.token, 'tk');
        expect(api.currentToken, 'tk');
      },
    );

    test('propaga ApiException e não guarda token', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'INVALID_CREDENTIALS',
        message: 'Credenciais inválidas',
      );
      await expectLater(repo.login('a', 'b'), throwsA(isA<ApiException>()));
      expect(tokens.token, isNull);
      expect(api.currentToken, isNull);
    });
  });

  group('register', () {
    test(
      'envia POST /auth/register com convite, username, email e password',
      () async {
        api.responder = (_) async => {'token': 'tk2', 'user': _userJson};
        await repo.register('INV1', 'paulo', 'paulo@exemplo.pt', 'segredo');
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/auth/register');
        expect(r.data, {
          'inviteCode': 'INV1',
          'username': 'paulo',
          'email': 'paulo@exemplo.pt',
          'password': 'segredo',
          'acceptTerms': true,
        });
      },
    );

    test('inicia sessão com o token devolvido', () async {
      api.responder = (_) async => {'token': 'tk2', 'user': _userJson};
      final user = await repo.register(
        'INV1',
        'paulo',
        'paulo@exemplo.pt',
        'segredo',
      );
      expect(user.id, 1);
      expect(tokens.token, 'tk2');
      expect(api.currentToken, 'tk2');
    });

    test('propaga ApiException com convite inválido', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'INVALID_INVITE', message: 'x');
      await expectLater(
        repo.register('mau', 'a', 'a@b.pt', 'b'),
        throwsA(isA<ApiException>()),
      );
      expect(tokens.token, isNull);
    });
  });

  group('requestPasswordReset', () {
    test('envia POST /auth/forgot-password com o login', () async {
      await repo.requestPasswordReset('paulo@exemplo.pt');
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/auth/forgot-password');
      expect(r.data, {'login': 'paulo@exemplo.pt'});
    });

    test('não inicia sessão', () async {
      api.responder = (_) async => {'message': 'ok'};
      await repo.requestPasswordReset('paulo');
      expect(tokens.token, isNull);
      expect(api.currentToken, isNull);
    });

    test('propaga ApiException', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'RATE_LIMITED', message: 'x');
      await expectLater(
        repo.requestPasswordReset('paulo'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('resetPassword', () {
    test(
      'envia POST /auth/reset-password com login, código e password',
      () async {
        api.responder = (_) async => {'token': 'tk3', 'user': _userJson};
        await repo.resetPassword(
          login: 'paulo',
          code: '123456',
          newPassword: 'nova-password',
        );
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/auth/reset-password');
        expect(r.data, {
          'login': 'paulo',
          'code': '123456',
          'newPassword': 'nova-password',
        });
      },
    );

    test('inicia sessão com o token devolvido', () async {
      api.responder = (_) async => {'token': 'tk3', 'user': _userJson};
      final user = await repo.resetPassword(
        login: 'paulo',
        code: '123456',
        newPassword: 'nova-password',
      );
      expect(user.username, 'paulo');
      expect(tokens.token, 'tk3');
      expect(api.currentToken, 'tk3');
    });

    test(
      'com código inválido propaga ApiException e não guarda token',
      () async {
        api.responder = (_) async => throw const ApiException(
          code: 'RESET_CODE_INVALID',
          message: 'Código inválido',
        );
        await expectLater(
          repo.resetPassword(login: 'paulo', code: '000000', newPassword: 'x'),
          throwsA(isA<ApiException>()),
        );
        expect(tokens.token, isNull);
        expect(api.currentToken, isNull);
      },
    );
  });

  group('restoreSession', () {
    test('devolve null sem fazer pedidos quando não há token', () async {
      expect(await repo.restoreSession(), isNull);
      expect(api.requests, isEmpty);
    });

    test('com token válido chama /auth/me e devolve o utilizador', () async {
      tokens.token = 'guardado';
      api.responder = (_) async => {'user': _userJson};
      final user = await repo.restoreSession();
      expect(user?.username, 'paulo');
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/auth/me');
      expect(api.currentToken, 'guardado');
      expect(tokens.token, 'guardado');
    });

    test('com token inválido faz logout e devolve null', () async {
      tokens.token = 'expirado';
      api.responder = (_) async => throw const ApiException(
        code: 'UNAUTHENTICATED',
        message: 'x',
        statusCode: 401,
      );
      expect(await repo.restoreSession(), isNull);
      expect(tokens.token, isNull);
      expect(tokens.clearCalls, 1);
      expect(api.currentToken, isNull);
    });

    test('com erro de rede também limpa a sessão e devolve null', () async {
      tokens.token = 'tk';
      api.responder = (_) async => throw ApiException.network();
      expect(await repo.restoreSession(), isNull);
      expect(tokens.token, isNull);
    });
  });

  test('logout limpa o token do cliente e do armazenamento', () async {
    tokens.token = 'tk';
    api.token = 'tk';
    await repo.logout();
    expect(api.currentToken, isNull);
    expect(tokens.token, isNull);
    expect(tokens.clearCalls, 1);
  });
}
