import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/l10n/l10n.dart';
import 'package:meu_cloud/l10n/language_picker.dart';
import 'package:meu_cloud/l10n/language_settings.dart';

/// "My account": the language picker.
void main() {
  const ana = User(id: 2, username: 'ana', role: 'user');

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  /// The app reacts to the chosen language, as in main.dart.
  Future<void> pump(WidgetTester tester, {LanguageSettings? language}) async {
    await tester.pumpWidget(
      ValueListenableBuilder<String?>(
        valueListenable: language ?? LanguageSettings(),
        builder: (_, chosen, _) => MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(chosen ?? 'pt'),
          home: AccountScreen(
            user: ana,
            language: language,
            onDeleteAccount: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sem LanguageSettings não mostra o seletor de língua', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(LanguagePicker), findsNothing);
    expect(find.text('Língua'), findsNothing);
  });

  testWidgets('mostra o seletor com "A do dispositivo" por defeito', (
    tester,
  ) async {
    await pump(tester, language: LanguageSettings());
    expect(find.byType(LanguagePicker), findsOneWidget);
    expect(find.text('Língua'), findsOneWidget);
    expect(find.text('A do dispositivo'), findsOneWidget);
  });

  testWidgets('mostra o nome da língua já escolhida', (tester) async {
    final language = LanguageSettings();
    await language.choose('en');
    await pump(tester, language: language);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('My account'), findsOneWidget);
  });

  testWidgets('o menu oferece a do dispositivo e cada língua da app', (
    tester,
  ) async {
    await pump(tester, language: LanguageSettings());
    await tester.tap(find.byType(LanguagePicker));
    await tester.pumpAndSettle();
    expect(find.text('A do dispositivo'), findsNWidgets(2)); // subtitle + item
    expect(find.text('Português'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
  });

  testWidgets('escolher inglês muda o ecrã e guarda a escolha', (tester) async {
    final storage = LanguageStorage();
    final language = LanguageSettings(storage);
    await pump(tester, language: language);
    expect(find.text('A minha conta'), findsOneWidget);

    await tester.tap(find.byType(LanguagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(language.value, 'en');
    expect(find.text('My account'), findsOneWidget);
    expect(find.text('A minha conta'), findsNothing);
    expect(await storage.read(), 'en');
  });

  testWidgets('voltar a "A do dispositivo" limpa a escolha guardada', (
    tester,
  ) async {
    final storage = LanguageStorage();
    final language = LanguageSettings(storage);
    await language.choose('en');
    await pump(tester, language: language);

    await tester.tap(find.byType(LanguagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Same as device').last);
    await tester.pumpAndSettle();

    expect(language.value, isNull);
    expect(await storage.read(), isNull);
  });
}
