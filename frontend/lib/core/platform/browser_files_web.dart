import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'local_files.dart';

/// No browser: seletores de ficheiros/pastas e arrastar-e-largar.
BrowserFiles? createBrowserFiles() => BrowserFilesWeb();

/// Ficheiro do browser lido aos bocados ([web.Blob.slice]): só o pedaço pedido vai para
/// a memória, mesmo que o ficheiro tenha vários GB.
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

  /// Abre o seletor do browser com um `<input type="file">` escondido.
  Future<FolderPick?> _pick({required bool folder}) {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = true;
    input.style.setProperty('display', 'none');
    // Escolher uma pasta inteira (Chrome, Edge, Firefox e Safari suportam).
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
          // Numa pasta, o browser dá o caminho dentro dela (ex.: "Fotos/2024/a.jpg").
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
    // Fechar o seletor sem escolher (os browsers atuais avisam com "cancel").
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

    // Só reage a ficheiros vindos do computador (não a texto arrastado dentro da página).
    bool hasFiles(web.DragEvent event) =>
        event.dataTransfer?.types.toDart.any((t) => t.toDart == 'Files') ??
        false;

    final onOver = ((web.DragEvent event) {
      if (!hasFiles(event)) return;
      // Sem isto o browser abria o ficheiro em vez de o deixar largar aqui.
      event.preventDefault();
      event.dataTransfer?.dropEffect = 'copy';
      onDragOver(true);
      // O "dragover" repete-se enquanto se arrasta por cima; se parar, saiu da página.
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

      // As entradas têm de ser obtidas JÁ: depois deste evento o browser deixa de dar
      // acesso ao que foi largado. O conteúdo das pastas é lido a seguir.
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

/// Ficheiro ou pasta largado (API "File and Directory Entries" do browser).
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
    // O browser devolve o conteúdo aos poucos (ex.: 100 de cada vez): lê até vir vazio.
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
        StateError('Não foi possível ler "${_entry.name}"'),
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
    ((JSAny? _) => completer.completeError(
      StateError('Não foi possível ler o conteúdo de uma pasta'),
    )).toJS,
  );
  return completer.future;
}

/// Browsers sem `webkitGetAsEntry`: só ficheiros soltos (sem pastas).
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
