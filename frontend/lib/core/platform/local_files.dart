/// Files and folders from the computer, picked or dropped in the browser.
///
/// This file doesn't depend on the browser: the part that talks to it lives in
/// `browser_files_web.dart`. That way the logic (folders, walking dropped entries)
/// is tested without a browser.
library;

/// A local file. [relativePath] is relative to what was picked or dropped,
/// e.g. "Fotos/2024/praia.jpg" (or just "praia.jpg").
class LocalFile {
  const LocalFile({
    required this.relativePath,
    required this.size,
    required this.openRead,
  });

  final String relativePath;
  final int size;

  /// Reads bytes from [start] (inclusive) to [end] (exclusive), without loading the rest
  /// of the file into memory.
  final Stream<List<int>> Function(int start, int end) openRead;

  String get name {
    final i = relativePath.lastIndexOf('/');
    return i < 0 ? relativePath : relativePath.substring(i + 1);
  }

  /// Subfolder it is in ('' = top level of what was picked).
  String get folder {
    final i = relativePath.lastIndexOf('/');
    return i < 0 ? '' : relativePath.substring(0, i);
  }

  LocalFile withPath(String path) =>
      LocalFile(relativePath: path, size: size, openRead: openRead);
}

/// A file ([name]) or a folder's contents (no name) could not be read.
/// The user-facing message is built by the screen, in the app's language (this file
/// doesn't depend on Flutter, so it can be tested in the browser without it).
class LocalReadException implements Exception {
  const LocalReadException([this.name]);

  final String? name;

  @override
  String toString() => 'LocalReadException(${name ?? 'pasta'})';
}

/// What was picked or dropped: the files and ALL folders (including empty ones).
class FolderPick {
  const FolderPick({required this.files, this.folders = const []});

  final List<LocalFile> files;
  final List<String> folders;

  bool get isEmpty => files.isEmpty && folders.isEmpty;

  /// Folders with no files inside (not even in subfolders), shallowest first.
  /// The others are created by uploading the files themselves; these must be
  /// created separately, in this order (parent before child).
  List<String> get emptyFolders {
    final withFiles = <String>{};
    for (final file in files) {
      var dir = file.folder;
      // Mark the file's folder and all its ancestors.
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

/// Folders that appear in the file paths: "a/b/c.txt" -> "a" and "a/b".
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

/// An entry dropped in the browser: a file or a folder.
abstract class DroppedEntry {
  String get name;
  bool get isDirectory;

  /// The contents of a folder.
  Future<List<DroppedEntry>> children();

  /// The file (only for entries that aren't folders).
  Future<LocalFile> file();
}

/// Walks what was dropped, including everything inside folders.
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

/// Picking a folder to upload (in the browser or, on Android, with the system picker).
abstract class FolderPicker {
  /// The chosen folder with all its contents; null if cancelled.
  Future<FolderPick?> pickFolder();
}

/// Picking files and folders, and receiving what is dropped on the page (browser only).
abstract class BrowserFiles implements FolderPicker {
  /// Browser file picker. `null` if cancelled.
  Future<FolderPick?> pickFiles();

  /// Browser FOLDER picker (with all subfolders). `null` if cancelled.
  @override
  Future<FolderPick?> pickFolder();

  /// Starts listening for files and folders dragged onto the page.
  /// [onDragOver] reports whether something is being dragged over; [onDrop] receives what was
  /// dropped (read in the background). Returns a function that stops listening.
  void Function() listenForDrops({
    required void Function(bool over) onDragOver,
    required void Function(Future<FolderPick> dropped) onDrop,
  });
}
