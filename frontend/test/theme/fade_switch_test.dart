import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/theme/fade_switch.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('snapshotState', () {
    test('a carregar enquanto não terminou', () {
      expect(snapshotState(const AsyncSnapshot<Object?>.waiting()), 'loading');
    });

    test('data quando terminou com valor', () {
      expect(
        snapshotState(
          const AsyncSnapshot<Object?>.withData(ConnectionState.done, 1),
        ),
        'data',
      );
    });

    test('error quando terminou com erro', () {
      expect(
        snapshotState(
          AsyncSnapshot<Object?>.withError(
            ConnectionState.done,
            Exception('x'),
          ),
        ),
        'error',
      );
    });
  });

  group('FadeSwitch', () {
    testWidgets('mostra o filho inicial', (tester) async {
      await tester.pumpWidget(
        _app(const FadeSwitch(state: 'a', child: Text('A'))),
      );
      expect(find.text('A'), findsOneWidget);
    });

    testWidgets('ao mudar de estado, o antigo e o novo coexistem na animação', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const FadeSwitch(state: 'a', child: Text('A'))),
      );
      await tester.pumpWidget(
        _app(const FadeSwitch(state: 'b', child: Text('B'))),
      );
      await tester.pump(stateAnimationDuration ~/ 2);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsOneWidget);
    });

    testWidgets('com o mesmo estado, o conteúdo atualiza sem animar', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const FadeSwitch(state: 'a', child: Text('um'))),
      );
      await tester.pumpWidget(
        _app(const FadeSwitch(state: 'a', child: Text('dois'))),
      );
      await tester.pump(stateAnimationDuration ~/ 2);
      expect(find.text('um'), findsNothing);
      expect(find.text('dois'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('com o mesmo estado, o State do filho é preservado', (
      tester,
    ) async {
      final key = GlobalKey<_CounterState>();
      Widget build() => _app(
        FadeSwitch(
          state: 's',
          child: _Counter(key: key),
        ),
      );
      await tester.pumpWidget(build());
      key.currentState!.bump();
      await tester.pumpWidget(build());
      expect(key.currentState!.count, 1);
    });
  });

  group('FadeFutureBuilder', () {
    Widget builder(BuildContext context, AsyncSnapshot<String> s) {
      if (s.connectionState != ConnectionState.done) {
        return const Text('a carregar');
      }
      if (s.hasError) return Text('erro: ${s.error}');
      return Text('dados: ${s.data}');
    }

    testWidgets('mostra carregamento e depois os dados', (tester) async {
      final completer = Completer<String>();
      await tester.pumpWidget(
        _app(
          FadeFutureBuilder<String>(future: completer.future, builder: builder),
        ),
      );
      expect(find.text('a carregar'), findsOneWidget);
      completer.complete('olá');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('dados: olá'), findsOneWidget);
      expect(find.text('a carregar'), findsNothing);
    });

    testWidgets('mostra o erro quando o future falha', (tester) async {
      final completer = Completer<String>();
      await tester.pumpWidget(
        _app(
          FadeFutureBuilder<String>(future: completer.future, builder: builder),
        ),
      );
      completer.completeError('falhou');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('erro: falhou'), findsOneWidget);
      expect(find.text('a carregar'), findsNothing);
    });

    testWidgets('com future null fica no estado de carregamento', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(FadeFutureBuilder<String>(future: null, builder: builder)),
      );
      expect(find.text('a carregar'), findsOneWidget);
    });

    testWidgets('reconstruir com o mesmo future não reinicia a animação', (
      tester,
    ) async {
      final future = Future.value('x');
      Widget build() =>
          _app(FadeFutureBuilder<String>(future: future, builder: builder));
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();
      await tester.pumpWidget(build());
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('dados: x'), findsOneWidget);
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  void bump() => setState(() => count++);

  @override
  Widget build(BuildContext context) => Text('$count');
}
