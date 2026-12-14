import 'dart:async';
import 'dart:io';
import 'dart:ui' show ErrorCallback;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/core/errors/friendly_error.dart';
import 'package:meu_cloud/l10n/l10n.dart';

void main() {
  late DebugPrintCallback originalDebugPrint;
  late List<String> logged;

  setUp(() {
    originalDebugPrint = debugPrint;
    logged = [];
    debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
  });
  tearDown(() => debugPrint = originalDebugPrint);

  group('friendlyError', () {
    test('devolve a mensagem de uma ApiException', () {
      const error = ApiException(
        code: 'NOT_FOUND',
        message: 'Ficheiro não encontrado.',
        statusCode: 404,
      );
      expect(friendlyError(error), 'Ficheiro não encontrado.');
    });

    test('uma String passa tal e qual', () {
      expect(friendlyError('Já é uma frase.'), 'Já é uma frase.');
    });

    test('erro de rede mostra a frase genérica, sem detalhe técnico', () {
      final message = friendlyError(
        const SocketException('Connection refused'),
      );
      expect(message, strings.errorUnexpected);
      expect(message, isNot(contains('Connection refused')));
    });

    test('timeout mostra a frase genérica', () {
      expect(
        friendlyError(TimeoutException('demorou', const Duration(seconds: 5))),
        strings.errorUnexpected,
      );
    });

    test('erro genérico mostra a frase genérica e regista o detalhe', () {
      expect(friendlyError(StateError('boom')), strings.errorUnexpected);
      expect(logged.join(), contains('boom'));
    });

    test('regista também o stack trace quando é dado', () {
      friendlyError(Exception('x'), StackTrace.fromString('STACK-AQUI'));
      expect(logged.join(), contains('STACK-AQUI'));
    });

    test('ApiException e String não são registadas como erro inesperado', () {
      friendlyError(const ApiException(code: 'X', message: 'm'));
      friendlyError('frase');
      expect(logged, isEmpty);
    });
  });

  group('installErrorHandlers', () {
    late FlutterExceptionHandler? originalFlutter;
    late ErrorCallback? originalPlatform;
    late ErrorWidgetBuilder originalBuilder;

    setUp(() {
      originalFlutter = FlutterError.onError;
      originalPlatform = PlatformDispatcher.instance.onError;
      originalBuilder = ErrorWidget.builder;
    });
    tearDown(() {
      FlutterError.onError = originalFlutter;
      PlatformDispatcher.instance.onError = originalPlatform;
      ErrorWidget.builder = originalBuilder;
    });

    test('regista um handler que trata os erros assíncronos como tratados', () {
      installErrorHandlers();
      final handler = PlatformDispatcher.instance.onError;
      expect(handler, isNotNull);
      expect(handler!(StateError('sem dono'), StackTrace.current), isTrue);
      expect(logged.join(), contains('sem dono'));
    });

    test('em modo debug mantém o ErrorWidget original', () {
      installErrorHandlers();
      expect(ErrorWidget.builder, same(originalBuilder));
    });
  });
}
