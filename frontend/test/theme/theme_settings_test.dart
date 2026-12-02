import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/l10n/l10n.dart';
import 'package:meu_cloud/theme/theme_picker.dart';
import 'package:meu_cloud/theme/theme_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('ThemeSettings', () {
    test('por defeito segue o dispositivo', () {
      expect(ThemeSettings().value, ThemeMode.system);
    });

    test('a escolha fica guardada e é lida de novo', () async {
      final storage = ThemeStorage();
      await ThemeSettings(storage).choose(ThemeMode.dark);
      expect(await storage.read(), 'dark');

      final again = ThemeSettings(ThemeStorage());
      await again.load();
      expect(again.value, ThemeMode.dark);
    });

    test('voltar ao do dispositivo apaga a escolha', () async {
      final storage = ThemeStorage();
      final settings = ThemeSettings(storage);
      await settings.choose(ThemeMode.light);
      await settings.choose(ThemeMode.system);
      expect(await storage.read(), isNull);
    });

    test('um valor guardado inválido conta como o do dispositivo', () async {
      FlutterSecureStorage.setMockInitialValues({'theme': 'blue'});
      final settings = ThemeSettings(ThemeStorage());
      await settings.load();
      expect(settings.value, ThemeMode.system);
    });
  });

  group('ThemePicker em A minha conta', () {
    const ana = User(id: 2, username: 'ana', role: 'user');

    Future<void> pump(WidgetTester tester, ThemeSettings? theme) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('pt'),
          home: AccountScreen(
            user: ana,
            theme: theme,
            onDeleteAccount: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('sem ThemeSettings não mostra o seletor', (tester) async {
      await pump(tester, null);
      expect(find.byType(ThemePicker), findsNothing);
    });

    testWidgets('escolher Escuro muda a preferência e o subtítulo', (
      tester,
    ) async {
      final settings = ThemeSettings();
      await pump(tester, settings);
      expect(find.text('O do dispositivo'), findsOneWidget);

      await tester.tap(find.byType(ThemePicker));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escuro').last);
      await tester.pumpAndSettle();

      expect(settings.value, ThemeMode.dark);
      expect(find.text('Escuro'), findsOneWidget);
    });
  });
}
