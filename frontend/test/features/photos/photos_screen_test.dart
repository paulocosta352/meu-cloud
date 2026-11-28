import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/file_thumbnail.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/media_viewer_screen.dart';
import 'package:meu_cloud/features/photos/photos_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/photos_json.dart';

const _poll = Duration(milliseconds: 50);

ApiException _error(String message) =>
    ApiException(code: 'X', message: message, statusCode: 500);

void main() {
  late FakeApiClient api;

  // Estado do servidor falso.
  late Map<String, dynamic> scanResponse;
  late Map<String, dynamic> statusResponse;
  late List<Map<String, dynamic>> items;
  late int total;
  late List<Map<String, dynamic>> places;

  setUp(() {
    api = FakeApiClient();
    scanResponse = photosStatusJson('done');
    statusResponse = photosStatusJson('done');
    items = [];
    total = 0;
    places = [];
    api.responder = (r) async {
      switch (r.path) {
        case '/photos/scan':
          return scanResponse;
        case '/photos/status':
          return statusResponse;
        case '/photos':
          final offset = int.parse(r.query!['offset'] as String);
          return {'items': items.skip(offset).toList(), 'total': total};
        case '/photos/places':
          return {'places': places};
      }
      return {};
    };
  });

  Future<void> pump(
    WidgetTester tester, {
    Space space = Space.personal,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotosScreen(
          files: FilesRepository(api),
          space: space,
          pollEvery: _poll,
          showMapTiles: false,
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  int count(String path) => api.requests.where((r) => r.path == path).length;

  group('arranque', () {
    testWidgets('arranca o scan do espaço pessoal', (tester) async {
      await pump(tester);
      final scan = api.requests.firstWhere((r) => r.path == '/photos/scan');
      expect(scan.method, 'POST');
      expect(scan.query, {'space': 'personal'});
      expect(find.text('Fotos'), findsOneWidget);
    });

    testWidgets('no espaço partilhado pede space=shared', (tester) async {
      await pump(tester, space: Space.shared);
      expect(api.requests, isNotEmpty);
      for (final r in api.requests) {
        expect(r.query?['space'], 'shared', reason: r.path);
      }
    });

    testWidgets('mostra um indicador enquanto espera pela primeira resposta', (
      tester,
    ) async {
      final gate = Completer<Map<String, dynamic>>();
      final inner = api.responder;
      api.responder = (r) => r.path == '/photos/scan' ? gate.future : inner(r);
      await pump(tester, settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      gate.complete(photosStatusJson('done'));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sem fotos mostra a mensagem de vazio', (tester) async {
      await pump(tester);
      expect(
        find.text('Ainda não há fotos nem vídeos neste espaço.'),
        findsOneWidget,
      );
    });

    testWidgets('enquanto procura mostra o aviso com as fotos vistas', (
      tester,
    ) async {
      scanResponse = photosStatusJson('scanning', scannedFiles: 12);
      statusResponse = photosStatusJson('scanning', scannedFiles: 12);
      await pump(tester, settle: false);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('A procurar fotos novas… (12 vistas)'), findsOneWidget);
      expect(find.text('A procurar fotos…'), findsOneWidget);
      // Termina o polling para não deixar timers pendentes.
      statusResponse = photosStatusJson('done');
      await tester.pump(_poll * 2);
      await tester.pumpAndSettle();
    });

    testWidgets('ao terminar o scan o aviso desaparece e a lista carrega', (
      tester,
    ) async {
      scanResponse = photosStatusJson('scanning');
      statusResponse = photosStatusJson('scanning');
      await pump(tester, settle: false);
      await tester.pump(_poll * 2);
      expect(find.textContaining('A procurar fotos novas'), findsOneWidget);

      statusResponse = photosStatusJson('done', indexed: 1);
      items = [photoJson('a.jpg')];
      total = 1;
      await tester.pump(_poll * 2);
      await tester.pumpAndSettle();
      expect(find.textContaining('A procurar fotos novas'), findsNothing);
      expect(find.text('Julho de 2019'), findsOneWidget);
    });

    testWidgets('o scan para de consultar o estado quando termina', (
      tester,
    ) async {
      scanResponse = photosStatusJson('scanning');
      statusResponse = photosStatusJson('done');
      await pump(tester, settle: false);
      await tester.pump(_poll * 2);
      await tester.pumpAndSettle();
      final n = count('/photos/status');
      expect(n, greaterThan(0));
      await tester.pump(_poll * 5);
      expect(count('/photos/status'), n);
    });
  });

  group('cronologia', () {
    testWidgets('agrupa por mês com o nome do mês e o ano', (tester) async {
      items = [
        photoJson('a.jpg', takenAt: '2020-03-15T12:00:00.000Z'),
        photoJson('b.jpg', takenAt: '2019-07-20T12:00:00.000Z'),
        photoJson('c.jpg', takenAt: '2019-07-10T12:00:00.000Z'),
      ];
      total = 3;
      await pump(tester);
      expect(find.text('Março de 2020'), findsOneWidget);
      expect(find.text('Julho de 2019'), findsOneWidget);
      expect(find.byType(FileThumbnail), findsNWidgets(3));
    });

    testWidgets('os meses aparecem pela ordem recebida (recente primeiro)', (
      tester,
    ) async {
      items = [
        photoJson('a.jpg', takenAt: '2020-03-15T12:00:00.000Z'),
        photoJson('b.jpg', takenAt: '2019-07-20T12:00:00.000Z'),
      ];
      total = 2;
      await pump(tester);
      final march = tester.getTopLeft(find.text('Março de 2020')).dy;
      final july = tester.getTopLeft(find.text('Julho de 2019')).dy;
      expect(march, lessThan(july));
    });

    testWidgets('um vídeo mostra o ícone de reprodução', (tester) async {
      items = [photoJson('v.mp4', kind: 'video')];
      total = 1;
      await pump(tester);
      expect(find.byIcon(Icons.play_circle), findsOneWidget);
    });

    testWidgets('uma foto não mostra o ícone de reprodução', (tester) async {
      items = [photoJson('a.jpg')];
      total = 1;
      await pump(tester);
      expect(find.byIcon(Icons.play_circle), findsNothing);
    });

    testWidgets('pede a primeira página com offset 0 e limit 200', (
      tester,
    ) async {
      items = [photoJson('a.jpg')];
      total = 1;
      await pump(tester);
      final r = api.requests.firstWhere((r) => r.path == '/photos');
      expect(r.query, {'space': 'personal', 'offset': '0', 'limit': '200'});
    });

    testWidgets('ao chegar ao fim carrega mais com o offset certo', (
      tester,
    ) async {
      items = [
        for (var i = 0; i < 60; i++) photoJson('f$i.jpg'),
        for (var i = 60; i < 70; i++)
          photoJson('f$i.jpg', takenAt: '2018-01-15T12:00:00.000Z'),
      ];
      total = 70;
      // O servidor falso devolve só 60 na primeira página.
      final inner = api.responder;
      api.responder = (r) async {
        if (r.path == '/photos') {
          final offset = int.parse(r.query!['offset'] as String);
          final page = offset == 0 ? items.take(60) : items.skip(offset);
          return {'items': page.toList(), 'total': total};
        }
        return inner(r);
      };
      // O círculo de "a carregar mais" gira sem parar: não dá para usar pumpAndSettle.
      await pump(tester, settle: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Janeiro de 2018'), findsNothing);
      expect(count('/photos'), 1);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
      await tester.pump(const Duration(milliseconds: 100));

      final pages = api.requests.where((r) => r.path == '/photos').toList();
      expect(pages.length, 2);
      expect(pages[1].query!['offset'], '60');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(find.text('Janeiro de 2018'), findsOneWidget);
      expect(count('/photos'), 2);
    });

    testWidgets('não pede mais páginas quando já tem tudo', (tester) async {
      items = [for (var i = 0; i < 60; i++) photoJson('f$i.jpg')];
      total = 60;
      await pump(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(count('/photos'), 1);
    });

    testWidgets('tocar numa foto abre o visualizador', (tester) async {
      items = [photoJson('a.jpg'), photoJson('b.jpg')];
      total = 2;
      await pump(tester);
      await tester.tap(find.byType(FileThumbnail).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(MediaViewerScreen), findsOneWidget);
      final viewer = tester.widget<MediaViewerScreen>(
        find.byType(MediaViewerScreen),
      );
      expect(viewer.initialIndex, 1);
      expect(viewer.entries.map((e) => e.path), ['a.jpg', 'b.jpg']);
    });
  });

  group('mapa', () {
    Future<void> openMap(WidgetTester tester) async {
      await tester.tap(find.text('Mapa'));
      await tester.pumpAndSettle();
    }

    void threePlaces() {
      places = [
        photoJson('a.jpg', lat: 38.717, lon: -9.133),
        photoJson('b.jpg', lat: 38.7171, lon: -9.1331),
        photoJson('c.jpg', lat: 41.15, lon: -8.61),
      ];
      items = places;
      total = 3;
    }

    testWidgets('sem locais mostra a explicação', (tester) async {
      items = [photoJson('a.jpg')];
      total = 1;
      await pump(tester);
      await openMap(tester);
      expect(find.textContaining('Nenhuma foto tem local'), findsOneWidget);
    });

    testWidgets('com locais mostra marcadores com o número de fotos', (
      tester,
    ) async {
      threePlaces();
      await pump(tester);
      await openMap(tester);
      expect(find.textContaining('Nenhuma foto tem local'), findsNothing);
      expect(find.byType(CircleAvatar), findsNWidgets(2));
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('tocar num marcador abre a folha com as fotos desse local', (
      tester,
    ) async {
      threePlaces();
      await pump(tester);
      await openMap(tester);
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(InkWell),
        ),
        findsNWidgets(2),
      );
    });

    testWidgets('tocar numa foto da folha abre o visualizador do grupo', (
      tester,
    ) async {
      threePlaces();
      await pump(tester);
      await openMap(tester);
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final viewer = tester.widget<MediaViewerScreen>(
        find.byType(MediaViewerScreen),
      );
      expect(viewer.entries.map((e) => e.path), ['a.jpg', 'b.jpg']);
    });
  });

  group('erros e atualizar', () {
    testWidgets('um erro ao arrancar o scan é mostrado', (tester) async {
      final inner = api.responder;
      api.responder = (r) async {
        if (r.path == '/photos/scan') throw _error('Servidor em baixo');
        return inner(r);
      };
      await pump(tester);
      expect(find.text('Servidor em baixo'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('um erro ao carregar as fotos é mostrado', (tester) async {
      final inner = api.responder;
      api.responder = (r) async {
        if (r.path == '/photos') throw _error('Falhou a lista');
        return inner(r);
      };
      await pump(tester);
      expect(find.text('Falhou a lista'), findsOneWidget);
    });

    testWidgets('um erro ao consultar o estado é mostrado e pára o polling', (
      tester,
    ) async {
      scanResponse = photosStatusJson('scanning');
      final inner = api.responder;
      api.responder = (r) async {
        if (r.path == '/photos/status') throw _error('Sem ligação');
        return inner(r);
      };
      await pump(tester, settle: false);
      await tester.pump(_poll * 2);
      await tester.pump();
      expect(find.text('Sem ligação'), findsOneWidget);
      final n = count('/photos/status');
      await tester.pump(_poll * 5);
      expect(count('/photos/status'), n);
    });

    testWidgets('Atualizar volta a fazer scan', (tester) async {
      await pump(tester);
      expect(count('/photos/scan'), 1);
      await tester.tap(find.byTooltip('Atualizar'));
      await tester.pumpAndSettle();
      expect(count('/photos/scan'), 2);
    });

    testWidgets('Atualizar está desativado enquanto procura', (tester) async {
      scanResponse = photosStatusJson('scanning');
      await pump(tester, settle: false);
      await tester.pump(const Duration(milliseconds: 10));
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(button.onPressed, isNull);
      // Fecha o ciclo de polling para o teste terminar sem timers pendentes.
      statusResponse = photosStatusJson('done');
      await tester.pump(_poll * 2);
      await tester.pumpAndSettle();
    });
  });
}
