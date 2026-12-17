import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import 'local_files.dart';

/// Android only: the system folder picker (see MainActivity.kt).
FolderPicker? createAndroidFolderPicker() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? AndroidFolderPicker()
    : null;

/// "Upload folder" on Android, via the Storage Access Framework. The system only grants
/// access to the chosen folder, with no storage permissions. Files are read in
/// chunks ([chunkSize]), so a large video is never loaded fully into memory.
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
    if (data == null) return null; // cancelled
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
        throw StateError(strings.errorFileShorter);
      }
      yield bytes;
      pos += bytes.length;
    }
  }
}
