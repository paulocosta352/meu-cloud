import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/l10n/language_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Armazenamento em memória fornecido pelo próprio flutter_secure_storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('LanguageStorage', () {
    test('devolve null quando ainda não há língua guardada', () async {
      expect(await LanguageStorage().read(), isNull);
    });

    test('lê a língua que foi guardada', () async {
      final storage = LanguageStorage();
      await storage.save('en');
      expect(await storage.read(), 'en');
    });

    test('guardar outra vez substitui a anterior', () async {
      final storage = LanguageStorage();
      await storage.save('en');
      await storage.save('pt');
      expect(await storage.read(), 'pt');
    });

    test(
      'guardar null apaga a escolha (volta a ser a do dispositivo)',
      () async {
        final storage = LanguageStorage();
        await storage.save('en');
        await storage.save(null);
        expect(await storage.read(), isNull);
      },
    );

    test('lê uma língua que já estava guardada de antes', () async {
      FlutterSecureStorage.setMockInitialValues({'language': 'en'});
      expect(await LanguageStorage().read(), 'en');
    });

    test('fora do browser, o modo browser não está disponível (stub)', () {
      final storage = LanguageStorage(null, true);
      expect(storage.read(), throwsUnsupportedError);
      expect(storage.save('en'), throwsUnsupportedError);
      expect(storage.save(null), throwsUnsupportedError);
    });
  });

  group('LanguageSettings', () {
    test('começa sem escolha (a do dispositivo)', () {
      expect(LanguageSettings().value, isNull);
    });

    test('choose guarda a escolha e avisa quem está a ouvir', () async {
      final storage = LanguageStorage();
      final settings = LanguageSettings(storage);
      var notified = 0;
      settings.addListener(() => notified++);

      await settings.choose('en');

      expect(settings.value, 'en');
      expect(notified, 1);
      expect(await storage.read(), 'en');
    });

    test('choose(null) limpa a escolha, também no armazenamento', () async {
      final storage = LanguageStorage();
      final settings = LanguageSettings(storage);
      await settings.choose('en');
      await settings.choose(null);
      expect(settings.value, isNull);
      expect(await storage.read(), isNull);
    });

    test('escolher a mesma língua duas vezes não avisa duas vezes', () async {
      final settings = LanguageSettings(LanguageStorage());
      var notified = 0;
      settings.addListener(() => notified++);
      await settings.choose('en');
      await settings.choose('en');
      expect(notified, 1);
    });

    test('load repõe a língua guardada numa sessão anterior', () async {
      await LanguageStorage().save('en');
      final settings = LanguageSettings(LanguageStorage());
      expect(settings.value, isNull);
      await settings.load();
      expect(settings.value, 'en');
    });

    test('load sem nada guardado deixa a escolha vazia', () async {
      final settings = LanguageSettings(LanguageStorage());
      await settings.load();
      expect(settings.value, isNull);
    });

    test('sem armazenamento (testes) funciona só em memória', () async {
      final settings = LanguageSettings();
      await settings.load();
      await settings.choose('pt');
      expect(settings.value, 'pt');
    });
  });
}
