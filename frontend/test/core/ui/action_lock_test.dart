import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/ui/action_lock.dart';

class _Host extends StatefulWidget {
  const _Host({super.key});

  @override
  State<_Host> createState() => HostState();
}

class HostState extends State<_Host> with ActionLock {
  @override
  Widget build(BuildContext context) =>
      Text(isRunning('a') ? 'a correr' : 'parado');
}

void main() {
  Future<HostState> pump(WidgetTester tester) async {
    final key = GlobalKey<HostState>();
    await tester.pumpWidget(MaterialApp(home: _Host(key: key)));
    return key.currentState!;
  }

  testWidgets('a segunda execução da mesma ação é ignorada', (tester) async {
    final host = await pump(tester);
    final done = Completer<void>();
    var runs = 0;
    final first = host.runLocked('a', () async {
      runs++;
      await done.future;
    });
    await tester.pump();
    await host.runLocked('a', () async => runs++);
    expect(runs, 1);
    expect(host.isRunning('a'), isTrue);
    expect(find.text('a correr'), findsOneWidget);
    done.complete();
    await first;
    await tester.pump();
    expect(host.isRunning('a'), isFalse);
    expect(find.text('parado'), findsOneWidget);
  });

  testWidgets('ações com chaves diferentes correm em simultâneo', (
    tester,
  ) async {
    final host = await pump(tester);
    final done = Completer<void>();
    var b = 0;
    final first = host.runLocked('a', () => done.future);
    await host.runLocked('b', () async => b++);
    expect(b, 1);
    done.complete();
    await first;
  });

  testWidgets('liberta o trinco depois de um erro e repropaga-o', (
    tester,
  ) async {
    final host = await pump(tester);
    await expectLater(
      host.runLocked('a', () async => throw StateError('falhou')),
      throwsStateError,
    );
    expect(host.isRunning('a'), isFalse);
    var runs = 0;
    await host.runLocked('a', () async => runs++);
    expect(runs, 1);
  });

  testWidgets('permite executar outra vez depois de terminar', (tester) async {
    final host = await pump(tester);
    var runs = 0;
    await host.runLocked('a', () async => runs++);
    await host.runLocked('a', () async => runs++);
    expect(runs, 2);
  });

  testWidgets('não rebenta se o ecrã desaparecer durante a ação', (
    tester,
  ) async {
    final host = await pump(tester);
    final done = Completer<void>();
    final run = host.runLocked('a', () => done.future);
    await tester.pumpWidget(const SizedBox());
    done.complete();
    await run;
    expect(tester.takeException(), isNull);
  });
}
