import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../core/format/transfer_stats.dart';
import '../../core/platform/android_folders.dart';
import '../../core/platform/browser_download.dart';
import '../../core/platform/browser_files.dart';
import '../../core/platform/local_files.dart';
import '../analysis/space_analysis_screen.dart';
import '../photos/photos_screen.dart';
import '../versions/versions_screen.dart';
import '../vault/vault_repository.dart';
import '../vault/vault_screen.dart';
import '../invites/invites_repository.dart';
import '../invites/invites_screen.dart';
import '../auth/account_screen.dart';
import '../auth/auth_repository.dart';
import '../backup/backup_screen.dart';
import '../backup/photo_backup.dart';
import '../external/external_repository.dart';
import '../health/health_repository.dart';
import '../updates/update_indicator.dart';
import '../updates/updates_repository.dart';
import '../updates/updates_screen.dart';
import '../access/access_repository.dart';
import '../disks/disks_repository.dart';
import '../gamedisk/gamedisk_repository.dart';
import '../server_backup/server_backup_repository.dart';
import '../network/network_repository.dart';
import '../favorites/favorites_repository.dart';
import '../favorites/quick_access_screen.dart';
import '../links/links_repository.dart';
import '../requests/requests_repository.dart';
import '../requests/requests_screens.dart';
import '../links/my_links_screen.dart';
import '../links/share_link_dialog.dart';
import '../shares/share_people_dialog.dart';
import '../shares/shares_repository.dart';
import '../storage/storage_repository.dart';
import '../storage/server_settings_screen.dart';
import '../storage/storage_screen.dart';
import '../trash/trash_repository.dart';
import '../trash/trash_screen.dart';
import 'content_results.dart';
import 'file_entry.dart';
import 'file_sort.dart';
import 'file_thumbnail.dart';
import 'files_repository.dart';
import 'media_viewer_screen.dart';
import 'resumable_uploader.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';
import '../../l10n/language_settings.dart';
import '../../theme/theme_settings.dart';
import '../../theme/app_theme.dart';
import '../../core/ui/action_lock.dart';
import '../../core/errors/friendly_error.dart';
import '../backup/backup_indicator.dart';
import '../home/more_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../legal/legal.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({
    super.key,
    required this.files,
    required this.user,
    required this.onLogout,
    this.storage,
    this.trash,
    this.browserFiles,
    this.folderPicker,
    this.backup,
    this.links,
    this.shares,
    this.favorites,
    this.onDeleteAccount,
    this.language,
    this.theme,
    this.external,
    this.requests,
    this.vault,
    this.network,
    this.health,
    this.updates,
    this.serverBackup,
    this.access,
    this.disks,
    this.games,
    this.invites,
    this.onChangePassword,
    this.onChangeEmail,
    this.legal,
    this.onLogoutOthers,
    this.onExport,
  });

  final FilesRepository files;
  final User user;
  final VoidCallback onLogout;

  /// If set, shows the "Storage" button.
  final StorageRepository? storage;

  /// If set, shows the "Trash" button.
  final TrashRepository? trash;

  /// Browser pickers and drag-and-drop. By default, the browser one on the web
  /// and none on mobile (tests inject a fake).
  final BrowserFiles? browserFiles;

  /// "Upload folder". By default: the browser one on the web and the system picker on
  /// Android (tests inject a fake).
  final FolderPicker? folderPicker;

  /// Photo backup (mobile only). If set, shows "Photo backup".
  final PhotoBackup? backup;

  /// Public links. If set, shows "Share link" and "My links".
  final LinksRepository? links;

  /// Folder sharing with people. If set, shows the "Shared with me" tab and
  /// "Share with people" on personal-space folders.
  final SharesRepository? shares;

  /// Favorites and recents. If set, shows "Quick access" and the star.
  final FavoritesRepository? favorites;

  /// Deleting one's own account. If set, shows "My account".
  final Future<void> Function(String password)? onDeleteAccount;

  /// Chosen language (for the picker in "My account").
  final LanguageSettings? language;

  /// Theme chosen in "My account".
  final ThemeSettings? theme;

  /// Disk folders (admin), on the Storage screen.
  final ExternalRepository? external;

  /// File requests. If set, shows "Request files" and "My requests".
  final FileRequestsRepository? requests;

  /// Encrypted vault. If set, shows "Vault".
  final VaultRepository? vault;

  /// Server network (admin), on the Storage screen.
  final NetworkRepository? network;

  /// Disk health (admin), on the Storage screen.
  final HealthRepository? health;
  final UpdatesRepository? updates;

  /// Off-site server backup (admin), on the Storage screen.
  final ServerBackupRepository? serverBackup;

  /// Remote access (admin), on the Storage screen.
  final AccessRepository? access;

  /// Disks and redundancy (admin), on the Storage screen.
  final DisksRepository? disks;

  /// Game disk (admin), on the Storage screen.
  final GameDiskRepository? games;

  /// Invites for new accounts (admin), in the More tab.
  final InvitesRepository? invites;

  /// Change the account password / email, in "My account".
  final Future<void> Function(String current, String newPassword)?
  onChangePassword;
  final Future<void> Function(String current, String email)? onChangeEmail;
  final LegalLoader? legal;
  final Future<void> Function(BuildContext context)? onExport;
  final Future<void> Function()? onLogoutOthers;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> with ActionLock {
  /// Main navigation tab (bottom bar / side rail).
  _HomeTab _tab = _HomeTab.files;

  /// Tabs already opened: the others are only built when opened.
  final Set<_HomeTab> _visited = {_HomeTab.files};

  /// Every time "Recents" is opened, the list is fetched again.
  int _recentRound = 0;

  Space _space = Space.personal;

  /// "Shared with me" tab: folders other people shared with me.
  bool _incoming = false;
  Future<List<FolderShare>>? _incomingShares;

  /// Open shared folder (and the repository working inside it).
  FolderShare? _share;
  FilesRepository? _shareFiles;

  FilesRepository get _files => _shareFiles ?? widget.files;

  /// Last list seen for each folder: when returning to a folder it is shown immediately,
  /// while the fresh list loads in the background (instead of the spinner).
  final Map<String, List<FileEntry>> _folderCache = {};

  String get _folderKey => '${_space.name}|${_share?.id}|$_path';

  /// The folder of the list currently on screen. The cache is only used when changing folders:
  /// when reloading the same one (after deleting, renaming...) we wait for the new list.
  String? _shownKey;

  /// Favorites ("space:path"), to show the star in the list.
  Set<String> _favoriteKeys = {};

  bool _isFavorite(FileEntry e) =>
      !_incoming && _favoriteKeys.contains(favoriteKey(_space, e.path));

  Future<void> _loadFavorites() async {
    final repo = widget.favorites;
    if (repo == null) return;
    try {
      final list = await repo.favorites();
      if (!mounted) return;
      setState(() => _favoriteKeys = {for (final f in list) f.key});
    } on ApiException {
      // Without favorites there's no star; not worth bothering the user with an error.
    }
  }

  Future<void> _toggleFavorite(FileEntry e) async {
    final repo = widget.favorites!;
    final was = _isFavorite(e);
    final key = favoriteKey(_space, e.path);
    // The star changes immediately (without waiting for the server); reverts if the request fails.
    setState(() => was ? _favoriteKeys.remove(key) : _favoriteKeys.add(key));
    try {
      if (was) {
        await repo.remove(_space, e.path);
      } else {
        await repo.add(_space, e.path);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              was
                  ? context.l10n.favoriteRemoved(e.name)
                  : context.l10n.favoriteAdded(e.name),
            ),
          ),
        );
    } on ApiException catch (err) {
      if (mounted) {
        setState(
          () => was ? _favoriteKeys.add(key) : _favoriteKeys.remove(key),
        );
      }
      _showError(err);
    }
  }

  /// "Quick access": recents and favorites. Choosing one opens its containing folder.
  /// An item tapped in the "Recents" tab: go back to Files and open the folder
  /// (or the folder containing the file).
  void _openSpacedEntry(SpacedEntry item) {
    _loadFavorites();
    setState(() {
      _tab = _HomeTab.files;
      _incoming = false;
      _share = null;
      _shareFiles = null;
      _clipboard = null;
      _space = item.space;
      _path = item.entry.isFolder ? item.entry.path : item.entry.parentFolder;
      _exitSelection();
      _load();
    });
  }

  /// In a view-only shared folder nothing is uploaded or created.
  bool get _readOnly => _incoming && !(_share?.canEdit ?? false);

  /// At the top level: neither inside a folder nor inside a shared folder.
  bool get _atTop => _path.isEmpty && _share == null;
  String _path = ''; // '' = space root
  double? _uploadProgress; // null = no upload in progress
  double? _downloadProgress; // null = no transfer in progress
  TransferStats?
  _transfer; // speed and time remaining of the current upload/download
  late Future<List<FileEntry>> _entries;

  FileSort _sort = const FileSort();
  ViewMode _view = ViewMode.details;

  /// Selection mode (checkboxes on each row) and selected paths.
  bool _selecting = false;
  final _selected = <String>{};

  /// Entries currently shown (already sorted), for "Select all".
  List<FileEntry> _visible = const [];

  /// Search: box open, current text and whether the server truncated the results.
  bool _searchOpen = false;
  final _searchText = TextEditingController();
  Timer? _searchDebounce;
  bool _truncated = false;

  String get _query => _searchText.text.trim();
  bool get _showingResults => _searchOpen && _query.isNotEmpty;

  /// Full-text search (only in the user's own personal or shared space).
  bool get _canSearchContent => !_incoming && _share == null;
  Future<List<ContentHit>>? _contentHits;

  @override
  void dispose() {
    _stopDrops?.call();
    _searchDebounce?.cancel();
    _searchText.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() {
      _searchOpen = true;
      _exitSelection();
    });
    // Brings the document text index up to date while typing (only reads what changed).
    if (_canSearchContent) _files.scanContent(_space).ignore();
  }

  /// "Inside files" result: opens the containing folder.
  void _openContentHit(ContentHit hit) => setState(() {
    _searchDebounce?.cancel();
    _searchOpen = false;
    _searchText.clear();
    _path = hit.folder;
    _load();
  });

  void _closeSearch() => setState(() {
    _searchDebounce?.cancel();
    _searchOpen = false;
    _searchText.clear();
    _load();
  });

  /// Waits for typing to stop (300 ms) before querying the server.
  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(_load);
    });
  }

  /// Copied/cut items waiting for "Paste here" (as in Explorer).
  _Clipboard? _clipboard;
  bool _pasting = false;

  /// Web: browser pickers and drag-and-drop (null on mobile).
  BrowserFiles? _browser;

  /// "Upload folder" (web and Android; null where unavailable).
  FolderPicker? _folders;
  void Function()? _stopDrops;

  /// Files are being dragged over the page.
  bool _dragOver = false;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
    _load();
    _browser = widget.browserFiles ?? createBrowserFiles();
    _folders = widget.folderPicker ?? _browser ?? createAndroidFolderPicker();
    _stopDrops = _browser?.listenForDrops(
      onDragOver: _onDragOver,
      onDrop: _onDrop,
    );
  }

  void _load() {
    if (_incoming && _share == null) {
      _incomingShares = widget.shares!.incoming()..ignore();
      _entries = Future.value(const <FileEntry>[]);
      return;
    }
    _contentHits = _showingResults && _canSearchContent
        ? (_files.searchContent(_space, _query, _path)..ignore())
        : null;
    if (_showingResults) {
      _entries = _files.search(_space, _path, _query).then((r) {
        _truncated = r.truncated;
        return r.entries;
      });
    } else {
      _truncated = false;
      final key = _folderKey;
      _entries = _files.list(_space, _path).then((entries) {
        _folderCache[key] = entries;
        return entries;
      });
    }
    // The error is shown by the FutureBuilder; this only prevents Flutter from treating it
    // as an "uncaught error" if the request fails before the next frame.
    _entries.ignore();
  }

  Future<void> _refresh() async {
    setState(_load);
    await _entries;
  }

  void _open(String path) => setState(() {
    _searchDebounce?.cancel();
    _searchOpen = false;
    _searchText.clear();
    _path = path;
    _exitSelection();
    _load();
  });

  void _exitSelection() {
    _selecting = false;
    _selected.clear();
  }

  void _toggleSelected(FileEntry entry) => setState(() {
    if (!_selected.remove(entry.path)) _selected.add(entry.path);
  });

  void _toggleSelectAll() => setState(() {
    if (_selected.length == _visible.length) {
      _selected.clear();
    } else {
      _selected.addAll(_visible.map((e) => e.path));
    }
  });

  /// Copy (or cut, [move] = true) the items to paste in another folder.
  void _toClipboard(List<FileEntry> entries, {required bool move}) {
    if (entries.isEmpty) return;
    setState(() {
      _clipboard = _Clipboard(
        move: move,
        space: _space,
        paths: [for (final e in entries) e.path],
      );
      _exitSelection();
    });
  }

  Future<void> _paste() => runLocked('paste', () async {
    final clip = _clipboard;
    if (clip == null) return;
    setState(() => _pasting = true);
    try {
      await _files.transfer(
        move: clip.move,
        from: clip.space,
        paths: clip.paths,
        toSpace: _space,
        toPath: _path,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            clip.move
                ? context.l10n.itemsMoved(clip.paths.length)
                : context.l10n.itemsCopied(clip.paths.length),
          ),
        ),
      );
      // Cut + paste empties the clipboard; copy allows pasting again.
      if (clip.move) setState(() => _clipboard = null);
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _pasting = false);
    }
  });

  Future<void> _rename(FileEntry entry) => runLocked('rename', () async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(entry: entry),
    );
    if (name == null || name.trim().isEmpty || name.trim() == entry.name) {
      return;
    }
    try {
      await _files.rename(_space, entry.path, name.trim());
      setState(_exitSelection);
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    }
  });

  List<FileEntry> get _selectedEntries =>
      _visible.where((e) => _selected.contains(e.path)).toList();

  Future<void> _openTrash() async {
    final restored = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TrashScreen(trash: widget.trash!, space: _space),
      ),
    );
    if (restored == true) await _refresh();
  }

  void _goUp() {
    if (_path.isEmpty && _share != null) return _leaveShare();
    final i = _path.lastIndexOf('/');
    _open(i < 0 ? '' : _path.substring(0, i));
  }

  /// Tabs: 'personal', 'shared' or 'incoming' ("Shared with me").
  void _selectTab(String tab) {
    if (tab == 'incoming') {
      setState(() {
        _incoming = true;
        _share = null;
        _shareFiles = null;
        _space = Space.personal;
        _path = '';
        _clipboard = null;
        _exitSelection();
        _load();
      });
      return;
    }
    // Copying from a shared folder and pasting into my spaces (or vice versa) isn't
    // possible yet: the paths are relative to different roots.
    if (_incoming) _clipboard = null;
    _incoming = false;
    _share = null;
    _shareFiles = null;
    _switchSpace(tab == 'shared' ? Space.shared : Space.personal);
  }

  void _enterShare(FolderShare share) => setState(() {
    _share = share;
    _shareFiles = widget.files.forShare(share.id, disk: share.isDisk);
    _path = '';
    _clipboard = null;
    _exitSelection();
    _load();
  });

  void _leaveShare() => setState(() {
    _share = null;
    _shareFiles = null;
    _path = '';
    _clipboard = null;
    _exitSelection();
    _load();
  });

  Future<void> _leaveIncomingShare(FolderShare share) => runLocked(
    'leaveIncomingShare',
    () async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.l10n.leaveFolderTitle),
          content: Text(context.l10n.leaveFolderText(share.name, share.owner)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.cancel),
            ),
            FilledButton(
              style: destructiveButtonStyle(context),
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l10n.leave),
            ),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await widget.shares!.remove(share.id);
        setState(_load);
      } on ApiException catch (e) {
        _showError(e);
      }
    },
  );

  void _switchSpace(Space space) => setState(() {
    _space = space;
    _path = '';
    _exitSelection();
    _load();
  });

  void _showError(Object error) {
    final message = friendlyError(error);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createFolder() => runLocked('createFolder', () async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NewFolderDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await _files.createFolder(space: _space, path: _path, name: name.trim());
      await _refresh();
    } on ApiException catch (e) {
      _showError(e);
    }
  });

  /// "Upload": picks files and uploads them to the current folder.
  Future<void> _upload() => runLocked('upload', () async {
    // On the web, the browser's own picker is used: it reads files in chunks (the
    // file_picker one loaded each whole file into memory, up to 2 GB).
    final browser = _browser;
    if (browser != null) {
      final pick = await browser.pickFiles();
      if (pick == null || pick.isEmpty) return; // cancelled
      return _uploadPick(pick);
    }

    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return; // cancelled
    final List<UploadItem> items;
    try {
      // XFile works on mobile and in the browser (the browser has no paths).
      items = [for (final f in picked) await UploadItem.fromXFile(f.xFile)];
    } catch (e) {
      _showError(strings.cantReadPicked(friendlyError(e)));
      return;
    }
    await _uploadItems(items);
  });

  /// "Upload folder" (web and Android): the chosen folder goes with all its subfolders.
  Future<void> _uploadFolder() => runLocked('uploadFolder', () async {
    final FolderPick? pick;
    try {
      pick = await _folders!.pickFolder();
    } on PlatformException catch (e) {
      _showError(strings.cantReadFolder(friendlyError(e)));
      return;
    }
    if (pick == null || pick.isEmpty) return; // cancelled
    await _uploadPick(pick);
  });

  static String _describeReadError(Object e) => switch (e) {
    LocalReadException(name: final String name) => strings.errorReadFile(name),
    LocalReadException() => strings.errorReadFolder,
    _ => friendlyError(e),
  };

  /// The screen is visible (nothing on top of it, e.g. the Trash).
  bool get _isVisible => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  void _onDragOver(bool over) {
    final show = over && _isVisible;
    if (mounted && show != _dragOver) setState(() => _dragOver = show);
  }

  /// Files or folders dropped on the page: they go to the current folder.
  Future<void> _onDrop(Future<FolderPick> dropped) async {
    if (!_isVisible) {
      dropped.ignore();
      return;
    }
    final FolderPick pick;
    try {
      pick = await dropped;
    } catch (e) {
      _showError(strings.cantReadDropped(_describeReadError(e)));
      return;
    }
    if (pick.isEmpty) return;
    await _uploadPick(pick);
  }

  Future<void> _uploadPick(FolderPick pick) => _uploadItems([
    for (final f in pick.files) UploadItem.fromLocalFile(f),
  ], emptyFolders: pick.emptyFolders);

  /// Uploads [items] to the current folder (each to its subfolder) and creates the
  /// [emptyFolders], which uploading the files doesn't create by itself.
  Future<void> _uploadItems(
    List<UploadItem> items, {
    List<String> emptyFolders = const [],
  }) async {
    if (_uploadProgress != null) {
      _showError(context.l10n.uploadBusy);
      return;
    }
    // Files whose name already exists here: replace (the previous version is kept) or
    // keep both ("name (1)"). Disk folders have no versions.
    if (!(_share?.isDisk ?? false)) {
      final existing = {
        for (final e in _visible)
          if (!e.isFolder) e.name,
      };
      final clashes = items
          .where((i) => i.folder.isEmpty && existing.contains(i.name))
          .toList();
      if (clashes.isNotEmpty) {
        final choice = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.l10n.replaceTitle),
            content: Text(
              context.l10n.replaceText(
                clashes.length,
                clashes.map((c) => c.name).take(5).join(', '),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l10n.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'keep'),
                child: Text(context.l10n.replaceKeepBoth),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, 'replace'),
                child: Text(context.l10n.replaceReplace),
              ),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        if (choice == 'replace') {
          items = [
            for (final i in items) clashes.contains(i) ? i.replacing() : i,
          ];
        }
      }
    }
    setState(() {
      _uploadProgress = 0;
      _transfer = TransferStats();
    });
    var uploaded = 0;
    var foldersCreated = 0;
    final failures = <UploadFailure>[];
    try {
      if (items.isNotEmpty) {
        final report = await _files.uploadItems(
          space: _space,
          path: _path,
          items: items,
          onBytes: (done, total) {
            _transfer?.update(done, total);
            if (mounted) {
              setState(() => _uploadProgress = total > 0 ? done / total : null);
            }
          },
          onFileUploaded: () => uploaded++,
        );
        failures.addAll(report.failures);
      }
      for (final folder in emptyFolders) {
        final i = folder.lastIndexOf('/');
        try {
          await _files.createFolder(
            space: _space,
            path: _joinPath(_path, i < 0 ? '' : folder.substring(0, i)),
            name: folder.substring(i + 1),
          );
          foldersCreated++;
        } on ApiException catch (e) {
          // Already existing is fine: the files are merged into the existing folder.
          if (e.code != 'ALREADY_EXISTS') {
            failures.add(UploadFailure(folder, e.message));
          }
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_uploadSummary(uploaded, foldersCreated, failures)),
        ),
      );
    } on ApiException catch (e) {
      _showError(e);
    } catch (e) {
      _showError(context.l10n.cantUpload(friendlyError(e)));
    } finally {
      if (mounted) {
        setState(() {
          _uploadProgress = null;
          _transfer = null;
        });
        // Reload if something changed, even if the upload stopped midway.
        if (uploaded > 0 || foldersCreated > 0) await _refresh();
      }
    }
  }

  /// E.g. "12 ficheiro(s) enviado(s) · 1 com erro: "a/con.txt" (Nome inválido)".
  static String _uploadSummary(
    int uploaded,
    int folders,
    List<UploadFailure> failures,
  ) {
    final parts = <String>[
      if (uploaded > 0 || (folders == 0 && failures.isEmpty))
        strings.filesUploaded(uploaded),
      if (folders > 0) strings.emptyFoldersCreated(folders),
    ];
    if (failures.isNotEmpty) {
      final first = failures.first;
      final more = failures.length > 1
          ? strings.andMore(failures.length - 1)
          : '';
      parts.add(
        strings.uploadErrors(failures.length, first.path, first.message, more),
      );
    }
    return parts.join(' · ');
  }

  static String _joinPath(String a, String b) =>
      a.isEmpty ? b : (b.isEmpty ? a : '$a/$b');

  /// Tapping a row: opens the folder, shows the image or plays the video.
  Future<void> _openEntry(FileEntry entry) async {
    if (entry.isFolder) return _open(entry.path);
    if (!MediaViewerScreen.canShow(entry)) return;
    // Swipe between the folder's photos, videos and PDFs, in the order they appear.
    final items = _visible.where(MediaViewerScreen.canShow).toList();
    final index = items.indexWhere((e) => e.path == entry.path);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaViewerScreen(
          entries: items,
          initialIndex: index < 0 ? 0 : index,
          resolve: _viewSource,
          onDownload: _download,
        ),
      ),
    );
  }

  /// URL to view a file. In the browser the player can't send the token in a
  /// header: a signed link is used (for this file only, 15 min). On mobile
  /// the header is used.
  Future<ViewSource> _viewSource(FileEntry entry) async {
    if (!kIsWeb) {
      return (
        url: _files.viewUrl(_space, entry.path),
        headers: _files.authHeaders,
      );
    }
    final access = await _files.fileAccess(_space, entry.path);
    return (
      url: _files.viewUrl(_space, entry.path, access: access),
      headers: const <String, String>{},
    );
  }

  /// Long press on a row: actions menu.
  Future<void> _showActions(FileEntry entry) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      // With many actions, the menu scrolls instead of being cut off on small screens.
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry.isFolder)
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: Text(context.l10n.downloadZip),
                  onTap: () => Navigator.pop(context, 'zip'),
                ),
              if (!entry.isFolder)
                ListTile(
                  leading: const Icon(Icons.download),
                  title: Text(context.l10n.downloadNamed(entry.name)),
                  onTap: () => Navigator.pop(context, 'download'),
                ),
              if (widget.favorites != null && !_incoming)
                ListTile(
                  leading: Icon(
                    _isFavorite(entry) ? Icons.star : Icons.star_border,
                  ),
                  title: Text(
                    _isFavorite(entry)
                        ? context.l10n.favoriteRemove
                        : context.l10n.favoriteAdd,
                  ),
                  onTap: () => Navigator.pop(context, 'favorite'),
                ),
              if (widget.shares != null &&
                  entry.isFolder &&
                  !_incoming &&
                  _space == Space.personal)
                ListTile(
                  leading: const Icon(Icons.person_add),
                  title: Text(context.l10n.shareWithPeople),
                  onTap: () => Navigator.pop(context, 'people'),
                ),
              if (widget.requests != null && !_incoming && entry.isFolder)
                ListTile(
                  leading: const Icon(Icons.move_to_inbox),
                  title: Text(context.l10n.requestMenu),
                  onTap: () => Navigator.pop(context, 'request'),
                ),
              if (widget.links != null && !_incoming)
                ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(context.l10n.shareLink),
                  onTap: () => Navigator.pop(context, 'link'),
                ),
              if (!entry.isFolder && !(_share?.isDisk ?? false))
                ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(context.l10n.versionsMenu),
                  onTap: () => Navigator.pop(context, 'versions'),
                ),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: Text(context.l10n.rename),
                onTap: () => Navigator.pop(context, 'rename'),
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: Text(context.l10n.copy),
                onTap: () => Navigator.pop(context, 'copy'),
              ),
              ListTile(
                leading: const Icon(Icons.content_cut),
                title: Text(context.l10n.cut),
                onTap: () => Navigator.pop(context, 'cut'),
              ),
              ListTile(
                leading: const Icon(Icons.check_box_outlined),
                title: Text(context.l10n.select),
                onTap: () => Navigator.pop(context, 'select'),
              ),
              // The destructive action is set apart, at the end and in red.
              const Divider(),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                iconColor: Theme.of(context).colorScheme.error,
                textColor: Theme.of(context).colorScheme.error,
                title: Text(context.l10n.deleteNamed(entry.name)),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'download') await _download(entry);
    if (action == 'zip') await _downloadZip([entry]);
    if (action == 'delete') await _delete([entry]);
    if (action == 'rename') await _rename(entry);
    if (action == 'request' && mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => CreateRequestDialog(
          requests: widget.requests!,
          space: _space,
          path: entry.path,
          folderName: entry.name,
        ),
      );
    }
    if (action == 'versions' && mounted) {
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => VersionsScreen(
            files: _files,
            space: _space,
            entry: entry,
            readOnly: _readOnly,
          ),
        ),
      );
      if (changed ?? false) await _refresh();
    }
    if (action == 'favorite') await _toggleFavorite(entry);
    if (action == 'people' && mounted) {
      await SharePeopleDialog.show(
        context,
        shares: widget.shares!,
        folder: entry,
      );
    }
    if (action == 'link' && mounted) {
      await ShareLinkDialog.show(
        context,
        links: widget.links!,
        space: _space,
        entry: entry,
      );
    }
    if (action == 'copy') _toClipboard([entry], move: false);
    if (action == 'cut') _toClipboard([entry], move: true);
    if (action == 'select') {
      setState(() {
        _selecting = true;
        _selected.add(entry.path);
      });
    }
  }

  /// Save limit: the system "Save as" dialog receives the file in
  /// memory, so very large files could crash the app.
  static const _maxSaveBytes = 300 * 1024 * 1024;

  /// Downloads to a temp folder (with progress) and opens the system "Save as",
  /// where the user picks the folder (Downloads by default).
  /// Downloads [entries] (files and folders) as a single server-generated ZIP.
  Future<void> _downloadZip(List<FileEntry> entries) =>
      runLocked('downloadZip', () async {
        final paths = [for (final e in entries) e.path];
        final name = FilesRepository.zipName(entries);
        if (kIsWeb) {
          try {
            final access = await _files.zipAccess(_space, paths);
            startBrowserDownload(
              _files.zipUrl(_space, paths, access: access),
              name,
            );
            if (_selecting) setState(_exitSelection);
          } on ApiException catch (e) {
            _showError(e);
          }
          return;
        }
        final tempDir = await Directory.systemTemp.createTemp('meu-cloud-');
        final tempFile = File('${tempDir.path}/$name');
        setState(() {
          _downloadProgress = null;
          _transfer = TransferStats();
        });
        try {
          await _files.downloadZip(
            space: _space,
            paths: paths,
            savePath: tempFile.path,
            onBytes: (done, total) => _transfer?.update(done, total),
          );
          if (await tempFile.length() > _maxSaveBytes) {
            _showError(strings.zipTooBig);
            return;
          }
          final saved = await FilePicker.saveFile(
            fileName: name,
            bytes: await tempFile.readAsBytes(),
            mimeType: 'application/zip',
          );
          if (saved != null && mounted) {
            if (_selecting) setState(_exitSelection);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.l10n.savedNamed(name))),
            );
          }
        } on ApiException catch (e) {
          _showError(e);
        } finally {
          if (mounted) setState(() => _transfer = null);
          await tempDir.delete(recursive: true).catchError((_) => tempDir);
        }
      });

  Future<void> _download(FileEntry entry) => runLocked('download', () async {
    // In the browser, the browser itself downloads (no size limit).
    if (kIsWeb) {
      try {
        final access = await _files.fileAccess(_space, entry.path);
        startBrowserDownload(
          _files.downloadUrl(_space, entry.path, access: access),
          entry.name,
        );
      } on ApiException catch (e) {
        _showError(e);
      }
      return;
    }
    if ((entry.size ?? 0) > _maxSaveBytes) {
      _showError(context.l10n.fileTooBig);
      return;
    }
    final tempDir = await Directory.systemTemp.createTemp('meu-cloud-');
    final tempFile = File('${tempDir.path}/${entry.name}');
    setState(() {
      _downloadProgress = 0;
      _transfer = TransferStats();
    });
    try {
      await _files.download(
        space: _space,
        path: entry.path,
        savePath: tempFile.path,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
        onBytes: (done, total) => _transfer?.update(done, total),
      );
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _transfer = null;
        });
      }
      final saved = await FilePicker.saveFile(
        fileName: entry.name,
        bytes: await tempFile.readAsBytes(),
        mimeType: entry.mimeType ?? 'application/octet-stream',
      );
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.savedNamed(entry.name))),
        );
      }
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _transfer = null;
        });
      }
      await tempDir.delete(recursive: true).catchError((_) => tempDir);
    }
  });

  /// Confirms and moves [entries] to the Trash. Warns when folders have content.
  Future<void> _delete(List<FileEntry> entries) =>
      runLocked('delete', () async {
        if (entries.isEmpty) return;
        final nonEmpty = entries.where((e) => e.isNonEmptyFolder).toList();
        final forever = _share?.isDisk ?? false;
        final String what;
        if (entries.length == 1) {
          final e = entries.single;
          what = e.isFolder
              ? (forever
                    ? context.l10n.folderWillBeDeleted(e.name)
                    : context.l10n.folderGoesToTrash(e.name))
              : (forever
                    ? context.l10n.itemWillBeDeleted(e.name)
                    : context.l10n.itemGoesToTrash(e.name));
        } else {
          what = forever
              ? context.l10n.itemsWillBeDeleted(entries.length)
              : context.l10n.itemsGoToTrash(entries.length);
        }
        final warning = nonEmpty.isEmpty
            ? null
            : nonEmpty.length == 1
            ? context.l10n.folderHasItems(
                nonEmpty.single.name,
                nonEmpty.single.itemCount ?? 0,
              )
            : context.l10n.foldersHaveItems(
                nonEmpty.length,
                nonEmpty.map((e) => e.name).join(', '),
              );

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: warning == null
                ? null
                : Icon(
                    Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
            title: Text(context.l10n.deleteConfirm),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(what),
                if (warning != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    warning,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  _share?.isDisk ?? false
                      ? context.l10n.deleteOnDiskForever
                      : context.l10n.deleteGoesToTrash,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(context.l10n.cancel),
              ),
              FilledButton(
                style: destructiveButtonStyle(context),
                onPressed: () => Navigator.pop(context, true),
                child: Text(context.l10n.delete),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        try {
          if (entries.length == 1) {
            await _files.delete(_space, entries.single.path);
          } else {
            await _files.trashMany(_space, [for (final e in entries) e.path]);
          }
          setState(_exitSelection);
          await _refresh();
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _share?.isDisk ?? false
                    ? (entries.length == 1
                          ? context.l10n.itemDeletedForever(entries.single.name)
                          : context.l10n.itemsDeletedForever(entries.length))
                    : entries.length == 1
                    ? context.l10n.itemWentToTrash(entries.single.name)
                    : context.l10n.itemsWentToTrash(entries.length),
              ),
              action: widget.trash == null || (_share?.isDisk ?? false)
                  ? null
                  : SnackBarAction(
                      label: context.l10n.viewTrash,
                      onPressed: _openTrash,
                    ),
            ),
          );
        } on ApiException catch (e) {
          _showError(e);
        }
      });

  /// E.g. "A enviar · 45% · 12,3 MB/s · faltam 20 s".
  static String _transferText(TransferStats t, {required bool upload}) {
    final parts = [upload ? strings.uploading : strings.downloading];
    final fraction = t.fraction;
    if (fraction != null) parts.add('${(fraction * 100).round()}%');
    if (t.bytesPerSecond > 0) parts.add(formatSpeed(t.bytesPerSecond));
    final remaining = t.remaining;
    if (remaining != null) {
      parts.add(strings.timeLeft(formatRemaining(remaining)));
    }
    return parts.join(' · ');
  }

  /// Toolbar actions in selection mode.
  List<Widget> _selectionActions() {
    final all = _visible.isNotEmpty && _selected.length == _visible.length;
    return [
      IconButton(
        icon: Icon(all ? Icons.deselect : Icons.select_all),
        tooltip: all ? context.l10n.deselectAll : context.l10n.selectAll,
        onPressed: _toggleSelectAll,
      ),
      IconButton(
        icon: const Icon(Icons.drive_file_rename_outline),
        tooltip: context.l10n.rename,
        // As in Explorer: only with a single item selected.
        onPressed: _selected.length == 1
            ? () => _rename(_selectedEntries.single)
            : null,
      ),
      IconButton(
        icon: const Icon(Icons.copy),
        tooltip: context.l10n.copy,
        onPressed: _selected.isEmpty
            ? null
            : () => _toClipboard(_selectedEntries, move: false),
      ),
      IconButton(
        icon: const Icon(Icons.content_cut),
        tooltip: context.l10n.cut,
        onPressed: _selected.isEmpty
            ? null
            : () => _toClipboard(_selectedEntries, move: true),
      ),
      IconButton(
        icon: const Icon(Icons.archive_outlined),
        tooltip: context.l10n.downloadZipShort,
        onPressed: _selected.isEmpty || isRunning('downloadZip')
            ? null
            : () => _downloadZip(_selectedEntries),
      ),
      IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: context.l10n.deleteSelected,
        onPressed: _selected.isEmpty || isRunning('delete')
            ? null
            : () => _delete(_selectedEntries),
      ),
    ];
  }

  void _openStorage() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StorageScreen(
        storage: widget.storage!,
        isAdmin: widget.user.isAdmin,
        external: widget.external,
        network: widget.network,
        health: widget.health,
        serverBackup: widget.serverBackup,
        access: widget.access,
        disks: widget.disks,
        games: widget.games,
      ),
    ),
  );

  // Analysis of the current location (space, shared folder or disk folder).
  bool get _canAnalyse => !(_incoming && _share == null);
  void _openAnalysis() => Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) => SpaceAnalysisScreen(
            files: _files,
            space: _space,
            permanentDelete: _share?.isDisk ?? false,
            readOnly: _readOnly,
          ),
        ),
      )
      .then((_) => _refresh());

  void _openVault() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => VaultScreen(vault: widget.vault!)),
  );

  void _openAccount() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AccountScreen(
        user: widget.user,
        onDeleteAccount: widget.onDeleteAccount!,
        onChangePassword: widget.onChangePassword,
        onChangeEmail: widget.onChangeEmail,
        legal: widget.legal,
        onExport: widget.onExport,
        onLogoutOthers: widget.onLogoutOthers,
        language: widget.language,
        theme: widget.theme,
      ),
    ),
  );

  void _openInvites() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => InvitesScreen(invites: widget.invites!),
    ),
  );

  void _openRequests() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MyRequestsScreen(requests: widget.requests!),
    ),
  );

  void _openLinks() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MyLinksScreen(links: widget.links!),
    ),
  );

  void _openBackup() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BackupScreen(backup: widget.backup!),
    ),
  );

  /// Normal toolbar actions. On narrow screens (mobile), the less used ones go
  /// into a "More options" menu so they aren't cut off.
  List<Widget> _normalActions(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final sortMenu = PopupMenuButton<Object>(
      icon: const Icon(Icons.sort),
      tooltip: context.l10n.sort,
      onSelected: (value) => setState(() {
        if (value is SortField) {
          _sort = FileSort(field: value, ascending: _sort.ascending);
        }
        if (value is bool) {
          _sort = FileSort(field: _sort.field, ascending: value);
        }
      }),
      itemBuilder: (_) => [
        for (final f in SortField.values)
          CheckedPopupMenuItem(
            value: f,
            checked: _sort.field == f,
            child: Text(f.label),
          ),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
          value: true,
          checked: _sort.ascending,
          child: Text(context.l10n.ascending),
        ),
        CheckedPopupMenuItem(
          value: false,
          checked: !_sort.ascending,
          child: Text(context.l10n.descending),
        ),
      ],
    );
    final viewMenu = PopupMenuButton<ViewMode>(
      icon: Icon(_view.isGrid ? Icons.grid_view : Icons.view_list),
      tooltip: context.l10n.view,
      onSelected: (v) => setState(() => _view = v),
      itemBuilder: (_) => [
        for (final v in ViewMode.values)
          CheckedPopupMenuItem(
            value: v,
            checked: _view == v,
            child: Text(v.label),
          ),
      ],
    );

    // Folder actions only: the rest of the app is in the navigation (Photos, Recents, More).
    // On mobile, the less used ones go into "More options" (Hick's law).
    final actions = <Widget>[
      // Photos pending upload stay visible (only shown while there is unfinished work).
      if (widget.backup != null)
        BackupIndicator(backup: widget.backup!, onOpen: _openBackup),
      // Admin: a new server version is available (the server checks on its own once a day).
      if (widget.user.isAdmin && widget.updates != null)
        UpdateIndicator(
          key: _updateIndicator,
          updates: widget.updates!,
          onOpen: _openUpdates,
        ),
      if (!narrow)
        IconButton(
          icon: const Icon(Icons.create_new_folder),
          tooltip: context.l10n.newFolder,
          onPressed: _readOnly || isRunning('createFolder')
              ? null
              : _createFolder,
        ),
      if (_folders != null && !narrow)
        IconButton(
          icon: const Icon(Icons.drive_folder_upload),
          tooltip: context.l10n.uploadFolder,
          onPressed: _uploadProgress == null ? _uploadFolder : null,
        ),
      IconButton(
        icon: const Icon(Icons.search),
        tooltip: context.l10n.search,
        onPressed: _openSearch,
      ),
      if (!narrow)
        IconButton(
          icon: const Icon(Icons.checklist),
          tooltip: context.l10n.select,
          onPressed: () => setState(() => _selecting = true),
        ),
      sortMenu,
      viewMenu,
      if (narrow)
        PopupMenuButton<String>(
          tooltip: context.l10n.moreOptions,
          onSelected: (v) {
            if (v == 'new-folder') _createFolder();
            if (v == 'upload-folder') _uploadFolder();
            if (v == 'select') setState(() => _selecting = true);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'new-folder',
              enabled: !_readOnly && !isRunning('createFolder'),
              child: ListTile(
                leading: const Icon(Icons.create_new_folder),
                title: Text(context.l10n.newFolder),
              ),
            ),
            if (_folders != null)
              PopupMenuItem(
                value: 'upload-folder',
                enabled: _uploadProgress == null,
                child: ListTile(
                  leading: const Icon(Icons.drive_folder_upload),
                  title: Text(context.l10n.uploadFolder),
                ),
              ),
            PopupMenuItem(
              value: 'select',
              child: ListTile(
                leading: const Icon(Icons.checklist),
                title: Text(context.l10n.select),
              ),
            ),
          ],
        ),
    ];
    return actions;
  }

  /// The list in the chosen view (details, list or icons).
  Widget _buildEntries(BuildContext context, List<FileEntry> entries) {
    void tap(FileEntry e) => _selecting ? _toggleSelected(e) : _openEntry(e);
    void more(FileEntry e) => _showActions(e);

    if (_view.isGrid) {
      final large = _view == ViewMode.largeIcons;
      return GridView.builder(
        padding: const EdgeInsets.all(8),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: large ? 220 : 130,
          childAspectRatio: 0.8,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: entries.length,
        itemBuilder: (context, i) => _EntryGridTile(
          entry: entries[i],
          thumbnail: FileThumbnail(
            entry: entries[i],
            space: _space,
            files: _files,
            size: large ? 170 : 90,
            thumbnailSize: large ? 512 : 256,
          ),
          selecting: _selecting,
          selected: _selected.contains(entries[i].path),
          onTap: () => tap(entries[i]),
          onLongPress: () => more(entries[i]),
        ),
      );
    }

    final wide = MediaQuery.sizeOf(context).width >= 600;
    // In search results, each item's location is shown (no columns).
    final searching = _showingResults;
    final table = _view == ViewMode.details && wide && !searching;
    final hits = searching ? _contentHits : null;
    return ListView.builder(
      itemCount:
          entries.length +
          (table ? 1 : 0) +
          (_truncated ? 1 : 0) +
          (hits != null ? 1 : 0),
      itemBuilder: (context, i) {
        if (hits != null &&
            i == entries.length + (table ? 1 : 0) + (_truncated ? 1 : 0)) {
          return ContentResults(hits: hits, onOpen: _openContentHit);
        }
        if (_truncated && i == entries.length + (table ? 1 : 0)) {
          return Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              context.l10n.searchMoreResults,
              textAlign: TextAlign.center,
            ),
          );
        }
        if (table && i == 0) {
          return _DetailsHeader(
            sort: _sort,
            selecting: _selecting,
            onSort: (f) => setState(() => _sort = _sort.toggle(f)),
          );
        }
        final e = entries[table ? i - 1 : i];
        return _EntryRow(
          entry: e,
          favorite: _isFavorite(e),
          view: _view,
          table: table,
          showLocation: searching,
          thumbnail: FileThumbnail(
            entry: e,
            space: _space,
            files: _files,
            size: _view == ViewMode.list ? 24 : 40,
          ),
          selecting: _selecting,
          selected: _selected.contains(e.path),
          onTap: () => tap(e),
          onLongPress: () => more(e),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Android "back" button: on another tab goes back to Files; in
      // Files goes up one folder instead of closing the app.
      canPop: _tab == _HomeTab.files && _atTop && !_selecting && !_searchOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != _HomeTab.files) {
          setState(() => _tab = _HomeTab.files);
        } else if (_selecting) {
          setState(_exitSelection);
        } else if (_searchOpen) {
          _closeSearch();
        } else {
          _goUp();
        }
      },
      child: _buildNavigation(context),
    );
  }

  List<_HomeTab> get _tabs => [
    _HomeTab.files,
    _HomeTab.photos,
    if (widget.favorites != null) _HomeTab.recent,
    _HomeTab.more,
  ];

  void _selectHomeTab(_HomeTab tab) => setState(() {
    if (tab == _HomeTab.recent) _recentRound++;
    _tab = tab;
    _visited.add(tab);
  });

  /// Bottom navigation bar (mobile) or side rail (wide screen, ≥ 600 px),
  /// with Files · Photos · Recents · More. Each tab keeps its own state.
  Widget _buildNavigation(BuildContext context) {
    final l = context.l10n;
    final tabs = _tabs;
    final index = tabs.indexOf(_tab).clamp(0, tabs.length - 1);
    (IconData, IconData, String) look(_HomeTab t) => switch (t) {
      _HomeTab.files => (Icons.folder_outlined, Icons.folder, l.navFiles),
      _HomeTab.photos => (
        Icons.photo_library_outlined,
        Icons.photo_library,
        l.photosTitle,
      ),
      _HomeTab.recent => (Icons.history, Icons.history, l.quickRecent),
      _HomeTab.more => (Icons.menu, Icons.menu, l.navMore),
    };
    final body = IndexedStack(
      index: index,
      children: [
        for (final t in tabs)
          _visited.contains(t)
              ? _buildTab(context, t)
              : const SizedBox.shrink(),
      ],
    );

    if (MediaQuery.sizeOf(context).width >= 600) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => _selectHomeTab(tabs[i]),
              destinations: [
                for (final t in tabs)
                  NavigationRailDestination(
                    icon: Icon(look(t).$1),
                    selectedIcon: Icon(look(t).$2),
                    label: Text(look(t).$3),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => _selectHomeTab(tabs[i]),
        destinations: [
          for (final t in tabs)
            NavigationDestination(
              icon: Icon(look(t).$1),
              selectedIcon: Icon(look(t).$2),
              label: look(t).$3,
            ),
        ],
      ),
    );
  }

  Widget _buildTab(BuildContext context, _HomeTab tab) => switch (tab) {
    _HomeTab.files => _buildFilesTab(context),
    // Photos from the open space (personal or shared; in "Shared with me", the personal ones).
    _HomeTab.photos => PhotosScreen(
      key: ValueKey(_photosSpace),
      files: widget.files,
      space: _photosSpace,
    ),
    _HomeTab.recent => QuickAccessScreen(
      key: ValueKey(_recentRound),
      favorites: widget.favorites!,
      onOpen: _openSpacedEntry,
    ),
    _HomeTab.more => _buildMore(context),
  };

  Space get _photosSpace => _incoming ? Space.personal : _space;

  /// "More" tab: the rest of the app, grouped (Sharing, Tools, Account).
  Widget _buildMore(BuildContext context) {
    final l = context.l10n;
    return MoreScreen(
      user: widget.user,
      sharing: [
        if (widget.links != null)
          MoreItem(icon: Icons.link, label: l.myLinksTitle, onTap: _openLinks),
        if (widget.requests != null)
          MoreItem(
            icon: Icons.move_to_inbox,
            label: l.myRequestsTitle,
            onTap: _openRequests,
          ),
      ],
      tools: [
        if (widget.backup != null)
          MoreItem(
            icon: Icons.backup,
            label: l.backupTitle,
            onTap: _openBackup,
          ),
        if (widget.vault != null)
          MoreItem(
            icon: Icons.enhanced_encryption,
            label: l.vaultTitle,
            onTap: _openVault,
          ),
        if (widget.trash != null)
          MoreItem(
            icon: Icons.delete_outline,
            label: l.trash,
            onTap: _openTrash,
          ),
        if (_canAnalyse)
          MoreItem(
            icon: Icons.donut_small,
            label: l.analysisOpen,
            onTap: _openAnalysis,
          ),
        if (widget.storage != null)
          MoreItem(
            icon: Icons.pie_chart,
            label: l.storageTitle,
            onTap: _openStorage,
          ),
      ],
      account: [
        MoreItem(
          icon: Icons.help_outline,
          label: l.onboardingHelp,
          onTap: _openTutorial,
        ),
        if (widget.onDeleteAccount != null)
          MoreItem(
            icon: Icons.manage_accounts,
            label: l.accountTitle,
            onTap: _openAccount,
          ),
        if (widget.user.isAdmin && widget.invites != null)
          MoreItem(
            icon: Icons.person_add,
            label: l.invitesTitle,
            onTap: _openInvites,
          ),
        if (widget.user.isAdmin && widget.storage != null)
          MoreItem(
            icon: Icons.settings,
            label: l.serverSettingsTitle,
            onTap: _openServerSettings,
          ),
      ],
      onLogout: widget.onLogout,
    );
  }

  /// Replay the welcome tutorial.
  void _openTutorial() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => OnboardingScreen(
        isAdmin: widget.user.isAdmin,
        photoBackup: widget.backup != null,
        onDone: () => Navigator.of(context).pop(),
      ),
    ),
  );

  final _updateIndicator = GlobalKey<UpdateIndicatorState>();

  /// From the toolbar notice: opens "Updates" and, on return, re-reads the status (the notice
  /// disappears if already updated).
  Future<void> _openUpdates() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UpdatesScreen(updates: widget.updates!),
      ),
    );
    await _updateIndicator.currentState?.refresh();
  }

  void _openServerSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ServerSettingsScreen(
        storage: widget.storage!,
        disks: widget.disks,
        external: widget.external,
        health: widget.health,
        serverBackup: widget.serverBackup,
        access: widget.access,
        network: widget.network,
        games: widget.games,
        updates: widget.updates,
      ),
    ),
  );

  /// The Files tab: the Explorer-style list, as always.
  Widget _buildFilesTab(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: context.l10n.cancelSelection,
                onPressed: () => setState(_exitSelection),
              )
            : _searchOpen
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: context.l10n.closeSearch,
                onPressed: _closeSearch,
              )
            : _atTop
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: _goUp,
              ),
        title: _searchOpen && !_selecting
            ? TextField(
                controller: _searchText,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: _path.isEmpty
                      ? context.l10n.searchEverywhere
                      : context.l10n.searchIn(_path.split('/').last),
                  border: InputBorder.none,
                ),
                onChanged: _onSearchChanged,
                onSubmitted: (_) {
                  _searchDebounce?.cancel();
                  setState(_load);
                },
              )
            : Text(
                _selecting
                    ? context.l10n.selectedCount(_selected.length)
                    : _path.isEmpty
                    ? (_share?.name ?? context.l10n.appTitle)
                    : _path.split('/').last,
              ),
        actions: _selecting
            ? _selectionActions()
            : _searchOpen
            ? [
                if (_query.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: context.l10n.clear,
                    onPressed: () => setState(() {
                      _searchText.clear();
                      _load();
                    }),
                  ),
                IconButton(
                  icon: const Icon(Icons.checklist),
                  tooltip: context.l10n.select,
                  onPressed: () => setState(() => _selecting = true),
                ),
              ]
            : _normalActions(context),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_transfer == null ? 60 : 80),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'personal',
                      label: Text(context.l10n.spacePersonal),
                      icon: Icon(Icons.person),
                    ),
                    ButtonSegment(
                      value: 'shared',
                      label: Text(context.l10n.spaceShared),
                      icon: Icon(Icons.group),
                    ),
                    if (widget.shares != null)
                      ButtonSegment(
                        value: 'incoming',
                        label: Text(context.l10n.spaceIncoming),
                        icon: Icon(Icons.folder_shared),
                      ),
                  ],
                  selected: {
                    _incoming
                        ? 'incoming'
                        : (_space == Space.shared ? 'shared' : 'personal'),
                  },
                  onSelectionChanged: (s) => _selectTab(s.first),
                ),
              ),
              if (_uploadProgress != null)
                LinearProgressIndicator(value: _uploadProgress)
              else if (_downloadProgress != null)
                LinearProgressIndicator(value: _downloadProgress),
              if (_transfer != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _transferText(_transfer!, upload: _uploadProgress != null),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _clipboard == null
          ? null
          : _ClipboardBar(
              clipboard: _clipboard!,
              busy: _pasting,
              onPaste: _paste,
              onCancel: () => setState(() => _clipboard = null),
            ),
      floatingActionButton: _readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: _uploadProgress == null ? _upload : null,
              icon: const Icon(Icons.upload),
              label: Text(context.l10n.upload),
            ),
      body: Stack(
        children: [
          Positioned.fill(
            child: _incoming && _share == null
                ? _buildIncoming()
                : _buildList(context),
          ),
          if (_dragOver)
            Positioned.fill(
              child: IgnorePointer(
                child: _DropOverlay(
                  target: _path.isNotEmpty
                      ? _path.split('/').last
                      : (_share?.name ??
                            (_space == Space.shared
                                ? context.l10n.spaceShared
                                : context.l10n.spacePersonal)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// "Shared with me" tab: folders other people shared with me.
  Widget _buildIncoming() => FadeFutureBuilder<List<FolderShare>>(
    future: _incomingShares,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        final e = snapshot.error;
        return Center(
          child: Text(e is ApiException ? e.message : context.l10n.loadError),
        );
      }
      final shares = snapshot.data;
      if (shares == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (shares.isEmpty) {
        return Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              context.l10n.noSharesWithMe,
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      return ListView(
        children: [
          for (final share in shares)
            ListTile(
              leading: Icon(share.isDisk ? Icons.storage : Icons.folder_shared),
              title: Text(share.name),
              subtitle: Text(
                share.isDisk
                    ? context.l10n.diskFolderSubtitle(
                        share.canEdit
                            ? context.l10n.accessCanEdit
                            : context.l10n.accessViewOnly,
                      )
                    : context.l10n.sharedBy(
                        share.owner,
                        share.canEdit
                            ? context.l10n.accessCanEdit
                            : context.l10n.accessViewOnly,
                      ),
              ),
              onTap: () => _enterShare(share),
              // You can't "leave" disk folders: the admin grants and revokes access.
              trailing: share.isDisk
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.logout),
                      tooltip: context.l10n.leaveFolder,
                      onPressed: () => _leaveIncomingShare(share),
                    ),
            ),
        ],
      );
    },
  );

  Widget _buildList(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<FileEntry>>(
        future: _entries,
        builder: (context, snapshot) {
          // Loading an already-seen folder: show the list we already have.
          final cached =
              snapshot.connectionState != ConnectionState.done &&
                  !_showingResults &&
                  !_incoming &&
                  _folderKey != _shownKey
              ? _folderCache[_folderKey]
              : null;
          if (snapshot.connectionState == ConnectionState.done) {
            _shownKey = _folderKey;
          }
          if (cached != null) {
            snapshot = AsyncSnapshot.withData(ConnectionState.done, cached);
          }
          return FadeSwitch(
            state: snapshotState(snapshot),
            child: _buildListState(context, snapshot),
          );
        },
      ),
    );
  }

  Widget _buildListState(
    BuildContext context,
    AsyncSnapshot<List<FileEntry>> snapshot,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      final e = snapshot.error;
      return _Message(friendlyError(e!));
    }
    final entries = snapshot.data!;
    final hits = _contentHits;
    if (entries.isEmpty && hits != null) {
      // Nothing by name, but there may be matches in the file contents.
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.l10n.noResults(_query)),
          ),
          ContentResults(hits: hits, onOpen: _openContentHit),
        ],
      );
    }
    if (entries.isEmpty) {
      return _Message(
        _showingResults
            ? context.l10n.noResults(_query)
            : _searchOpen
            ? context.l10n.searchHint
            : context.l10n.folderEmpty,
      );
    }

    _visible = _sort.apply(entries);
    return _buildEntries(context, _visible);
  }
}

