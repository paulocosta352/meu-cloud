import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/auth/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Armazenamento em memória fornecido pelo próprio flutter_secure_storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('devolve null quando não há token guardado', () async {
    expect(await TokenStorage().read(), isNull);
  });

  test('lê o token que foi guardado', () async {
    final storage = TokenStorage();
    await storage.save('t1');
    expect(await storage.read(), 't1');
  });

  test('save substitui o token anterior', () async {
    final storage = TokenStorage();
    await storage.save('t1');
    await storage.save('t2');
    expect(await storage.read(), 't2');
  });

  test('clear apaga o token', () async {
    final storage = TokenStorage();
    await storage.save('t1');
    await storage.clear();
    expect(await storage.read(), isNull);
  });

  test('fora do browser, o modo browser não está disponível (stub)', () {
    final storage = TokenStorage(null, true);
    expect(storage.read(), throwsUnsupportedError);
    expect(storage.save('t'), throwsUnsupportedError);
    expect(storage.clear(), throwsUnsupportedError);
  });

  test('lê um token que já existia com a chave auth_token', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'antigo'});
    expect(await TokenStorage().read(), 'antigo');
  });
}
