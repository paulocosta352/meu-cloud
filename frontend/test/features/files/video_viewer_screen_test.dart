import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/files/video_viewer_screen.dart';
import 'package:video_player/video_player.dart';

/// Controlador falso: não usa o plugin nativo.
class FakeVideoController extends VideoPlayerController {
  FakeVideoController() : super.networkUrl(Uri.parse('http://fake/v.mp4'));

  // Criado só quando usado, dentro da zona do teste (fake async); se fosse
  // criado no setUp, a conclusão não seria vista pelos pump().
  late final initCompleter = Completer<void>();
  int plays = 0;
  int pauses = 0;
  bool disposed = false;

  @override
  Future<void> initialize() async {
    await initCompleter.future;
    value = value.copyWith(
      isInitialized: true,
      duration: const Duration(seconds: 75),
      size: const Size(16, 9),
    );
  }

  @override
  Future<void> play() async {
    plays++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauses++;
    value = value.copyWith(isPlaying: false);
  }

  void setPosition(Duration p) => value = value.copyWith(position: p);

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

void main() {
  late FakeVideoController controller;
  Uri? gotUrl;
  Map<String, String>? gotHeaders;
  final url = Uri.parse(
    'http://srv/api/v1/files/view?space=personal&path=v.mp4',
  );
  const headers = {'Authorization': 'Bearer tok'};

  setUp(() {
    controller = FakeVideoController();
    gotUrl = null;
    gotHeaders = null;
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: VideoViewerScreen(
        title: 'v.mp4',
        url: url,
        headers: headers,
        controllerFactory: (u, h) {
          gotUrl = u;
          gotHeaders = h;
          return controller;
        },
      ),
    ),
  );

  Future<void> ready(WidgetTester tester) async {
    await pump(tester);
    controller.initCompleter.complete();
    // Não usar pumpAndSettle: a barra de progresso pode animar sem parar.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// Com o controlador falso o VideoPlayer desenha um Container vazio, que não
  /// recebe toques; por isso chama-se diretamente o onTap do GestureDetector
  /// que envolve o vídeo (na app real a textura do vídeo recebe o toque).
  void tapVideo(WidgetTester tester) {
    final detector = tester.widget<GestureDetector>(
      find
          .ancestor(
            of: find.byType(VideoPlayer),
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    detector.onTap!();
  }

  group('formatDuration', () {
    test('0 segundos dá 0:00', () {
      expect(formatDuration(Duration.zero), '0:00');
    });
    test('75 segundos dá 1:15', () {
      expect(formatDuration(const Duration(seconds: 75)), '1:15');
    });
    test('3725 segundos dá 1:02:05', () {
      expect(formatDuration(const Duration(seconds: 3725)), '1:02:05');
    });
    test('59 segundos dá 0:59', () {
      expect(formatDuration(const Duration(seconds: 59)), '0:59');
    });
    test('uma hora exata dá 1:00:00', () {
      expect(formatDuration(const Duration(hours: 1)), '1:00:00');
    });
  });

  group('VideoViewerScreen', () {
    testWidgets('passa url e headers à fábrica do controlador', (tester) async {
      await pump(tester);
      expect(gotUrl, url);
      expect(gotHeaders, headers);
    });

    testWidgets('mostra o título na barra', (tester) async {
      await pump(tester);
      expect(find.text('v.mp4'), findsOneWidget);
    });

    testWidgets('mostra um loader enquanto inicializa', (tester) async {
      await pump(tester);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(VideoPlayer), findsNothing);
    });

    testWidgets('mostra mensagem de erro se a inicialização falhar', (
      tester,
    ) async {
      await pump(tester);
      controller.initCompleter.completeError(Exception('falhou'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Não foi possível reproduzir o vídeo'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(controller.plays, 0);
    });

    testWidgets('começa a tocar depois de inicializar', (tester) async {
      await ready(tester);
      expect(controller.plays, 1);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(find.byType(VideoProgressIndicator), findsOneWidget);
    });

    testWidgets('a barra de progresso permite arrastar', (tester) async {
      await ready(tester);
      final bar = tester.widget<VideoProgressIndicator>(
        find.byType(VideoProgressIndicator),
      );
      expect(bar.allowScrubbing, isTrue);
    });

    testWidgets('mostra posição / duração e atualiza', (tester) async {
      await ready(tester);
      expect(find.text('0:00 / 1:15'), findsOneWidget);
      controller.setPosition(const Duration(seconds: 30));
      await tester.pump();
      expect(find.text('0:30 / 1:15'), findsOneWidget);
    });

    testWidgets('a tocar mostra botão Pausa', (tester) async {
      await ready(tester);
      expect(find.byTooltip('Pausa'), findsOneWidget);
      expect(find.byIcon(Icons.pause), findsOneWidget);
    });

    testWidgets('botão Pausa pausa e passa a Reproduzir', (tester) async {
      await ready(tester);
      await tester.tap(find.byTooltip('Pausa'));
      await tester.pump();
      expect(controller.pauses, 1);
      expect(find.byTooltip('Reproduzir'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    });

    testWidgets('botão Reproduzir volta a tocar', (tester) async {
      await ready(tester);
      await tester.tap(find.byTooltip('Pausa'));
      await tester.pump();
      await tester.tap(find.byTooltip('Reproduzir'));
      await tester.pump();
      expect(controller.plays, 2);
      expect(find.byTooltip('Pausa'), findsOneWidget);
    });

    testWidgets('tocar no vídeo alterna entre pausa e reprodução', (
      tester,
    ) async {
      await ready(tester);
      tapVideo(tester);
      await tester.pump();
      expect(controller.pauses, 1);
      expect(find.byTooltip('Reproduzir'), findsOneWidget);
      tapVideo(tester);
      await tester.pump();
      expect(controller.plays, 2);
      expect(find.byTooltip('Pausa'), findsOneWidget);
    });

    testWidgets('liberta o controlador ao sair do ecrã', (tester) async {
      await ready(tester);
      expect(controller.disposed, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(controller.disposed, isTrue);
    });
  });
}