/// Overlay on top of the list while files are dragged over the page.
class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.target});

  /// Destination folder name.
  final String target;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.08),
        border: Border.all(color: colors.primary, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.upload_file, size: 48, color: colors.primary),
                const SizedBox(height: 8),
                Text(
                  context.l10n.dropToUpload(target),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(context.l10n.dropHint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

String _typeLabel(FileEntry e) {
  if (e.isFolder) return strings.kindFolder;
  final ext = e.extension;
  return ext.isEmpty
      ? strings.kindFile
      : strings.kindFileExt(ext.toUpperCase());
}

String _sizeLabel(FileEntry e) =>
    e.isFolder ? strings.itemCount(e.itemCount ?? 0) : formatBytes(e.size ?? 0);

/// Copied or cut items waiting to be pasted.
class _Clipboard {
  const _Clipboard({
    required this.move,
    required this.space,
    required this.paths,
  });

  final bool move;
  final Space space;
  final List<String> paths;
}

/// Bottom bar while there is something to paste: "Paste here" in the current folder.
class _ClipboardBar extends StatelessWidget {
  const _ClipboardBar({
    required this.clipboard,
    required this.busy,
    required this.onPaste,
    required this.onCancel,
  });

  final _Clipboard clipboard;
  final bool busy;
  final VoidCallback onPaste;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final n = clipboard.paths.length;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(clipboard.move ? Icons.content_cut : Icons.copy, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  clipboard.move
                      ? context.l10n.itemsToMove(n)
                      : context.l10n.itemsToCopy(n),
                ),
              ),
              TextButton(
                onPressed: busy ? null : onCancel,
                child: Text(context.l10n.cancel),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: busy ? null : onPaste,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.content_paste),
                label: Text(context.l10n.pasteHere),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Details view header (wide screens): clicking a column sorts by it.
class _DetailsHeader extends StatelessWidget {
  const _DetailsHeader({
    required this.sort,
    required this.selecting,
    required this.onSort,
  });

  final FileSort sort;
  final bool selecting;
  final void Function(SortField field) onSort;

  @override
  Widget build(BuildContext context) {
    Widget column(SortField field, String label, int flex, {bool end = false}) {
      final active = sort.field == field;
      return Expanded(
        flex: flex,
        // Screen readers: it's a button and announces the current sort column.
        child: Semantics(
          button: true,
          selected: active,
          child: InkWell(
            onTap: () => onSort(field),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(
                mainAxisAlignment: end
                    ? MainAxisAlignment.end
                    : MainAxisAlignment.start,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (active)
                    Icon(
                      sort.ascending
                          ? Icons.arrow_upward
                          : Icons.arrow_downward,
                      size: 16,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      padding: EdgeInsets.only(left: selecting ? 112 : 72, right: 56),
      child: Row(
        children: [
          column(SortField.name, context.l10n.sortName, 5),
          column(SortField.modified, context.l10n.sortModified, 3),
          column(SortField.type, context.l10n.sortType, 2),
          column(SortField.size, context.l10n.sortSize, 2, end: true),
        ],
      ),
    );
  }
}

/// A row in the Details and List views.
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.view,
    required this.table,
    required this.thumbnail,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.showLocation = false,
    this.favorite = false,
  });

  final FileEntry entry;
  final ViewMode view;

  /// Search results: shows the item's containing folder.
  final bool showLocation;

  /// Shows a star next to the name.
  final bool favorite;

  /// Details view on a wide screen: Date, Type and Size columns.
  final bool table;
  final Widget thumbnail;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final leading = selecting
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(value: selected, onChanged: (_) => onTap()),
              thumbnail,
            ],
          )
        : thumbnail;
    final text = Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    final Widget name = favorite
        ? Row(
            children: [
              Flexible(child: text),
              const SizedBox(width: 4),
              Icon(
                Icons.star,
                size: 16,
                color: context.appColors.folder,
                semanticLabel: context.l10n.favorite,
              ),
            ],
          )
        : text;

    final Widget title;
    Widget? subtitle;
    if (table) {
      final small = Theme.of(context).textTheme.bodySmall;
      title = Row(
        children: [
          Expanded(flex: 5, child: name),
          Expanded(
            flex: 3,
            child: Text(_formatDate(entry.modifiedAt), style: small),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _typeLabel(entry),
              style: small,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _sizeLabel(entry),
              style: small,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      );
    } else {
      title = name;
      if (showLocation) {
        final folder = entry.parentFolder.isEmpty
            ? context.l10n.trashRoot
            : entry.parentFolder;
        subtitle = Text(
          context.l10n.inFolder(folder, _sizeLabel(entry)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      } else if (view == ViewMode.details) {
        subtitle = Text(
          '${_sizeLabel(entry)} · ${_formatDate(entry.modifiedAt)}',
        );
      }
    }

    return ListTile(
      dense: view == ViewMode.list,
      selected: selected,
      leading: leading,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      onLongPress: onLongPress,
      // Visible actions button: on desktop (mouse) long press isn't natural.
      trailing: selecting
          ? null
          : IconButton(
              icon: const Icon(Icons.more_vert),
              tooltip: context.l10n.moreActions,
              onPressed: onLongPress,
            ),
    );
  }
}

/// An item in the icon views (grid).
class _EntryGridTile extends StatelessWidget {
  const _EntryGridTile({
    required this.entry,
    required this.thumbnail,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final FileEntry entry;
  final Widget thumbnail;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colors.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  Expanded(child: Center(child: thumbnail)),
                  const SizedBox(height: 4),
                  Text(
                    entry.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (selecting)
              Positioned(
                top: 0,
                left: 0,
                child: Checkbox(value: selected, onChanged: (_) => onTap()),
              )
            else
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  icon: const Icon(Icons.more_vert, size: 18),
                  tooltip: context.l10n.moreActions,
                  onPressed: onLongPress,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Centered message that also supports pull-to-refresh.
class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        Center(child: Text(text)),
      ],
    );
  }
}

/// Asks for the new name, prefilled with the name selected WITHOUT the extension
/// (as in Windows: typing immediately replaces "foto" and keeps ".jpg").
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.entry});

  final FileEntry entry;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.entry.name);

  @override
  void initState() {
    super.initState();
    final name = widget.entry.name;
    final dot = name.lastIndexOf('.');
    final end = widget.entry.isFolder || dot <= 0 ? name.length : dot;
    _name.selection = TextSelection(baseOffset: 0, extentOffset: end);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // with the keyboard open, the dialog scrolls
      title: Text(context.l10n.rename),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: context.l10n.newName),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog();

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true, // with the keyboard open, the dialog scrolls
      title: Text(context.l10n.newFolder),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: context.l10n.sortName),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(context.l10n.create),
        ),
      ],
    );
  }
}

/// The main navigation tabs.
enum _HomeTab { files, photos, recent, more }
