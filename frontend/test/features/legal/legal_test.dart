import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/legal/legal.dart';

import '../../helpers/fake_api_client.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

/// Todos os TextSpans de texto simples (para verificar o negrito).
List<TextSpan> _spans(WidgetTester tester) {
  final out = <TextSpan>[];
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((s) {
      if (s is TextSpan && s.text != null) out.add(s);
      return true;
    });
  }
  return out;
}

void main() {
  group('loadLegal', () {
    test('pede GET /legal/<doc> com a língua e devolve o texto', () async {
      final api = FakeApiClient()
        ..responder = (_) async => {'text': '# Termos'};
      final text = await loadLegal(api, LegalDoc.terms, 'pt');
      expect(text, '# Termos');
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/legal/terms');
      expect(api.requests.single.query, {'lang': 'pt'});
    });

    test('a licença usa a rota /legal/license', () async {
      final api = FakeApiClient()..responder = (_) async => {'text': 'x'};
      await loadLegal(api, LegalDoc.license, 'en');
      expect(api.requests.single.path, '/legal/license');
      expect(api.requests.single.query, {'lang': 'en'});
    });

    test('propaga o erro da API', () async {
      final api = FakeApiClient()
        ..responder = (_) async =>
            throw const ApiException(code: 'X', message: 'falhou');
      expect(
        loadLegal(api, LegalDoc.terms, 'pt'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('LegalMarkdown', () {
    testWidgets('mostra títulos, parágrafos e ignora linhas vazias', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const LegalMarkdown('# Título\n\n## Secção\n\nUm parágrafo.')),
      );
      expect(find.text('Título'), findsOneWidget);
      expect(find.text('Secção'), findsOneWidget);
      expect(find.text('Um parágrafo.'), findsOneWidget);
    });

    testWidgets('o título principal é maior do que o das secções', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const LegalMarkdown('# Grande\n## Médio')));
      double size(String t) =>
          tester.widget<Text>(find.text(t)).textSpan!.style!.fontSize!;
      expect(size('Grande') > size('Médio'), isTrue);
    });

    testWidgets('listas ficam com marcador', (tester) async {
      await tester.pumpWidget(_wrap(const LegalMarkdown('- um\n- dois')));
      expect(find.text('• um'), findsOneWidget);
      expect(find.text('• dois'), findsOneWidget);
    });

    testWidgets('a continuação de um item (indentada) fica em linha própria', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const LegalMarkdown('- item\n  continuação')),
      );
      expect(find.text('• item'), findsOneWidget);
      expect(find.text('   continuação'), findsOneWidget);
    });

    testWidgets('tabelas: células unidas por travessão e separador oculto', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const LegalMarkdown('| A | B |\n|---|---|\n| 1 | 2 |')),
      );
      expect(find.text('• A — B'), findsOneWidget);
      expect(find.text('• 1 — 2'), findsOneWidget);
      expect(find.textContaining('---'), findsNothing);
    });

    testWidgets('texto entre ** fica a negrito', (tester) async {
      await tester.pumpWidget(
        _wrap(const LegalMarkdown('Isto é **forte** ok')),
      );
      final bold = _spans(tester).where((s) => s.text == 'forte').single;
      expect(bold.style?.fontWeight, FontWeight.bold);
      final plain = _spans(tester).where((s) => s.text == 'Isto é ').single;
      expect(plain.style, isNull);
    });

    testWidgets('texto vazio não desenha nada', (tester) async {
      await tester.pumpWidget(_wrap(const LegalMarkdown('')));
      expect(find.byType(Text), findsNothing);
    });
  });

  group('showLegalDocument', () {
    Future<void> open(
      WidgetTester tester,
      LegalLoader load,
      LegalDoc doc,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLegalDocument(context, load, doc),
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
    }

    testWidgets('mostra o carregamento e depois o texto, com o título', (
      tester,
    ) async {
      final asked = <String>[];
      await open(tester, (doc, lang) async {
        asked.add('${doc.name}:$lang');
        return '# Cabeçalho\n- ponto';
      }, LegalDoc.terms);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Termos e privacidade'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Cabeçalho'), findsOneWidget);
      expect(find.text('• ponto'), findsOneWidget);
      expect(asked, ['terms:en']);
    });

    testWidgets('enquanto carrega mostra um indicador', (tester) async {
      await open(
        tester,
        (_, _) => Future.delayed(const Duration(seconds: 1), () => 'x'),
        LegalDoc.license,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('erro ao carregar mostra a mensagem', (tester) async {
      await open(
        tester,
        (_, _) async => throw const ApiException(code: 'X', message: 'm'),
        LegalDoc.license,
      );
      await tester.pumpAndSettle();
      expect(find.text('Não foi possível carregar o texto.'), findsOneWidget);
      expect(find.text('Licença'), findsOneWidget);
    });
  });

  group('LegalAcceptField', () {
    Future<GlobalKey<FormState>> pumpField(
      WidgetTester tester, {
      LegalLoader? load,
      List<LegalDoc> docs = const [LegalDoc.license, LegalDoc.terms],
    }) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(
        _wrap(
          Form(
            key: key,
            child: LegalAcceptField(
              load: load ?? (_, _) async => 'texto',
              docs: docs,
            ),
          ),
        ),
      );
      return key;
    }

    testWidgets('começa desmarcada e sem erro', (tester) async {
      await pumpField(tester);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      expect(find.text('Para continuar tens de aceitar.'), findsNothing);
    });

    testWidgets('validar sem marcar mostra o erro', (tester) async {
      final key = await pumpField(tester);
      expect(key.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Para continuar tens de aceitar.'), findsOneWidget);
    });

    testWidgets('marcada, valida e o erro desaparece', (tester) async {
      final key = await pumpField(tester);
      key.currentState!.validate();
      await tester.pump();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(key.currentState!.validate(), isTrue);
      await tester.pump();
      expect(find.text('Para continuar tens de aceitar.'), findsNothing);
    });

    testWidgets('desmarcar outra vez volta a falhar a validação', (
      tester,
    ) async {
      final key = await pumpField(tester);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(key.currentState!.validate(), isFalse);
    });

    testWidgets('mostra os links dos documentos separados por "e"', (
      tester,
    ) async {
      await pumpField(tester);
      final text = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(LegalAcceptField),
              matching: find.byType(RichText),
            )
            .last,
      );
      expect(
        text.text.toPlainText(),
        contains('Licença e Termos e privacidade'),
      );
    });

    testWidgets('um só documento: sem "e"', (tester) async {
      await pumpField(tester, docs: const [LegalDoc.terms]);
      final text = tester
          .widget<RichText>(
            find
                .descendant(
                  of: find.byType(LegalAcceptField),
                  matching: find.byType(RichText),
                )
                .last,
          )
          .text
          .toPlainText();
      expect(text, endsWith('Termos e privacidade'));
    });

    testWidgets('tocar no link abre o documento', (tester) async {
      await pumpField(tester, load: (_, _) async => '# Conteúdo legal');
      final rich = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(LegalAcceptField),
              matching: find.byType(RichText),
            )
            .last,
      );
      final link = _findSpan(rich.text, 'Termos e privacidade');
      (link.recognizer! as dynamic).onTap();
      await tester.pumpAndSettle();
      expect(find.text('Conteúdo legal'), findsOneWidget);
    });
  });

  group('LegalGateScreen', () {
    late int accepts;
    late int logouts;

    setUp(() {
      accepts = 0;
      logouts = 0;
    });

    Future<void> pumpGate(
      WidgetTester tester, {
      Future<void> Function()? onAccept,
      LegalLoader? load,
      bool tick = true,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LegalGateScreen(
            load: load ?? (_, _) async => '# Termos do servidor',
            onAccept: onAccept ?? () async => accepts++,
            onLogout: () async => logouts++,
          ),
        ),
      );
      // Por omissão marca "Li e aceito", como faria o utilizador.
      if (tick) {
        await tester.tap(find.byType(Checkbox));
        await tester.pump();
      }
    }

    testWidgets('sem marcar "Li e aceito" o botão Aceito fica desativado', (
      tester,
    ) async {
      await pumpGate(tester, tick: false);
      FilledButton accept() =>
          tester.widget<FilledButton>(find.byType(FilledButton));
      expect(find.byType(Checkbox), findsOneWidget);
      expect(accept().onPressed, isNull);
      await tester.tap(find.text('Aceito'));
      await tester.pump();
      expect(accepts, 0);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(accept().onPressed, isNotNull);

      // Desmarcar volta a desativar.
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(accept().onPressed, isNull);
    });

    testWidgets('explica e oferece ler, aceitar e recusar', (tester) async {
      await pumpGate(tester);
      expect(find.textContaining('são novos ou mudaram'), findsOneWidget);
      expect(find.text('Ler os Termos'), findsOneWidget);
      expect(find.text('Aceito'), findsOneWidget);
      expect(find.text('Não aceito (sair)'), findsOneWidget);
    });

    testWidgets('"Ler os Termos" abre o texto', (tester) async {
      await pumpGate(tester);
      await tester.tap(find.text('Ler os Termos'));
      await tester.pumpAndSettle();
      expect(find.text('Termos do servidor'), findsOneWidget);
    });

    testWidgets('aceitar chama onAccept e não mostra erro', (tester) async {
      await pumpGate(tester);
      await tester.tap(find.text('Aceito'));
      await tester.pumpAndSettle();
      expect(accepts, 1);
      expect(logouts, 0);
    });

    testWidgets('durante o pedido os botões ficam desativados', (tester) async {
      final done = Completer<void>();
      await pumpGate(tester, onAccept: () => done.future);
      await tester.tap(find.text('Aceito'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNull,
      );
      done.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('erro da API aparece no ecrã e deixa tentar outra vez', (
      tester,
    ) async {
      var tries = 0;
      await pumpGate(
        tester,
        onAccept: () async {
          tries++;
          throw const ApiException(code: 'X', message: 'Servidor em baixo');
        },
      );
      await tester.tap(find.text('Aceito'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Servidor em baixo'), findsOneWidget);
      await tester.tap(find.text('Aceito'));
      await tester.pumpAndSettle();
      expect(tries, 2);
    });

    testWidgets('o erro anterior some ao tentar de novo com sucesso', (
      tester,
    ) async {
      var first = true;
      await pumpGate(
        tester,
        onAccept: () async {
          if (first) {
            first = false;
            throw const ApiException(code: 'X', message: 'Servidor em baixo');
          }
        },
      );
      await tester.tap(find.text('Aceito'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aceito'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Servidor em baixo'), findsNothing);
    });

    testWidgets('recusar chama onLogout', (tester) async {
      await pumpGate(tester);
      await tester.tap(find.text('Não aceito (sair)'));
      await tester.pumpAndSettle();
      expect(logouts, 1);
      expect(accepts, 0);
    });

    testWidgets('não há botão de voltar', (tester) async {
      await pumpGate(tester);
      expect(find.byType(BackButton), findsNothing);
    });
  });
}

TextSpan _findSpan(InlineSpan root, String text) {
  TextSpan? found;
  root.visitChildren((s) {
    if (s is TextSpan && s.text == text) found = s;
    return true;
  });
  return found!;
}
