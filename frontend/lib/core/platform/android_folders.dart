import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

import 'local_files.dart';

/// Só no Android: o seletor de pastas do sistema (ver MainActivity.kt).
FolderPicker? createAndroidFolderPicker() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? AndroidFolderPicker()
    : null;

/// "Enviar pasta" no Android, pelo Storage Access Framework. O sistema só dá acesso
/// à pasta escolhida, sem permissões de armazenamento. Os ficheiros são lidos aos
/// bocados ([chunkSize]), por isso um vídeo grande não vai todo para a memória.
class AndroidFolderPicker implements FolderPicker {
  AndroidFolderPicker({
    this.channel = const MethodChannel('meu_cloud/folders'),
    this.chunkSize = 1024 * 1024,
  });

  final MethodChannel channel;
  final int chunkSize;

  @override
  Future<FolderPick?> pickFolder() async {
    final data = await channel.invokeMapMethod<String, Object?>('pickFolder');
    if (data == null) return null; // cancelou
    return FolderPick(
      files: [
        for (final f in (data['files'] as List).cast<Map<Object?, Object?>>())
          LocalFile(
            relativePath: f['path'] as String,
            size: (f['size'] as num).toInt(),
            openRead: (start, end) => _read(f['uri'] as String, start, end),
          ),
      ],
      folders: (data['folders'] as List).cast<String>(),
    );
  }

  Stream<List<int>> _read(String uri, int start, int end) async* {
    var pos = start;
    while (pos < end) {
      final want = end - pos < chunkSize ? end - pos : chunkSize;
      final bytes = await channel.invokeMethod<Uint8List>('read', {
        'uri': uri,
        'start': pos,
        'length': want,
      });
      if (bytes == null || bytes.isEmpty) {
        throw StateError(
          'O ficheiro acabou antes do esperado (mudou entretanto?)',
        );
      }
      yield bytes;
      pos += bytes.length;
    }
  }
}
