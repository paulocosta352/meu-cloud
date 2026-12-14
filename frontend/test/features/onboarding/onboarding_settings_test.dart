import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/onboarding/onboarding_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Armazenamento em memória fornecido pelo próprio flutter_secure_storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('OnboardingStorage', () {
    test('read devolve false quando nada foi guardado', () async {
      expect(await OnboardingStorage(null, false).read(), isFalse);
    });

    test('read devolve true depois de save', () async {
      final storage = OnboardingStorage(null, false);
      await storage.save();
      expect(await storage.read(), isTrue);
    });

    test('read devolve false se o valor guardado for outro', () async {
      FlutterSecureStorage.setMockInitialValues({'onboarding_seen': 'no'});
      expect(await OnboardingStorage(null, false).read(), isFalse);
    });
  });

  group('OnboardingSettings', () {
    test('começa como não visto', () {
      expect(OnboardingSettings().value, isFalse);
    });

    test('load lê o valor guardado', () async {
      FlutterSecureStorage.setMockInitialValues({'onboarding_seen': 'yes'});
      final settings = OnboardingSettings(OnboardingStorage(null, false));
      await settings.load();
      expect(settings.value, isTrue);
    });

    test('load mantém false quando nada foi guardado', () async {
      final settings = OnboardingSettings(OnboardingStorage(null, false));
      await settings.load();
      expect(settings.value, isFalse);
    });

    test('markSeen guarda e notifica os ouvintes', () async {
      final storage = OnboardingStorage(null, false);
      final settings = OnboardingSettings(storage);
      var notified = 0;
      settings.addListener(() => notified++);
      await settings.markSeen();
      expect(settings.value, isTrue);
      expect(notified, 1);
      expect(await storage.read(), isTrue);
    });

    test('sem storage, markSeen e load não falham', () async {
      final settings = OnboardingSettings();
      await settings.markSeen();
      expect(settings.value, isTrue);
      await settings.load();
      expect(settings.value, isFalse);
    });
  });
}
