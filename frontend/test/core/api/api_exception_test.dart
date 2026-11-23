import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';

void main() {
  group('ApiException.fromJson', () {
    test('lê todos os campos do erro do servidor', () {
      final e = ApiException.fromJson({
        'error': {
          'code': 'NOT_FOUND',
          'message': 'Não existe',
          'requestId': 'req-1',
          'details': {'path': 'a'},
        },
      }, 404);
      expect(e.code, 'NOT_FOUND');
      expect(e.message, 'Não existe');
      expect(e.statusCode, 404);
      expect(e.requestId, 'req-1');
      expect(e.details, {'path': 'a'});
    });

    test('usa UNKNOWN_ERROR e mensagem genérica quando não há "error"', () {
      final e = ApiException.fromJson({}, 500);
      expect(e.code, 'UNKNOWN_ERROR');
      expect(e.message, 'Erro desconhecido');
      expect(e.statusCode, 500);
      expect(e.requestId, isNull);
      expect(e.details, isNull);
    });

    test('usa valores de recurso quando faltam code e message', () {
      final e = ApiException.fromJson({'error': <String, dynamic>{}}, null);
      expect(e.code, 'UNKNOWN_ERROR');
      expect(e.message, 'Erro desconhecido');
      expect(e.statusCode, isNull);
    });
  });

  test('network() tem código NETWORK_ERROR e não tem statusCode', () {
    final e = ApiException.network();
    expect(e.code, 'NETWORK_ERROR');
    expect(e.statusCode, isNull);
    expect(e.message, contains('servidor'));
  });

  group('getters', () {
    test('isUnauthenticated é true só para UNAUTHENTICATED', () {
      const yes = ApiException(code: 'UNAUTHENTICATED', message: '');
      const no = ApiException(code: 'FORBIDDEN', message: '');
      expect(yes.isUnauthenticated, isTrue);
      expect(no.isUnauthenticated, isFalse);
    });

    test('isRateLimited é true só para RATE_LIMITED', () {
      const yes = ApiException(code: 'RATE_LIMITED', message: '');
      const no = ApiException(code: 'X', message: '');
      expect(yes.isRateLimited, isTrue);
      expect(no.isRateLimited, isFalse);
    });
  });

  test('toString inclui código, estado e mensagem', () {
    const e = ApiException(code: 'X', message: 'falhou', statusCode: 400);
    expect(e.toString(), 'ApiException(X, 400): falhou');
  });
}
