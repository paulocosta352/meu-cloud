import 'dart:convert';

import 'package:meu_cloud/core/platform/local_files.dart';

/// Ficheiro local em memória (para simular o que se escolhe ou larga no browser).
LocalFile memFile(String relativePath, String content) {
  final bytes = utf8.encode(content);
  return LocalFile(
    relativePath: relativePath,
    size: bytes.length,
    openRead: (start, end) => Stream.value(bytes.sublist(start, end)),
  );
}

/// BrowserFiles falso: devolve escolhas preparadas e deixa o teste "arrastar" e
/// "largar" chamando [onDragOver] e [onDrop].
class FakeBrowserFiles implements BrowserFiles {
  FolderPick? nextFiles;
  FolderPick? nextFolder;
  int fileCalls = 0;
  int folderCalls = 0;

  void Function(bool over)? onDragOver;
  void Function(Future<FolderPick> dropped)? onDrop;
  bool stopped = false;

  @override
  Future<FolderPick?> pickFiles() async {
    fileCalls++;
    return nextFiles;
  }

  @override
  Future<FolderPick?> pickFolder() async {
    folderCalls++;
    return nextFolder;
  }

  @override
  void Function() listenForDrops({
    required void Function(bool over) onDragOver,
    required void Function(Future<FolderPick> dropped) onDrop,
  }) {
    this.onDragOver = onDragOver;
    this.onDrop = onDrop;
    return () => stopped = true;
  }
}
