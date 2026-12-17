import 'dart:convert';

import 'package:meu_cloud/core/platform/local_files.dart';

/// In-memory local file (to simulate what is picked or dropped in the browser).
LocalFile memFile(String relativePath, String content) {
  final bytes = utf8.encode(content);
  return LocalFile(
    relativePath: relativePath,
    size: bytes.length,
    openRead: (start, end) => Stream.value(bytes.sublist(start, end)),
  );
}

/// Fake BrowserFiles: returns canned picks and lets the test "drag" and
/// "drop" by calling [onDragOver] and [onDrop].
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
