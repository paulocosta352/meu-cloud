/// Ficheiros e pastas do computador, escolhidos ou largados no browser.
///
/// Este ficheiro não depende do browser: a parte que fala com ele está em
/// `browser_files_web.dart`. Assim a lógica (pastas, percorrer o que foi largado)
/// é testada sem browser.
library;

/// Um ficheiro local. [relativePath] é relativo ao que foi escolhido ou largado,
/// ex.: "Fotos/2024/praia.jpg" (ou só "praia.jpg").
class LocalFile {
  const LocalFile({
    required this.relativePath,
    required this.size,
    required this.openRead,
  });

  final String relativePath;
  final int size;

  /// Lê os bytes de [start] (incluído) a [end] (excluído), sem carregar o resto do
  /// ficheiro para a memória.
  final Stream<List<int>> Function(int start, int end) openRead;

  String get name {
    final i = relativePath.lastIndexOf('/');
    return i < 0 ? relativePath : relativePath.substring(i + 1);
  }

  /// Subpasta onde está ('' = no topo do que foi escolhido).
  String get folder {
    final i = relativePath.lastIndexOf('/');
    return i < 0 ? '' : relativePath.substring(0, i);
  }

  LocalFile withPath(String path) =>
      LocalFile(relativePath: path, size: size, openRead: openRead);
}

/// Não foi possível ler um ficheiro ([name]) ou o conteúdo de uma pasta (sem nome).
/// A mensagem para o utilizador é escrita no ecrã, na língua da app (este ficheiro
/// não depende do Flutter, para ser testado no browser sem ele).
class LocalReadException implements Exception {
  const LocalReadException([this.name]);

  final String? name;

  @override
  String toString() => 'LocalReadException(${name ?? 'pasta'})';
}

/// O que foi escolhido ou largado: os ficheiros e TODAS as pastas (incluindo vazias).
class FolderPick {
  const FolderPick({required this.files, this.folders = const []});

  final List<LocalFile> files;
  final List<String> folders;

  bool get isEmpty => files.isEmpty && folders.isEmpty;

  /// Pastas sem nenhum ficheiro dentro (nem nas subpastas), da menos funda para a
  /// mais funda. As outras são criadas pelo próprio envio dos ficheiros; estas têm de
  /// ser criadas à parte, e por esta ordem (a de cima antes da de baixo).
  List<String> get emptyFolders {
    final withFiles = <String>{};
    for (final file in files) {
      var dir = file.folder;
      // Marca a pasta do ficheiro e todas as de cima.
      while (dir.isNotEmpty && withFiles.add(dir)) {
        final i = dir.lastIndexOf('/');
        dir = i < 0 ? '' : dir.substring(0, i);
      }
    }
    return folders.where((d) => !withFiles.contains(d)).toSet().toList()
      ..sort((a, b) {
        final depth = _depth(a).compareTo(_depth(b));
        return depth != 0 ? depth : a.compareTo(b);
      });
  }

  static int _depth(String path) => '/'.allMatches(path).length;
}

/// Pastas que aparecem nos caminhos dos ficheiros: "a/b/c.txt" -> "a" e "a/b".
List<String> foldersOf(Iterable<String> relativePaths) {
  final folders = <String>{};
  for (final path in relativePaths) {
    final parts = path.split('/');
    for (var i = 1; i < parts.length; i++) {
      folders.add(parts.sublist(0, i).join('/'));
    }
  }
  return folders.toList();
}

/// Uma entrada largada no browser: um ficheiro ou uma pasta.
abstract class DroppedEntry {
  String get name;
  bool get isDirectory;

  /// O que está dentro de uma pasta.
  Future<List<DroppedEntry>> children();

  /// O ficheiro (só para entradas que não são pastas).
  Future<LocalFile> file();
}

/// Percorre o que foi largado, incluindo tudo o que está dentro das pastas.
Future<FolderPick> collectDropped(List<DroppedEntry> roots) async {
  final files = <LocalFile>[];
  final folders = <String>[];

  Future<void> visit(DroppedEntry entry, String parent) async {
    final path = parent.isEmpty ? entry.name : '$parent/${entry.name}';
    if (entry.isDirectory) {
      folders.add(path);
      for (final child in await entry.children()) {
        await visit(child, path);
      }
    } else {
      files.add((await entry.file()).withPath(path));
    }
  }

  for (final root in roots) {
    await visit(root, '');
  }
  return FolderPick(files: files, folders: folders);
}

/// Escolher uma pasta para enviar (no browser ou, no Android, com o seletor do sistema).
abstract class FolderPicker {
  /// A pasta escolhida, com tudo o que tem dentro; null se cancelou.
  Future<FolderPick?> pickFolder();
}

/// Escolher ficheiros e pastas, e receber o que é largado na página (só no browser).
abstract class BrowserFiles implements FolderPicker {
  /// Seletor de ficheiros do browser. `null` se cancelou.
  Future<FolderPick?> pickFiles();

  /// Seletor de PASTAS do browser (com todas as subpastas). `null` se cancelou.
  @override
  Future<FolderPick?> pickFolder();

  /// Começa a ouvir ficheiros e pastas arrastados para a página.
  /// [onDragOver] diz se há algo a ser arrastado por cima; [onDrop] recebe o que foi
  /// largado (lido em segundo plano). Devolve a função que deixa de ouvir.
  void Function() listenForDrops({
    required void Function(bool over) onDragOver,
    required void Function(Future<FolderPick> dropped) onDrop,
  });
}
