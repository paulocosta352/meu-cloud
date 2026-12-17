import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/format/format.dart';
import '../../l10n/l10n.dart';
import '../files/file_entry.dart';
import '../files/files_repository.dart';
import 'analysis_models.dart';
import '../../core/ui/action_lock.dart';
import '../../theme/app_theme.dart';

/// "Space analysis": what takes up the most, by type, the largest and the oldest, and
/// duplicate files (with "keep one and delete the rest").
class SpaceAnalysisScreen extends StatefulWidget {
  const SpaceAnalysisScreen({
    super.key,
    required this.files,
    required this.space,
    this.permanentDelete = false,
    this.readOnly = false,
    this.pollEvery = const Duration(seconds: 1),
  });

  /// Repository already pointed at the right place (space, shared folder or disk folder).
  final FilesRepository files;
  final Space space;

  /// Disk folder: deleting is permanent (no Trash).
  final bool permanentDelete;

  /// Read-only folder: nothing gets deleted.
  final bool readOnly;
  final Duration pollEvery;

  @override
  State<SpaceAnalysisScreen> createState() => _SpaceAnalysisScreenState();
}

class _SpaceAnalysisScreenState extends State<SpaceAnalysisScreen>
    with ActionLock {
  AnalysisStatus? _status;
  String? _error;
  Timer? _timer;

  /// Folders opened in "what takes up the most" (empty = root).
  final _folderPath = <String>[];
  List<FolderUsage>? _folders;

  /// Paths deleted in this session (removed from the lists without re-analysing).
  final _deleted = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      var status = await widget.files.analysis(widget.space);
      // First time: start right away.
      if (status.state == 'idle') {
        status = await widget.files.startAnalysis(widget.space);
      }
      if (!mounted) return;
      setState(() => _status = status);
      if (status.running) {
        _poll();
      } else if (status.state == 'done') {
        await _loadFolders();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.pollEvery, (_) async {
      try {
        final status = await widget.files.analysis(widget.space);
        if (!mounted) return;
        setState(() => _status = status);
        if (!status.running) {
          _timer?.cancel();
          if (status.state == 'done') await _loadFolders();
        }
      } on ApiException catch (e) {
        _timer?.cancel();
        if (mounted) setState(() => _error = e.message);
      }
    });
  }

  Future<void> _restart() => runLocked('restart', () async {
    setState(() {
      _error = null;
      _deleted.clear();
      _folderPath.clear();
      _folders = null;
    });
    try {
      final status = await widget.files.startAnalysis(widget.space);
      if (!mounted) return;
      setState(() => _status = status);
      _poll();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  });

  Future<void> _loadFolders() async {
    final path = _folderPath.isEmpty ? '' : _folderPath.last;
    try {
      final folders = await widget.files.analysisFolders(widget.space, path);
      if (mounted) setState(() => _folders = folders);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _openFolder(String path) {
    _folderPath.add(path);
    setState(() => _folders = null);
    _loadFolders();
  }

  void _folderUp() {
    _folderPath.removeLast();
    setState(() => _folders = null);
    _loadFolders();
  }

  /// Deletes [paths] (to the Trash, or permanently in a disk folder) after confirming.
  Future<void> _delete(List<String> paths) => runLocked('delete', () async {
    if (paths.isEmpty) return;
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.analysisDeleteTitle(paths.length)),
        content: Text(
          widget.permanentDelete
              ? context.l10n.deleteOnDiskForever
              : context.l10n.deleteGoesToTrash,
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
    if (ok != true || !mounted) return;
    try {
      await widget.files.trashMany(widget.space, paths);
      if (!mounted) return;
      setState(() => _deleted.addAll(paths));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              widget.permanentDelete
                  ? l.itemsDeletedForever(paths.length)
                  : l.itemsWentToTrash(paths.length),
            ),
          ),
        );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = _status;
    final result = status?.result;
    final Widget body;
    if (status == null) {
      body = Center(
        child: _error != null
            ? Text(_error!)
            : const CircularProgressIndicator(),
      );
    } else if (status.running && _error != null) {
      // Error mid-analysis: show it (the refresh button stays enabled).
      body = Center(
        child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)),
      );
    } else if (status.running) {
      body = _progress(l, status);
    } else if (status.state == 'failed' || result == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.analysisFailed(status.error ?? _error ?? '')),
        ),
      );
    } else {
      body = TabBarView(
        children: [
          _summary(l, result),
          _fileList(l, result.largest, l.analysisNoFiles),
          _fileList(l, result.oldest, l.analysisNoFiles, showDate: true),
          _duplicates(l, result),
        ],
      );
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.analysisTitle),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l.analysisAgain,
              onPressed: (status?.running ?? true) && _error == null
                  ? null
                  : _restart,
            ),
          ],
          bottom: result == null || status!.running
              ? null
              : TabBar(
                  isScrollable: true,
                  tabs: [
                    Tab(text: l.analysisSummary),
                    Tab(text: l.analysisLargest),
                    Tab(text: l.analysisOldest),
                    Tab(text: l.analysisDuplicates),
                  ],
                ),
        ),
        body: body,
      ),
    );
  }

  Widget _progress(AppLocalizations l, AnalysisStatus s) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            s.state == 'hashing' ? l.analysisHashing : l.analysisScanning,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 320,
            child: LinearProgressIndicator(
              value: s.state == 'hashing' && s.bytesToHash > 0
                  ? s.hashedBytes / s.bytesToHash
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          Text(l.analysisScanned(s.scannedFiles)),
        ],
      ),
    ),
  );

  Widget _summary(AppLocalizations l, AnalysisResult r) {
    final colors = Theme.of(context).colorScheme;
    final kinds = r.byKind.entries.where((e) => e.value.files > 0).toList()
      ..sort((a, b) => b.value.bytes.compareTo(a.value.bytes));
    final folders = _folders;
    final folderTotal = folders?.fold<int>(0, (s, f) => s + f.bytes) ?? 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          l.analysisTotal(formatBytes(r.totalBytes), r.totalFiles),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (r.duplicateBytes > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l.analysisDuplicateSaving(formatBytes(r.duplicateBytes)),
              style: TextStyle(color: colors.primary),
            ),
          ),
        const SizedBox(height: 16),
        Text(l.analysisByKind, style: Theme.of(context).textTheme.titleSmall),
        for (final k in kinds)
          _bar(
            _kindName(l, k.key),
            '${formatBytes(k.value.bytes)} · ${l.storageFileCount(k.value.files)}',
            r.totalBytes == 0 ? 0 : k.value.bytes / r.totalBytes,
            icon: _kindIcon(k.key),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                _folderPath.isEmpty
                    ? l.analysisFolders
                    : l.analysisFoldersIn(_folderPath.last),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (_folderPath.isNotEmpty)
              TextButton.icon(
                onPressed: _folderUp,
                icon: const Icon(Icons.arrow_upward),
                label: Text(l.folderUp),
              ),
          ],
        ),
        if (folders == null && _error != null)
          Text(_error!)
        else if (folders == null)
          const LinearProgressIndicator()
        else if (folders.isEmpty)
          Text(l.analysisNoSubfolders)
        else
          for (final f in folders)
            _bar(
              f.name,
              '${formatBytes(f.bytes)} · ${l.storageFileCount(f.files)}',
              folderTotal == 0 ? 0 : f.bytes / folderTotal,
              icon: Icons.folder,
              onTap: () => _openFolder(f.path),
            ),
      ],
    );
  }

  Widget _bar(
    String title,
    String detail,
    double fraction, {
    required IconData icon,
    VoidCallback? onTap,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        LinearProgressIndicator(value: fraction.clamp(0, 1).toDouble()),
        const SizedBox(height: 4),
        Text(detail),
      ],
    ),
    trailing: onTap == null ? null : const Icon(Icons.chevron_right),
    onTap: onTap,
  );

  Widget _fileList(
    AppLocalizations l,
    List<AnalyzedFile> files,
    String empty, {
    bool showDate = false,
  }) {
    final visible = files.where((f) => !_deleted.contains(f.path)).toList();
    if (visible.isEmpty) return Center(child: Text(empty));
    return ListView(
      children: [
        for (final f in visible)
          ListTile(
            leading: Icon(_kindIcon(_kindOfName(f.name))),
            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if (f.folder.isNotEmpty) f.folder,
                formatBytes(f.size),
                if (showDate) _date(f.modifiedAt),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: widget.readOnly
                ? null
                : IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: l.delete,
                    onPressed: () => _delete([f.path]),
                  ),
          ),
      ],
    );
  }

  Widget _duplicates(AppLocalizations l, AnalysisResult r) {
    final groups = [
      for (final g in r.duplicates)
        (g, g.files.where((f) => !_deleted.contains(f.path)).toList()),
    ].where((e) => e.$2.length > 1).toList();
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.analysisNoDuplicates, textAlign: TextAlign.center),
        ),
      );
    }
    final allExtra = [
      for (final (_, files) in groups) ...files.skip(1).map((f) => f.path),
    ];
    final saving = groups.fold<int>(
      0,
      (s, e) => s + e.$1.size * (e.$2.length - 1),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            l.analysisDuplicatesExplain(groups.length, formatBytes(saving)),
          ),
        ),
        if (!widget.readOnly)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              onPressed: () => _delete(allExtra),
              icon: const Icon(Icons.cleaning_services_outlined),
              label: Text(l.analysisKeepOldestAll(allExtra.length)),
            ),
          ),
        for (final (g, files) in groups)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  title: Text(
                    l.analysisGroupTitle(files.length, formatBytes(g.size)),
                  ),
                  subtitle: Text(
                    l.analysisGroupSaving(
                      formatBytes(g.size * (files.length - 1)),
                    ),
                  ),
                  trailing: widget.readOnly
                      ? null
                      : TextButton(
                          onPressed: () => _delete(
                            files.skip(1).map((f) => f.path).toList(),
                          ),
                          child: Text(l.analysisKeepOldest),
                        ),
                ),
                for (final (i, f) in files.indexed)
                  ListTile(
                    dense: true,
                    leading: Icon(i == 0 ? Icons.star_outline : Icons.copy),
                    title: Text(
                      f.path,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      i == 0
                          ? l.analysisOriginal(_date(f.modifiedAt))
                          : _date(f.modifiedAt),
                    ),
                    trailing: widget.readOnly
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: l.delete,
                            onPressed: () => _delete([f.path]),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }

  static FileKind _kindOfName(String name) {
    final i = name.lastIndexOf('.');
    final ext = i < 0 ? '' : name.substring(i + 1).toLowerCase();
    const map = {
      'image': 'jpg jpeg png gif webp heic heif bmp tif tiff raw cr2 nef arw dng svg',
      'video': 'mp4 mov m4v mkv avi webm wmv 3gp mts m2ts',
      'audio': 'mp3 m4a aac flac wav ogg opus wma',
      'document':
          'pdf doc docx xls xlsx ppt pptx odt ods odp txt md rtf csv epub',
      'archive': 'zip rar 7z tar gz tgz bz2 xz iso dmg',
    };
    for (final e in map.entries) {
      if (e.value.split(' ').contains(ext)) {
        return FileKind.values.byName(e.key);
      }
    }
    return FileKind.other;
  }

  static IconData _kindIcon(FileKind k) => switch (k) {
    FileKind.image => Icons.image,
    FileKind.video => Icons.movie,
    FileKind.audio => Icons.music_note,
    FileKind.document => Icons.description,
    FileKind.archive => Icons.archive,
    FileKind.other => Icons.insert_drive_file,
  };

  static String _kindName(AppLocalizations l, FileKind k) => switch (k) {
    FileKind.image => l.kindImages,
    FileKind.video => l.kindVideos,
    FileKind.audio => l.kindAudio,
    FileKind.document => l.kindDocuments,
    FileKind.archive => l.kindArchives,
    FileKind.other => l.kindOther,
  };
}
