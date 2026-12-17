import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/onboarding/onboarding_screen.dart';
import 'package:meu_cloud/l10n/l10n.dart';

void main() {
  late int done;

  Future<void> open(
    WidgetTester tester, {
    bool isAdmin = false,
    bool photoBackup = false,
  }) async {
    done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          isAdmin: isAdmin,
          photoBackup: photoBackup,
          onDone: () => done++,
        ),
      ),
    );
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.text(strings.onboardingNext));
    await tester.pumpAndSettle();
  }

  /// Advances to the "Get started" button and returns how many steps it saw.
  Future<int> walkToEnd(WidgetTester tester) async {
    var steps = 1;
    while (find.text(strings.onboardingStart).evaluate().isEmpty) {
      await next(tester);
      steps++;
    }
    return steps;
  }

  testWidgets('começa no passo de boas-vindas com "Seguinte" e "Saltar"', (
    tester,
  ) async {
    await open(tester);
    expect(find.text(strings.onboardingWelcomeTitle), findsOneWidget);
    expect(find.text(strings.onboardingNext), findsOneWidget);
    expect(find.text(strings.onboardingSkip), findsOneWidget);
    expect(find.text(strings.onboardingStart), findsNothing);
  });

  testWidgets('utilizador normal vê 4 passos', (tester) async {
    await open(tester);
    expect(await walkToEnd(tester), 4);
    expect(find.text(strings.onboardingAdminTitle), findsNothing);
  });

  testWidgets('administrador vê 5 passos, o último é o de administração', (
    tester,
  ) async {
    await open(tester, isAdmin: true);
    expect(await walkToEnd(tester), 5);
    expect(find.text(strings.onboardingAdminTitle), findsOneWidget);
  });

  testWidgets('"Seguinte" avança para o passo seguinte sem terminar', (
    tester,
  ) async {
    await open(tester);
    await next(tester);
    expect(find.text(strings.onboardingFilesTitle), findsOneWidget);
    expect(done, 0);
  });

  testWidgets('o passo de backup aparece só no telemóvel', (tester) async {
    await open(tester, photoBackup: true);
    await next(tester);
    await next(tester);
    expect(find.textContaining(strings.onboardingPhotosBackup), findsOneWidget);
  });

  testWidgets('sem backup (web) o passo das fotos não fala de backup', (
    tester,
  ) async {
    await open(tester);
    await next(tester);
    await next(tester);
    expect(find.text(strings.onboardingPhotosTitle), findsOneWidget);
    expect(find.textContaining(strings.onboardingPhotosBackup), findsNothing);
  });

  testWidgets('"Saltar" chama onDone', (tester) async {
    await open(tester);
    await tester.tap(find.text(strings.onboardingSkip));
    expect(done, 1);
  });

  testWidgets('no último passo não há "Saltar" e "Começar" chama onDone', (
    tester,
  ) async {
    await open(tester);
    await walkToEnd(tester);
    expect(find.text(strings.onboardingSkip), findsNothing);
    await tester.tap(find.text(strings.onboardingStart));
    expect(done, 1);
  });

  testWidgets('os pontos indicam o passo atual para leitores de ecrã', (
    tester,
  ) async {
    await open(tester);
    expect(find.bySemanticsLabel(strings.onboardingStep(1, 4)), findsOneWidget);
    await next(tester);
    expect(find.bySemanticsLabel(strings.onboardingStep(2, 4)), findsOneWidget);
  });
}
