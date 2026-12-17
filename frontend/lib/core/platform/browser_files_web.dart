import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'local_files.dart';

/// In the browser: file/folder pickers and drag-and-drop.
BrowserFiles? createBrowserFiles() => BrowserFilesWeb();

/// A browser file read in chunks ([web.Blob.slice]): only the requested chunk is loaded
/// into memory, even if the file is several GB.
LocalFile localFileFromBlob(web.File file, String relativePath) => LocalFile(
  relativePath: relativePath,
  size: file.size,
  openRead: (start, end) => Stream.fromFuture(_readSlice(file, start, end)),
);

Future<List<int>> _readSlice(web.Blob blob, int start, int end) async {
  final buffer = await blob.slice(start, end).arrayBuffer().toDart;
  return Uint8List.view(buffer.toDart);
}

class BrowserFilesWeb implements BrowserFiles {
  @override
  Future<FolderPick?> pickFiles() => _pick(folder: false);

  @override
  Future<FolderPick?> pickFolder() => _pick(folder: true);

  /// Opens the browser picker with a hidden `<input type="file">`.
  Future<FolderPick?> _pick({required bool folder}) {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = true;
    input.style.setProperty('display', 'none');
    // Pick a whole folder (supported by Chrome, Edge, Firefox and Safari).
    if (folder) input.setAttribute('webkitdirectory', '');

    final completer = Completer<FolderPick?>();
    void finish(FolderPick? result) {
      if (completer.isCompleted) return;
      input.remove();
      completer.complete(result);
    }

    input.addEventListener(
      'change',
      ((web.Event _) {
        final list = input.files;
        final files = <LocalFile>[];
        for (var i = 0; i < (list?.length ?? 0); i++) {
          final file = list!.item(i)!;
          // For a folder, the browser gives the path inside it (e.g. "Fotos/2024/a.jpg").
          final path = folder && file.webkitRelativePath.isNotEmpty
              ? file.webkitRelativePath
              : file.name;
          files.add(localFileFromBlob(file, path));
        }
        finish(
          files.isEmpty
              ? null
              : FolderPick(
                  files: files,
                  folders: folder
                      ? foldersOf(files.map((f) => f.relativePath))
                      : const [],
                ),
        );
      }).toJS,
    );
    // Closing the picker without choosing (current browsers fire "cancel").
    input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);

    web.document.body!.append(input);
    input.click();
    return completer.future;
  }

  @override
  void Function() listenForDrops({
    required void Function(bool over) onDragOver,
    required void Function(Future<FolderPick> dropped) onDrop,
  }) {
    Timer? leaveTimer;

    // Only react to files from the computer (not text dragged within the page).
    bool hasFiles(web.DragEvent event) =>
        event.dataTransfer?.types.toDart.any((t) => t.toDart == 'Files') ??
        false;

    final onOver = ((web.DragEvent event) {
      if (!hasFiles(event)) return;
      // Without this the browser would open the file instead of letting it drop here.
      event.preventDefault();
      event.dataTransfer?.dropEffect = 'copy';
      onDragOver(true);
      // "dragover" repeats while dragging over the page; if it stops, the drag left the page.
      leaveTimer?.cancel();
      leaveTimer = Timer(
        const Duration(milliseconds: 250),
        () => onDragOver(false),
      );
    }).toJS;

    final onDropEvent = ((web.DragEvent event) {
      if (!hasFiles(event)) return;
      event.preventDefault();
      leaveTimer?.cancel();
      onDragOver(false);
      final transfer = event.dataTransfer;
      if (transfer == null) return;

      // Entries must be obtained NOW: after this event the browser no longer gives
      // access to what was dropped. Folder contents are read afterwards.
      final roots = <DroppedEntry>[];
      final items = transfer.items;
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        if (item.kind != 'file') continue;
        final entry = item.webkitGetAsEntry();
        if (entry != null) {
          roots.add(_WebEntry(entry));
        } else {
          final file = item.getAsFile();
          if (file != null) roots.add(_FileOnlyEntry(file));
        }
      }
      onDrop(collectDropped(roots));
    }).toJS;

    web.document.addEventListener('dragover', onOver);
    web.document.addEventListener('drop', onDropEvent);
    return () {
      leaveTimer?.cancel();
      web.document.removeEventListener('dragover', onOver);
      web.document.removeEventListener('drop', onDropEvent);
    };
  }
}

/// A dropped file or folder (the browser's "File and Directory Entries" API).
class _WebEntry implements DroppedEntry {
  _WebEntry(this._entry);

  final web.FileSystemEntry _entry;

  @override
  String get name => _entry.name;

  @override
  bool get isDirectory => _entry.isDirectory;

  @override
  Future<List<DroppedEntry>> children() async {
    final reader = (_entry as web.FileSystemDirectoryEntry).createReader();
    final all = <DroppedEntry>[];
    // The browser returns contents in batches (e.g. 100 at a time): read until empty.
    while (true) {
      final batch = await _readEntries(reader);
      if (batch.isEmpty) return all;
      all.addAll(batch.map(_WebEntry.new));
    }
  }

  @override
  Future<LocalFile> file() {
    final completer = Completer<LocalFile>();
    (_entry as web.FileSystemFileEntry).file(
      ((web.File f) => completer.complete(localFileFromBlob(f, f.name))).toJS,
      ((JSAny? _) => completer.completeError(
        LocalReadException(_entry.name),
      )).toJS,
    );
    return completer.future;
  }
}

Future<List<web.FileSystemEntry>> _readEntries(
  web.FileSystemDirectoryReader reader,
) {
  final completer = Completer<List<web.FileSystemEntry>>();
  reader.readEntries(
    ((JSArray<web.FileSystemEntry> entries) => completer.complete(
      entries.toDart,
    )).toJS,
    ((JSAny? _) => completer.completeError(const LocalReadException())).toJS,
  );
  return completer.future;
}

/// Browsers without `webkitGetAsEntry`: loose files only (no folders).
class _FileOnlyEntry implements DroppedEntry {
  _FileOnlyEntry(this._file);

  final web.File _file;

  @override
  String get name => _file.name;

  @override
  bool get isDirectory => false;

  @override
  Future<List<DroppedEntry>> children() async => const [];

  @override
  Future<LocalFile> file() async => localFileFromBlob(_file, _file.name);
}
