import 'package:material_ui/material_ui.dart';

/// Duração das animações de estado da app (curta: a app não deve parecer lenta).
const Duration stateAnimationDuration = Duration(milliseconds: 250);

/// O estado de um `FutureBuilder` para o [FadeSwitch]: a carregar, erro ou dados.
String snapshotState(AsyncSnapshot<Object?> snapshot) {
  if (snapshot.connectionState != ConnectionState.done) return 'loading';
  return snapshot.hasError ? 'error' : 'data';
}

/// Troca suave entre os estados de um ecrã (a carregar → conteúdo, erro, vazio).
///
/// [state] identifica o estado atual: só há animação quando muda (por exemplo
/// `'loading'` → `'list'`), não quando o conteúdo do mesmo estado se atualiza.
class FadeSwitch extends StatelessWidget {
  const FadeSwitch({super.key, required this.state, required this.child});

  final Object state;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: stateAnimationDuration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // Os filhos ocupam o espaço todo, como o child sem animação ocuparia.
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.passthrough,
        alignment: Alignment.center,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey(state), child: child),
    );
  }
}

/// Um `FutureBuilder` cujo resultado entra com o [FadeSwitch]: basta trocar
/// `FutureBuilder` por `FadeFutureBuilder`.
class FadeFutureBuilder<T> extends StatelessWidget {
  const FadeFutureBuilder({
    super.key,
    required this.future,
    required this.builder,
  });

  final Future<T>? future;
  final AsyncWidgetBuilder<T> builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) => FadeSwitch(
      state: snapshotState(snapshot),
      child: Builder(builder: (context) => builder(context, snapshot)),
    ),
  );
}
