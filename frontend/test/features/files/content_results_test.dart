import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/files/content_results.dart';

ContentHit _hit(String path, {String snippet = 'um «teste» simples'}) =>
    ContentHit(path: path, name: path.split('/').last, snippet: snippet);

void main() {
  group('ContentHit', () {
    test('fromJson lê caminho, nome e excerto', () {
      final hit = ContentHit.fromJson({
        'path': 'docs/2024/nota.txt',
        'name': 'nota.txt',
        'snippet': 'o «relatório» anual',
      });
      expect(hit.path, 'docs/2024/nota.txt');
      expect(hit.name, 'nota.txt');
      expect(hit.snippet, 'o «relatório» anual');
    });

    test('um excerto em falta fica vazio', () {
      final hit = ContentHit.fromJson({'path': 'a.txt', 'name': 'a.txt'});
      expect(hit.snippet, '');
    });

    test('folder é a pasta onde o ficheiro está', () {
      expect(_hit('docs/2024/nota.txt').folder, 'docs/2024');
      expect(_hit('docs/nota.txt').folder, 'docs');
    });

    test('folder de um ficheiro na raiz é vazio', () {
      expect(_hit('nota.txt').folder, '');
    });
  });

  group('ContentResults', () {
    Future<void> pump(
      WidgetTester tester,
      Future<List<ContentHit>> hits, {
      void Function(ContentHit)? onOpen,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContentResults(hits: hits, onOpen: onOpen ?? (_) {}),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// Texto do subtítulo dividido em (texto, negrito?).
    List<(String, bool)> subtitleParts(WidgetTester tester) {
      final text = tester.widget<Text>(
        find.byWidgetPredicate((w) => w is Text && w.textSpan != null),
      );
      final parts = <(String, bool)>[];
      text.textSpan!.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').isNotEmpty) {
          parts.add((span.text!, span.style?.fontWeight == FontWeight.bold));
        }
        return true;
      });
      return parts;
    }

    testWidgets('mostra o título, o nome e o excerto de cada resultado', (
      tester,
    ) async {
      await pump(
        tester,
        Future.value([_hit('docs/a.txt'), _hit('b.pdf', snippet: 'outro')]),
      );
      expect(find.text('Dentro dos ficheiros'), findsOneWidget);
      expect(find.text('a.txt'), findsOneWidget);
      expect(find.text('b.pdf'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(2));
    });

    testWidgets('põe a negrito só as palavras entre « e »', (tester) async {
      await pump(
        tester,
        Future.value([_hit('a.txt', snippet: 'o «contrato» de «renda» novo')]),
      );
      expect(subtitleParts(tester), [
        ('o ', false),
        ('contrato', true),
        (' de ', false),
        ('renda', true),
        (' novo', false),
      ]);
    });

    testWidgets('as marcas « e » não aparecem no texto', (tester) async {
      await pump(tester, Future.value([_hit('a.txt')]));
      expect(find.textContaining('«', findRichText: true), findsNothing);
      expect(find.textContaining('»', findRichText: true), findsNothing);
    });

    testWidgets('um excerto sem marcas fica todo em texto normal', (
      tester,
    ) async {
      await pump(tester, Future.value([_hit('a.txt', snippet: 'sem marcas')]));
      expect(subtitleParts(tester), [('sem marcas', false)]);
    });

    testWidgets('mostra a pasta antes do excerto, e nada para a raiz', (
      tester,
    ) async {
      await pump(
        tester,
        Future.value([
          _hit('docs/2024/a.txt', snippet: 'x'),
          _hit('b.txt', snippet: 'y'),
        ]),
      );
      expect(
        find.textContaining('docs/2024 · x', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('· y', findRichText: true), findsNothing);
      expect(find.textContaining('y', findRichText: true), findsOneWidget);
    });

    testWidgets('enquanto carrega mostra o título e uma barra de progresso', (
      tester,
    ) async {
      final completer = Completer<List<ContentHit>>();
      await pump(tester, completer.future);
      expect(find.text('Dentro dos ficheiros'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      completer.complete([_hit('a.txt')]);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('a.txt'), findsOneWidget);
    });

    testWidgets('sem resultados a secção esconde-se', (tester) async {
      await pump(tester, Future.value(<ContentHit>[]));
      expect(find.text('Dentro dos ficheiros'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('com erro a secção esconde-se', (tester) async {
      final completer = Completer<List<ContentHit>>();
      await pump(tester, completer.future);
      completer.completeError(Exception('falhou'));
      await tester.pump();
      expect(find.text('Dentro dos ficheiros'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('tocar num resultado chama onOpen com esse resultado', (
      tester,
    ) async {
      final opened = <ContentHit>[];
      final hits = [_hit('docs/a.txt'), _hit('docs/b.txt')];
      await pump(tester, Future.value(hits), onOpen: opened.add);
      await tester.tap(find.text('b.txt'));
      expect(opened, [hits[1]]);
    });
  });
}
