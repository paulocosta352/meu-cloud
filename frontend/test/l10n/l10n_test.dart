import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/format/format.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/auth/login_screen.dart';
import 'package:meu_cloud/l10n/l10n.dart';
import 'package:meu_cloud/l10n/language_picker.dart';
import 'package:meu_cloud/l10n/language_settings.dart';

import '../helpers/fake_api_client.dart';
import '../helpers/fake_token_storage.dart';

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
        as Map<String, dynamic>;

Set<String> _keys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@')).toSet();

/// Names of the {parameters} of a message (inside plurals too).
Set<String> _params(String text) =>
    RegExp(r'\{(\w+)[,}]').allMatches(text).map((m) => m[1]!).toSet();

void main() {
  group('ficheiros de frases', () {
    final pt = _arb('pt');
    final languages = AppLocalizations.supportedLocales
        .map((l) => l.languageCode)
        .toList();

    test('há português e inglês', () {
      expect(languages, containsAll(['pt', 'en']));
    });

    for (final lang in languages) {
      test('$lang não tem nomes de frases repetidos', () {
        // In JSON a repeated key silently "wins" over the previous one: a message would be lost.
        final text = File('lib/l10n/app_$lang.arb').readAsStringSync();
        final names = RegExp(
          // Only the messages (top level: 2 spaces), not what's inside the "@name" entries.
          r'^  "([^"@][^"]*)"\s*:',
          multiLine: true,
        ).allMatches(text).map((m) => m[1]!).toList();
        final repeated = {
          for (final n in names)
            if (names.where((x) => x == n).length > 1) n,
        };
        expect(repeated, isEmpty);
      });

      test('$lang tem exatamente as mesmas frases que o português', () {
        expect(_keys(_arb(lang)), _keys(pt));
      });

      test('$lang usa os mesmos {parâmetros} que o português', () {
        final other = _arb(lang);
        for (final key in _keys(pt)) {
          expect(
            _params(other[key] as String),
            _params(pt[key] as String),
            reason: key,
          );
        }
      });
    }
  });

  group('resolveLocale', () {
    test('por defeito: a primeira língua do dispositivo que a app tem', () {
      expect(
        resolveLocale(null, const [Locale('en', 'US')]),
        const Locale('en'),
      );
      expect(
        resolveLocale(null, const [Locale('fr'), Locale('en')]),
        const Locale('en'),
      );
    });

    test('nenhuma do dispositivo existe: português', () {
      expect(resolveLocale(null, const [Locale('de')]), const Locale('pt'));
      expect(resolveLocale(null, null), const Locale('pt'));
    });

    test('a escolhida pela pessoa ganha à do dispositivo', () {
      expect(resolveLocale('pt', const [Locale('en')]), const Locale('pt'));
    });
  });

  group('frases fora dos ecrãs', () {
    tearDown(() => strings = lookupAppLocalizations(defaultLocale));

    test('formatos acompanham a língua', () {
      expect(formatBytes(1536), '1,5 KB');
      expect(formatHours(48), '2 dias');
      strings = lookupAppLocalizations(const Locale('en'));
      expect(formatBytes(1536), '1.5 KB');
      expect(formatHours(48), '2 days');
      expect(formatHours(1), '1 hour');
    });
  });

  group('no ecrã', () {
    Widget app(Widget home, {Locale? locale}) => MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: home,
    );

    LoginScreen login({LanguageSettings? language}) => LoginScreen(
      auth: AuthRepository(FakeApiClient(), FakeTokenStorage()),
      onLoggedIn: (_) {},
      language: language,
    );

    testWidgets('em inglês', (tester) async {
      await tester.pumpWidget(app(login(), locale: const Locale('en')));
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('I forgot my password'), findsOneWidget);
    });

    testWidgets('escolher a língua no seletor muda o ecrã', (tester) async {
      final language = LanguageSettings();
      await tester.pumpWidget(
        ValueListenableBuilder<String?>(
          valueListenable: language,
          builder: (_, chosen, _) =>
              app(login(language: language), locale: Locale(chosen ?? 'pt')),
        ),
      );
      expect(find.text('Entrar'), findsOneWidget);
      expect(find.text('A do dispositivo'), findsOneWidget);

      await tester.tap(find.byType(LanguagePicker));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();

      expect(language.value, 'en');
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    });
  });
}
