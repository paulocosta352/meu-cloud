import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../files/file_entry.dart';
import 'favorites_repository.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';

/// "Recents and favorites". Tapping an item closes the screen and returns it: the files screen
/// opens the folder (or the folder containing the file).
class QuickAccessScreen extends StatelessWidget {
  const QuickAccessScreen({
    super.key,
    required this.favorites,
    this.initialTab = 0,
    this.onOpen,
  });

  final FavoritesRepository favorites;
  final int initialTab;

  /// As a navigation tab: tapping an item calls this instead of closing the screen.
  final ValueChanged<SpacedEntry>? onOpen;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: initialTab,
    child: Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.quickAccessTitle),
        bottom: TabBar(
          tabs: [
            Tab(icon: Icon(Icons.history), text: context.l10n.quickRecent),
            Tab(icon: Icon(Icons.star), text: context.l10n.quickFavorites),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          _EntryList(
            load: favorites.recent,
            empty: context.l10n.quickNoFiles,
            onOpen: onOpen,
          ),
          _EntryList(
            load: favorites.favorites,
            empty: context.l10n.quickNoFavorites,
            onOpen: onOpen,
          ),
        ],
      ),
    ),
  );
}

class _EntryList extends StatefulWidget {
  const _EntryList({required this.load, required this.empty, this.onOpen});

  final Future<List<SpacedEntry>> Function() load;
  final String empty;
  final ValueChanged<SpacedEntry>? onOpen;

  @override
  State<_EntryList> createState() => _EntryListState();
}

class _EntryListState extends State<_EntryList> {
  late final Future<List<SpacedEntry>> _items = widget.load();

  @override
  Widget build(BuildContext context) => FadeFutureBuilder<List<SpacedEntry>>(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        final e = snapshot.error;
        return Center(
          child: Text(e is ApiException ? e.message : context.l10n.loadError),
        );
      }
      final items = snapshot.data;
      if (items == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (items.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(widget.empty, textAlign: TextAlign.center),
          ),
        );
      }
      return ListView(
        children: [
          for (final item in items)
            ListTile(
              leading: Icon(
                item.entry.isFolder
                    ? Icons.folder
                    : item.entry.isImage
                    ? Icons.image
                    : item.entry.isVideo
                    ? Icons.movie
                    : Icons.insert_drive_file,
              ),
              title: Text(item.entry.name),
              subtitle: Text(_where(item)),
              onTap: () => widget.onOpen != null
                  ? widget.onOpen!(item)
                  : Navigator.of(context).pop(item),
            ),
        ],
      );
    },
  );

  static String _where(SpacedEntry item) {
    final space = item.space == Space.shared
        ? strings.spaceShared
        : strings.spacePersonal;
    final folder = item.entry.parentFolder;
    final where = folder.isEmpty ? space : '$space/$folder';
    final size = item.entry.isFolder
        ? ''
        : ' · ${formatBytes(item.entry.size ?? 0)}';
    return '$where$size';
  }
}
