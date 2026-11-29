import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/access/access_repository.dart';
import 'package:meu_cloud/features/access/access_screen.dart';

import '../../helpers/access_json.dart';
import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;
  late Map<String, dynamic> current;

  /// Pedidos feitos desde o início do teste (método + caminho).
  List<RecordedRequest> sent(String method, [String? path]) => api.requests
      .where((r) => r.method == method && (path == null || r.path == path))
      .toList();

  setUp(() {
    api = FakeApiClient();
    current = accessJson();
    api.responder = (_) async => current;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AccessScreen(
          access: AccessRepository(api),
          pollEvery: const Duration(milliseconds: 50),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Fecha o ecrã para o temporizador de polling não ficar pendente.
  Future<void> closeScreen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
  }

  Finder switchOf(String title) => find.widgetWithText(SwitchListTile, title);

  group('carregamento', () {
    testWidgets('mostra um indicador enquanto espera pelo estado', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await pumpScreen(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete(accessJson());
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Acesso de fora de casa'), findsOneWidget);
    });

    testWidgets('pede o estado a GET /admin/access', (tester) async {
      await pumpScreen(tester);
      expect(sent('GET').single.path, '/admin/access');
    });

    testWidgets('se o primeiro pedido falha mostra o erro do servidor', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      await pumpScreen(tester);
      expect(find.text('Sem permissão'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('o botão atualizar volta a pedir o estado', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Atualizar'));
      await tester.pump();
      expect(sent('GET'), hasLength(2));
    });
  });

  group('resumo do HTTPS', () {
    testWidgets('sem HTTPS diz que está desligado', (tester) async {
      await pumpScreen(tester);
      expect(
        find.text('HTTPS desligado: liga a Tailscale ou um domínio abaixo'),
        findsOneWidget,
      );
      expect(find.text('Endereço dos links públicos'), findsNothing);
    });

    testWidgets('a escutar mostra a porta', (tester) async {
      current = accessJson(listening: true, httpsPort: 8443);
      await pumpScreen(tester);
      expect(find.text('HTTPS ligado (porta 8443)'), findsOneWidget);
    });

    testWidgets('mostra o erro de não conseguir abrir a porta', (tester) async {
      current = accessJson(httpsError: 'EADDRINUSE');
      await pumpScreen(tester);
      expect(
        find.text('Não foi possível abrir a porta: EADDRINUSE'),
        findsOneWidget,
      );
    });

    testWidgets('mostra o endereço público e copia-o', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      current = accessJson(publicUrl: 'https://cloud.exemplo.pt');
      await pumpScreen(tester);
      expect(find.text('Endereço dos links públicos'), findsOneWidget);
      expect(find.text('https://cloud.exemplo.pt'), findsOneWidget);
      await tester.tap(find.byTooltip('Copiar'));
      await tester.pump();
      expect(copied, 'https://cloud.exemplo.pt');
    });
  });

  group('Tailscale', () {
    testWidgets('não instalada: explica e não mostra instruções do HTTPS', (
      tester,
    ) async {
      current = accessJson(
        installed: false,
        backendState: null,
        hostname: null,
        httpsEnabled: false,
      );
      await pumpScreen(tester);
      expect(
        find.textContaining('A Tailscale não está instalada neste servidor'),
        findsOneWidget,
      );
      expect(find.textContaining('HTTPS Certificates'), findsNothing);
    });

    testWidgets('instalada mas desligada: pede para a abrir', (tester) async {
      current = accessJson(backendState: 'Stopped', httpsEnabled: false);
      await pumpScreen(tester);
      expect(find.textContaining('instalada mas desligada'), findsOneWidget);
    });

    testWidgets('ligada sem HTTPS: mostra as instruções para o ligar', (
      tester,
    ) async {
      current = accessJson(httpsEnabled: false);
      await pumpScreen(tester);
      expect(
        find.textContaining('certificados HTTPS estão desligados'),
        findsOneWidget,
      );
      expect(find.textContaining('login.tailscale.com'), findsOneWidget);
    });

    testWidgets('pronta: mostra o endereço da máquina e sem instruções', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.text('Pronta: https://srv.tail1234.ts.net'), findsOneWidget);
      expect(find.textContaining('login.tailscale.com'), findsNothing);
    });

    testWidgets('ligar o interruptor faz PUT enabled=true', (tester) async {
      await pumpScreen(tester);
      expect(tester.widget<SwitchListTile>(switchOf('Tailscale')).value, false);
      current = accessJson(tailscaleEnabled: true, tailscaleState: 'ok');
      await tester.tap(switchOf('Tailscale'));
      await tester.pump();
      await tester.pump();
      final r = sent('PUT').single;
      expect(r.path, '/admin/access/tailscale');
      expect(r.data, {'enabled': true});
      expect(tester.widget<SwitchListTile>(switchOf('Tailscale')).value, true);
    });

    testWidgets('desligar o interruptor faz PUT enabled=false', (tester) async {
      current = accessJson(tailscaleEnabled: true, tailscaleState: 'ok');
      await pumpScreen(tester);
      current = accessJson();
      await tester.tap(switchOf('Tailscale'));
      await tester.pump();
      await tester.pump();
      expect(sent('PUT').single.data, {'enabled': false});
      expect(tester.widget<SwitchListTile>(switchOf('Tailscale')).value, false);
    });

    testWidgets('certificado válido: mostra a data de validade', (
      tester,
    ) async {
      current = accessJson(
        tailscaleEnabled: true,
        tailscaleState: 'ok',
        tailscaleValidTo: '2026-03-04T12:00:00.000Z',
      );
      await pumpScreen(tester);
      expect(
        find.text('Certificado válido até 04/03/2026 (renova-se sozinho)'),
        findsOneWidget,
      );
    });

    testWidgets('sem a Tailscale ligada não mostra o estado do certificado', (
      tester,
    ) async {
      current = accessJson(tailscaleValidTo: '2026-03-04T12:00:00.000Z');
      await pumpScreen(tester);
      expect(find.textContaining('Certificado válido até'), findsNothing);
    });

    testWidgets('erro ao pedir o certificado: mostra a mensagem', (
      tester,
    ) async {
      current = accessJson(
        tailscaleEnabled: true,
        tailscaleState: 'error',
        tailscaleError: 'limite de pedidos',
      );
      await pumpScreen(tester);
      expect(
        find.text('Não foi possível obter o certificado: limite de pedidos'),
        findsOneWidget,
      );
    });

    testWidgets(
      'um erro do servidor ao ligar fica visível e o estado mantém-se',
      (tester) async {
        await pumpScreen(tester);
        api.responder = (_) async => throw const ApiException(
          code: 'X',
          message: 'Falhou ao ligar',
          statusCode: 500,
        );
        await tester.tap(switchOf('Tailscale'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Falhou ao ligar'), findsOneWidget);
        expect(
          tester.widget<SwitchListTile>(switchOf('Tailscale')).value,
          false,
        );
      },
    );

    testWidgets(
      'a pedir: mostra o progresso, bloqueia o interruptor e pergunta até acabar',
      (tester) async {
        current = accessJson(tailscaleEnabled: true, tailscaleState: 'working');
        await pumpScreen(tester);
        expect(find.text('A pedir o certificado…'), findsOneWidget);
        expect(
          tester.widget<SwitchListTile>(switchOf('Tailscale')).onChanged,
          isNull,
        );
        final before = sent('GET').length;

        // Passado um intervalo de polling, ainda a pedir: pergunta outra vez.
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump();
        expect(sent('GET').length, greaterThan(before));
        expect(find.text('A pedir o certificado…'), findsOneWidget);

        // O servidor acaba: o ecrã mostra o resultado e para de perguntar.
        current = accessJson(
          tailscaleEnabled: true,
          tailscaleState: 'ok',
          tailscaleValidTo: '2026-03-04T12:00:00.000Z',
        );
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump();
        expect(find.text('A pedir o certificado…'), findsNothing);
        expect(find.textContaining('Certificado válido até'), findsOneWidget);
        expect(
          tester.widget<SwitchListTile>(switchOf('Tailscale')).onChanged,
          isNotNull,
        );
        final after = sent('GET').length;
        await tester.pump(const Duration(milliseconds: 300));
        expect(sent('GET').length, after);
        await closeScreen(tester);
      },
    );

    testWidgets('a pedir e depois erro: mostra o erro e para de perguntar', (
      tester,
    ) async {
      current = accessJson(tailscaleEnabled: true, tailscaleState: 'working');
      await pumpScreen(tester);
      current = accessJson(
        tailscaleEnabled: true,
        tailscaleState: 'error',
        tailscaleError: 'sem HTTPS',
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(find.textContaining('sem HTTPS'), findsOneWidget);
      final after = sent('GET').length;
      await tester.pump(const Duration(milliseconds: 300));
      expect(sent('GET').length, after);
      await closeScreen(tester);
    });

    testWidgets('fechar o ecrã a meio do polling não deixa pedidos pendentes', (
      tester,
    ) async {
      current = accessJson(tailscaleEnabled: true, tailscaleState: 'working');
      await pumpScreen(tester);
      await closeScreen(tester);
      final after = sent('GET').length;
      await tester.pump(const Duration(milliseconds: 300));
      expect(sent('GET').length, after);
    });
  });

  group('domínio público: formulário', () {
    Finder field(String label) => find.widgetWithText(TextField, label);

    testWidgets('sem domínio mostra o formulário vazio e os passos', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(field('Domínio'), findsOneWidget);
      expect(field('Email'), findsOneWidget);
      expect(find.text('Guardar e obter certificado'), findsOneWidget);
      expect(find.textContaining('registo A'), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
              switchOf('Só links públicos e pedidos de ficheiros'),
            )
            .value,
        true,
      );
      expect(find.text('Remover domínio'), findsNothing);
    });

    testWidgets('os campos vazios dão erro e não fazem pedido', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      expect(find.text('Escreve o domínio e o email.'), findsOneWidget);
      expect(sent('PUT'), isEmpty);
    });

    testWidgets('só com o domínio também dá erro', (tester) async {
      await pumpScreen(tester);
      await tester.enterText(field('Domínio'), 'cloud.exemplo.pt');
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      expect(find.text('Escreve o domínio e o email.'), findsOneWidget);
      expect(sent('PUT'), isEmpty);
    });

    testWidgets('só com o email também dá erro', (tester) async {
      await pumpScreen(tester);
      await tester.enterText(field('Email'), 'a@exemplo.pt');
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      expect(find.text('Escreve o domínio e o email.'), findsOneWidget);
      expect(sent('PUT'), isEmpty);
    });

    testWidgets('espaços não contam como texto', (tester) async {
      await pumpScreen(tester);
      await tester.enterText(field('Domínio'), '   ');
      await tester.enterText(field('Email'), '   ');
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      expect(find.text('Escreve o domínio e o email.'), findsOneWidget);
      expect(sent('PUT'), isEmpty);
    });

    testWidgets('guardar envia o domínio e o email sem espaços', (
      tester,
    ) async {
      await pumpScreen(tester);
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        email: 'a@exemplo.pt',
        domainState: 'working',
      );
      await tester.enterText(field('Domínio'), ' cloud.exemplo.pt ');
      await tester.enterText(field('Email'), ' a@exemplo.pt ');
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      await tester.pump();
      final r = sent('PUT').single;
      expect(r.path, '/admin/access/domain');
      expect(r.data, {
        'domain': 'cloud.exemplo.pt',
        'email': 'a@exemplo.pt',
        'publicOnly': true,
      });
      // Passa ao cartão do domínio configurado.
      expect(find.text('cloud.exemplo.pt'), findsOneWidget);
      expect(find.text('Guardar e obter certificado'), findsNothing);
      await closeScreen(tester);
    });

    testWidgets('o interruptor "só públicos" do formulário vai no pedido', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(switchOf('Só links públicos e pedidos de ficheiros'));
      await tester.pump();
      current = accessJson(domain: 'cloud.exemplo.pt', domainPublicOnly: false);
      await tester.enterText(field('Domínio'), 'cloud.exemplo.pt');
      await tester.enterText(field('Email'), 'a@exemplo.pt');
      await tester.tap(find.text('Guardar e obter certificado'));
      await tester.pump();
      await tester.pump();
      expect((sent('PUT').single.data as Map)['publicOnly'], false);
    });

    testWidgets(
      'erro do servidor (domínio inválido) aparece e mantém o formulário',
      (tester) async {
        await pumpScreen(tester);
        api.responder = (_) async => throw const ApiException(
          code: 'ACCESS_DOMAIN_INVALID',
          message: 'Domínio inválido',
          statusCode: 400,
        );
        await tester.enterText(field('Domínio'), 'abc');
        await tester.enterText(field('Email'), 'a@exemplo.pt');
        await tester.tap(find.text('Guardar e obter certificado'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Domínio inválido'), findsOneWidget);
        expect(field('Domínio'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'abc'), findsOneWidget);
      },
    );

    testWidgets(
      'o erro de validação desaparece depois de um pedido bem sucedido',
      (tester) async {
        await pumpScreen(tester);
        await tester.tap(find.text('Guardar e obter certificado'));
        await tester.pump();
        expect(find.text('Escreve o domínio e o email.'), findsOneWidget);
        current = accessJson(domain: 'cloud.exemplo.pt', email: 'a@exemplo.pt');
        await tester.enterText(field('Domínio'), 'cloud.exemplo.pt');
        await tester.enterText(field('Email'), 'a@exemplo.pt');
        await tester.tap(find.text('Guardar e obter certificado'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Escreve o domínio e o email.'), findsNothing);
      },
    );
  });

  group('domínio público: configurado', () {
    setUp(() {
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        email: 'a@exemplo.pt',
        domainState: 'ok',
        domainValidTo: '2026-04-05T12:00:00.000Z',
        resolvesTo: ['1.2.3.4'],
        port80Listening: true,
      );
    });

    testWidgets('mostra o domínio, para onde aponta e a validade', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.text('cloud.exemplo.pt'), findsOneWidget);
      expect(find.text('Aponta para 1.2.3.4'), findsOneWidget);
      expect(
        find.text('Certificado válido até 05/04/2026 (renova-se sozinho)'),
        findsOneWidget,
      );
      expect(find.text('Guardar e obter certificado'), findsNothing);
    });

    testWidgets('vários IPs aparecem separados por vírgula', (tester) async {
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        resolvesTo: ['1.2.3.4', '5.6.7.8'],
      );
      await pumpScreen(tester);
      expect(find.text('Aponta para 1.2.3.4, 5.6.7.8'), findsOneWidget);
    });

    testWidgets('sem DNS avisa que não aponta para nenhum IP', (tester) async {
      current = accessJson(domain: 'cloud.exemplo.pt', resolvesTo: []);
      await pumpScreen(tester);
      expect(
        find.text('O domínio ainda não aponta para nenhum IP.'),
        findsOneWidget,
      );
    });

    testWidgets('erro da porta 80 aparece quando ela não abriu', (
      tester,
    ) async {
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        domainState: 'error',
        domainError: 'porta 80 ocupada',
        port80Error: 'EACCES',
      );
      await pumpScreen(tester);
      expect(
        find.text(
          'A porta 80 não abriu (precisa dela para o certificado): EACCES',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Não foi possível obter o certificado: porta 80 ocupada'),
        findsOneWidget,
      );
    });

    testWidgets('sem erro da porta 80 não mostra o aviso', (tester) async {
      await pumpScreen(tester);
      expect(find.textContaining('A porta 80 não abriu'), findsNothing);
    });

    testWidgets(
      'com a porta 80 a escutar não mostra o aviso mesmo com erro antigo',
      (tester) async {
        current = accessJson(
          domain: 'cloud.exemplo.pt',
          port80Listening: true,
          port80Error: 'EACCES',
        );
        await pumpScreen(tester);
        expect(find.textContaining('A porta 80 não abriu'), findsNothing);
      },
    );

    testWidgets('o interruptor "só públicos" faz PATCH', (tester) async {
      await pumpScreen(tester);
      current = accessJson(domain: 'cloud.exemplo.pt', domainPublicOnly: false);
      await tester.tap(switchOf('Só links públicos e pedidos de ficheiros'));
      await tester.pump();
      await tester.pump();
      final r = sent('PATCH').single;
      expect(r.path, '/admin/access');
      expect(r.data, {'domainPublicOnly': false});
      expect(
        tester
            .widget<SwitchListTile>(
              switchOf('Só links públicos e pedidos de ficheiros'),
            )
            .value,
        false,
      );
    });

    testWidgets('tentar outra vez volta a enviar o domínio e o email', (
      tester,
    ) async {
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        email: 'a@exemplo.pt',
        domainPublicOnly: false,
        domainState: 'error',
        domainError: 'falhou',
      );
      await pumpScreen(tester);
      await tester.tap(find.text('Tentar outra vez'));
      await tester.pump();
      await tester.pump();
      final r = sent('PUT').single;
      expect(r.path, '/admin/access/domain');
      expect(r.data, {
        'domain': 'cloud.exemplo.pt',
        'email': 'a@exemplo.pt',
        'publicOnly': false,
      });
    });

    testWidgets(
      'tentar outra vez fica desativado enquanto pede o certificado',
      (tester) async {
        current = accessJson(
          domain: 'cloud.exemplo.pt',
          email: 'a@exemplo.pt',
          domainState: 'working',
        );
        await pumpScreen(tester);
        expect(find.text('A pedir o certificado…'), findsOneWidget);
        final button = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Tentar outra vez'),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(button.onPressed, isNull);
        await closeScreen(tester);
      },
    );

    testWidgets('o domínio a pedir faz polling até ficar pronto', (
      tester,
    ) async {
      current = accessJson(domain: 'cloud.exemplo.pt', domainState: 'working');
      await pumpScreen(tester);
      current = accessJson(
        domain: 'cloud.exemplo.pt',
        domainState: 'ok',
        domainValidTo: '2026-04-05T12:00:00.000Z',
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(find.text('A pedir o certificado…'), findsNothing);
      expect(find.textContaining('Certificado válido até'), findsOneWidget);
      await closeScreen(tester);
    });

    group('remover', () {
      Finder dialogButton() => find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remover domínio'),
      );

      testWidgets('pede confirmação antes de remover', (tester) async {
        await pumpScreen(tester);
        await tester.tap(find.text('Remover domínio'));
        await tester.pumpAndSettle();
        expect(find.text('Remover o domínio público?'), findsOneWidget);
        expect(sent('DELETE'), isEmpty);
      });

      testWidgets('cancelar não remove nada', (tester) async {
        await pumpScreen(tester);
        await tester.tap(find.text('Remover domínio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(sent('DELETE'), isEmpty);
        expect(find.text('cloud.exemplo.pt'), findsOneWidget);
      });

      testWidgets('confirmar faz DELETE e volta ao formulário', (tester) async {
        await pumpScreen(tester);
        await tester.tap(find.text('Remover domínio'));
        await tester.pumpAndSettle();
        current = accessJson();
        await tester.tap(dialogButton());
        await tester.pumpAndSettle();
        expect(sent('DELETE').single.path, '/admin/access/domain');
        expect(find.text('Guardar e obter certificado'), findsOneWidget);
        expect(find.text('Remover o domínio público?'), findsNothing);
      });
    });
  });
}
