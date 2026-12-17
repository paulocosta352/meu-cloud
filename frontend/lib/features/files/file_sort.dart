import '../../l10n/l10n.dart';
import 'file_entry.dart';

/// Column to sort by (as in Windows Explorer).
enum SortField {
  name,
  modified,
  size,
  type;

  String get label => switch (this) {
    name => strings.sortName,
    modified => strings.sortModified,
    size => strings.sortSize,
    type => strings.sortType,
  };
}

/// How the list is displayed.
enum ViewMode {
  details,
  list,
  mediumIcons,
  largeIcons;

  String get label => switch (this) {
    details => strings.viewDetails,
    list => strings.viewList,
    mediumIcons => strings.viewMediumIcons,
    largeIcons => strings.viewLargeIcons,
  };

  bool get isGrid => this == mediumIcons || this == largeIcons;
}

/// Chosen sort order. Folders always come first (as in Windows).
class FileSort {
  const FileSort({this.field = SortField.name, this.ascending = true});

  final SortField field;
  final bool ascending;

  /// Clicking the same column reverses the order; another column starts ascending.
  FileSort toggle(SortField newField) => newField == field
      ? FileSort(field: field, ascending: !ascending)
      : FileSort(field: newField);

  List<FileEntry> apply(List<FileEntry> entries) {
    final sorted = [...entries];
    sorted.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      var result = _compare(a, b);
      // Tie (e.g. same size): break it by name, always ascending.
      if (result == 0) return _compareNames(a.name, b.name);
      if (!ascending) result = -result;
      return result;
    });
    return sorted;
  }

  int _compare(FileEntry a, FileEntry b) => switch (field) {
    SortField.name => _compareNames(a.name, b.name),
    SortField.modified => a.modifiedAt.compareTo(b.modifiedAt),
    SortField.size =>
      a.isFolder
          ? (a.itemCount ?? 0).compareTo(b.itemCount ?? 0)
          : (a.size ?? 0).compareTo(b.size ?? 0),
    SortField.type => a.extension.compareTo(b.extension),
  };
}

/// "Natural", case-insensitive order: "foto2" before "foto10".
int _compareNames(String a, String b) {
  final ra = RegExp(r'\d+|\D+').allMatches(a.toLowerCase()).map((m) => m[0]!);
  final rb = RegExp(r'\d+|\D+').allMatches(b.toLowerCase()).map((m) => m[0]!);
  final ia = ra.iterator;
  final ib = rb.iterator;
  while (true) {
    final hasA = ia.moveNext();
    final hasB = ib.moveNext();
    if (!hasA || !hasB) return hasA == hasB ? 0 : (hasA ? 1 : -1);
    final na = int.tryParse(ia.current);
    final nb = int.tryParse(ib.current);
    final c = (na != null && nb != null)
        ? na.compareTo(nb)
        : ia.current.compareTo(ib.current);
    if (c != 0) return c;
  }
}
