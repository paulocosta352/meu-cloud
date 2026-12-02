import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/onboarding/onboarding_screen.dart';
import 'package:meu_cloud/features/onboarding/onboarding_settings.dart';
import 'package:meu_cloud/l10n/language_settings.dart';
import 'package:meu_cloud/main.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (request) async => request.path == '/auth/me'
        ? {
            'user': {'id': 1, 'username': 'ana', 'role': 'user'},
          }
        : <String, dynamic>{};
  });

  Future<OnboardingSettings> openTutorial(
    WidgetTester tester, {
    LanguageSettings? language,
  }) async {
    tester.platformDispatcher.localesTestValue = const [Locale('pt')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final onboarding = OnboardingSettings();
    await tester.pumpWidget(
      MeuCloudApp(
        api: api,
        auth: AuthRepository(api, FakeTokenStorage('token')),
        files: FilesRepository(api),
        onboarding: onboarding,
        language: language,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
    return onboarding;
  }

  testWidgets('"Saltar" fecha o tutorial e mostra a app', (tester) async {
    final onboarding = await openTutorial(tester);
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    expect(onboarding.value, isTrue);
    expect(find.byType(OnboardingScreen), findsNothing);
  });

  testWidgets('"Começar" no último passo fecha o tutorial', (tester) async {
    await openTutorial(tester);
    while (find.text('Começar').evaluate().isEmpty) {
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 1000);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Começar'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsNothing);
  });

  testWidgets('com LanguageSettings, o tutorial deixa escolher a língua', (
    tester,
  ) async {
    await openTutorial(tester, language: LanguageSettings());
    expect(find.byIcon(Icons.language), findsOneWidget);
  });
}
