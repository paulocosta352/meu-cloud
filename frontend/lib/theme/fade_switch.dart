import 'package:material_ui/material_ui.dart';

/// Duration of the app's state animations (short: the app shouldn't feel slow).
const Duration stateAnimationDuration = Duration(milliseconds: 250);

/// A `FutureBuilder` state for [FadeSwitch]: loading, error or data.
String snapshotState(AsyncSnapshot<Object?> snapshot) {
  if (snapshot.connectionState != ConnectionState.done) return 'loading';
  return snapshot.hasError ? 'error' : 'data';
}

/// Smooth transition between a screen's states (loading → content, error, empty).
///
/// [state] identifies the current state: it only animates when it changes (e.g.
/// `'loading'` → `'list'`), not when content within the same state updates.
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
      // Children fill the whole space, as the child would without animation.
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.passthrough,
        alignment: Alignment.center,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey(state), child: child),
    );
  }
}

/// A `FutureBuilder` whose result fades in with [FadeSwitch]: just replace
/// `FutureBuilder` with `FadeFutureBuilder`.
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
