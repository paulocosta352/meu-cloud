import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/network/network_repository.dart';
import 'package:meu_cloud/features/network/network_screen.dart';

import '../../helpers/fake_api_client.dart';

const _every = Duration(milliseconds: 100);

Map<String, dynamic> _sample(int second, num rx, num tx) => {
  'at': '2025-01-01T10:00:${second.toString().padLeft(2, '0')}.000Z',
  'rxPerSecond': rx,
  'txPerSecond': tx,
};

void main() {
  late FakeApiClient api;
  Map<String, dynamic> trafficResponse = {'available': true, 'samples': []};
  DateTime Function()? clock;

  setUp(() {
    api = FakeApiClient();
    trafficResponse = {'available': true, 'samples': []};
    clock = null;
    api.responder = (r) async {
      if (r.path == '/network/traffic') return trafficResponse;
      if (r.path == '/network/internet-test') {
        return {'downloadMbps': 95.5, 'uploadMbps': 20, 'latencyMs': 12};
      }
      return {};
    };
    api.bytesResponder = (_) async => Uint8List(10000000);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    // Tall screen: the whole list (both buttons and the errors) is visible.
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: NetworkScreen(
          network: NetworkRepository(api, clock: clock),
          refreshEvery: _every,
        ),
      ),
    );
    await tester.pump();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  int trafficCalls() =>
      api.requests.where((r) => r.path == '/network/traffic').length;

  FilledButton buttonOf(WidgetTester tester, int index) => tester.widget(
    find.ancestor(
      of: find.text('Testar').at(index),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    ),
  );

  group('tráfego', () {
    testWidgets(
      'mostra uma barra de progresso até chegar a primeira resposta',
      (tester) async {
        final completer = Completer<Map<String, dynamic>>();
        api.responder = (_) => completer.future;
        await pumpScreen(tester);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        completer.complete(trafficResponse);
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsNothing);
      },
    );

    testWidgets('servidor sem medição diz que não é possível', (tester) async {
      trafficResponse = {'available': false, 'samples': []};
      await pumpScreen(tester);
      expect(
        find.text('Não é possível medir o tráfego neste servidor.'),
        findsOneWidget,
      );
      expect(find.textContaining('A receber'), findsNothing);
    });

    testWidgets(
      'sem pontos ainda mostra "a começar a medir" e velocidades a zero',
      (tester) async {
        await pumpScreen(tester);
        expect(find.text('A começar a medir…'), findsOneWidget);
        expect(find.text('A receber 0 B/s'), findsOneWidget);
        expect(find.text('A enviar 0 B/s'), findsOneWidget);
      },
    );

    testWidgets('as legendas mostram as velocidades do ponto mais recente', (
      tester,
    ) async {
      trafficResponse = {
        'available': true,
        'samples': [_sample(1, 10, 10), _sample(2, 2048, 3 * 1024 * 1024)],
      };
      await pumpScreen(tester);
      expect(find.text('A receber 2,0 KB/s'), findsOneWidget);
      expect(find.text('A enviar 3,0 MB/s'), findsOneWidget);
      expect(find.text('A começar a medir…'), findsNothing);
    });

    testWidgets('desenha o gráfico quando há dados', (tester) async {
      trafficResponse = {
        'available': true,
        'samples': [_sample(1, 1, 2), _sample(2, 3, 4)],
      };
      await pumpScreen(tester);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('um erro do servidor aparece no lugar do gráfico', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Só para administradores',
        statusCode: 403,
      );
      await pumpScreen(tester);
      expect(find.text('Só para administradores'), findsOneWidget);
    });

    testWidgets(
      'volta a pedir o tráfego a cada intervalo e atualiza os valores',
      (tester) async {
        await pumpScreen(tester);
        expect(trafficCalls(), 1);
        trafficResponse = {
          'available': true,
          'samples': [_sample(1, 5 * 1024, 0)],
        };
        await tester.pump(_every);
        await tester.pump();
        expect(trafficCalls(), 2);
        expect(find.text('A receber 5,0 KB/s'), findsOneWidget);
        await tester.pump(_every);
        expect(trafficCalls(), 3);
      },
    );

    testWidgets('depois de uma falha, uma resposta boa limpa o erro', (
      tester,
    ) async {
      var fail = true;
      api.responder = (_) async {
        if (fail) {
          throw const ApiException(
            code: 'X',
            message: 'Sem ligação',
            statusCode: 500,
          );
        }
        return trafficResponse;
      };
      await pumpScreen(tester);
      expect(find.text('Sem ligação'), findsOneWidget);
      fail = false;
      await tester.pump(_every);
      await tester.pump();
      expect(find.text('Sem ligação'), findsNothing);
      expect(find.text('A começar a medir…'), findsOneWidget);
    });

    testWidgets('ao sair do ecrã deixa de pedir o tráfego', (tester) async {
      await pumpScreen(tester);
      await tester.pumpWidget(const SizedBox());
      final before = trafficCalls();
      await tester.pump(_every * 5);
      expect(trafficCalls(), before);
    });
  });

  group('teste entre a app e o servidor', () {
    testWidgets('mostra "a testar" e depois a descarga e o envio', (
      tester,
    ) async {
      // Download: 10 MB in 1 s = 80 Mbps. Upload: 10 MB in 2 s = 40 Mbps.
      final start = DateTime.utc(2025, 1, 1);
      final offsets = [0, 1, 1, 3];
      var i = 0;
      clock = () => start.add(Duration(seconds: offsets[i++ % offsets.length]));
      final completer = Completer<Uint8List>();
      api.bytesResponder = (_) => completer.future;
      await pumpScreen(tester);

      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      expect(find.text('A testar…'), findsOneWidget);

      completer.complete(Uint8List(10000000));
      await tester.pump();
      await tester.pump();
      expect(find.text('A testar…'), findsNothing);
      expect(find.text('Descarga 80.0 Mbps · Envio 40.0 Mbps'), findsOneWidget);
      expect(api.bytesRequests.single.path, '/network/speedtest/download');
      expect(
        api.requests.where((r) => r.path == '/network/speedtest/upload'),
        hasLength(1),
      );
    });

    testWidgets('durante o teste os dois botões ficam desativados', (
      tester,
    ) async {
      final completer = Completer<Uint8List>();
      api.bytesResponder = (_) => completer.future;
      await pumpScreen(tester);
      expect(buttonOf(tester, 0).onPressed, isNotNull);
      expect(buttonOf(tester, 1).onPressed, isNotNull);

      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      expect(buttonOf(tester, 0).onPressed, isNull);
      expect(buttonOf(tester, 1).onPressed, isNull);

      completer.complete(Uint8List(100));
      await tester.pump();
      await tester.pump();
      expect(buttonOf(tester, 0).onPressed, isNotNull);
      expect(buttonOf(tester, 1).onPressed, isNotNull);
    });

    testWidgets('se falhar mostra o erro e nenhum resultado', (tester) async {
      api.bytesResponder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Teste falhou',
        statusCode: 500,
      );
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      await tester.pump();
      expect(find.text('Teste falhou'), findsOneWidget);
      expect(find.textContaining('Descarga'), findsNothing);
      expect(find.text('A testar…'), findsNothing);
    });

    testWidgets('um novo teste limpa o erro anterior', (tester) async {
      var fail = true;
      api.bytesResponder = (_) async {
        if (fail) {
          throw const ApiException(
            code: 'X',
            message: 'Teste falhou',
            statusCode: 500,
          );
        }
        return Uint8List(1000);
      };
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      await tester.pump();
      expect(find.text('Teste falhou'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      expect(find.text('Teste falhou'), findsNothing);
      await tester.pump();
    });
  });

  group('teste da internet do servidor', () {
    testWidgets('mostra descarga, envio e latência', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(1));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Descarga 95.5 Mbps · Envio 20.0 Mbps · Latência 12 ms'),
        findsOneWidget,
      );
      expect(
        api.requests.where((r) => r.path == '/network/internet-test'),
        hasLength(1),
      );
    });

    testWidgets('enquanto demora mostra "a testar" e desativa os botões', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (r) => r.path == '/network/internet-test'
          ? completer.future
          : Future.value(trafficResponse);
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(1));
      await tester.pump();
      expect(find.text('A testar…'), findsOneWidget);
      expect(buttonOf(tester, 0).onPressed, isNull);
      expect(buttonOf(tester, 1).onPressed, isNull);
      completer.complete({'downloadMbps': 1, 'uploadMbps': 2});
      await tester.pump();
      await tester.pump();
      expect(find.text('Descarga 1.0 Mbps · Envio 2.0 Mbps'), findsOneWidget);
    });

    testWidgets('se o servidor não conseguir medir mostra o erro', (
      tester,
    ) async {
      api.responder = (r) async {
        if (r.path == '/network/internet-test') {
          throw const ApiException(
            code: 'INTERNET_TEST_FAILED',
            message: 'Não foi possível testar a internet',
            statusCode: 502,
          );
        }
        return trafficResponse;
      };
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(1));
      await tester.pump();
      await tester.pump();
      expect(find.text('Não foi possível testar a internet'), findsOneWidget);
      expect(find.textContaining('Descarga'), findsNothing);
    });

    testWidgets('os dois resultados ficam cada um na sua secção', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Testar').at(0));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Testar').at(1));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Descarga'), findsNWidgets(2));
      expect(find.textContaining('Latência 12 ms'), findsOneWidget);
    });
  });
}
