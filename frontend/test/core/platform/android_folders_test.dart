import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/platform/android_folders.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('meu_cloud/folders');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final content = Uint8List.fromList(List.generate(10, (i) => i));
  late List<MethodCall> calls;
  Object? picked;

  setUp(() {
    calls = [];
    picked = {
      'files': [
        {'path': 'Fotos/2024/a.jpg', 'size': 10, 'uri': 'content://a'},
      ],
      'folders': ['Fotos', 'Fotos/2024', 'Fotos/vazia'],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'pickFolder') return picked;
      final args = call.arguments as Map;
      final start = args['start'] as int;
      final length = args['length'] as int;
      final end = (start + length).clamp(0, content.length);
      return Uint8List.sublistView(content, start, end);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'devolve ficheiros (com a subpasta) e pastas, incluindo as vazias',
    () async {
      final pick = await AndroidFolderPicker().pickFolder();
      expect(pick!.files.single.relativePath, 'Fotos/2024/a.jpg');
      expect(pick.files.single.size, 10);
      expect(pick.emptyFolders, ['Fotos/vazia']);
    },
  );

  test('cancelar devolve null', () async {
    picked = null;
    expect(await AndroidFolderPicker().pickFolder(), isNull);
  });

  test('lê só o intervalo pedido, aos bocados', () async {
    final pick = await AndroidFolderPicker(chunkSize: 3).pickFolder();
    final chunks = await pick!.files.single.openRead(2, 9).toList();
    expect(chunks.expand((c) => c), [2, 3, 4, 5, 6, 7, 8]);
    final reads = calls.where((c) => c.method == 'read').toList();
    expect(reads.map((c) => (c.arguments as Map)['start']), [2, 5, 8]);
    expect((reads.first.arguments as Map)['uri'], 'content://a');
  });

  test(
    'ficheiro mais curto do que o esperado: erro em vez de enviar lixo',
    () async {
      final pick = await AndroidFolderPicker().pickFolder();
      expect(pick!.files.single.openRead(0, 20).toList(), throwsStateError);
    },
  );
}
