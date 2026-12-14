import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import '../../theme/fade_switch.dart';
import '../files/file_entry.dart';
import '../files/file_thumbnail.dart';
import '../files/files_repository.dart';
import '../files/media_viewer_screen.dart';
import 'photo_models.dart';

/// "Fotos": todas as fotos e vídeos do espaço por data em que foram tirados (cronologia) e
/// num mapa (pelo GPS da câmara). Tocar numa abre o visualizador.
class PhotosScreen extends StatefulWidget {
  const PhotosScreen({
    super.key,
    required this.files,
    required this.space,
    this.pollEvery = const Duration(seconds: 1),
    this.showMapTiles = true,
  });

  final FilesRepository files;
  final Space space;
  final Duration pollEvery;

  /// Os quadrados do mapa vêm da internet (OpenStreetMap). Os testes desligam-nos.
  final bool showMapTiles;

  @override
  State<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends State<PhotosScreen> {
  static const _page = 200;

  PhotosStatus? _status;
  final _items = <PhotoItem>[];
  int _total = 0;
  bool _loadingMore = false;
  List<PhotoItem>? _places;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Atualiza o índice (só lê o que mudou) e mostra logo o que já lá estava.
  Future<void> _start() async {
    try {
      final status = await widget.files.scanPhotos(widget.space);
      if (!mounted) return;
      setState(() => _status = status);
      await _reload();
      if (status.scanning) _poll();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.pollEvery, (_) async {
      try {
        final status = await widget.files.photosStatus(widget.space);
        if (!mounted) return;
        setState(() => _status = status);
        if (!status.scanning) {
          _timer?.cancel();
          await _reload();
        }
      } on ApiException catch (e) {
        _timer?.cancel();
        if (mounted) setState(() => _error = e.message);
      }
    });
  }

  Future<void> _reload() async {
    try {
      final page = await widget.files.photos(widget.space, limit: _page);
      final places = await widget.files.photoPlaces(widget.space);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
        _places = places;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _items.length >= _total) return;
    _loadingMore = true;
    try {
      final page = await widget.files.photos(
        widget.space,
        offset: _items.length,
        limit: _page,
      );
      if (mounted) setState(() => _items.addAll(page.items));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      _loadingMore = false;
    }
  }

  /// Endereço para ver uma foto (no browser, com um link assinado; no telemóvel, o token).
  Future<ViewSource> _viewSource(FileEntry entry) async {
    if (!kIsWeb) {
      return (
        url: widget.files.viewUrl(widget.space, entry.path),
        headers: widget.files.authHeaders,
      );
    }
    final access = await widget.files.fileAccess(widget.space, entry.path);
    return (
      url: widget.files.viewUrl(widget.space, entry.path, access: access),
      headers: const <String, String>{},
    );
  }

  void _open(List<PhotoItem> items, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaViewerScreen(
          entries: [for (final p in items) p.toEntry()],
          initialIndex: index,
          resolve: _viewSource,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = _status;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.photosTitle),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l.refresh,
              onPressed: status?.scanning ?? true ? null : _start,
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(
                icon: const Icon(Icons.photo_library),
                text: l.photosTimeline,
              ),
              Tab(icon: const Icon(Icons.map), text: l.photosMap),
            ],
          ),
        ),
        body: Column(
          children: [
            if (status?.scanning ?? false)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(l.photosScanning(status!.scannedFiles)),
                    ),
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  FadeSwitch(
                    state: _status == null && _error == null,
                    child: _timeline(l),
                  ),
                  FadeSwitch(state: _places == null, child: _map(l)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeline(AppLocalizations l) {
    if (_status == null && _error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _status?.scanning ?? false ? l.photosScanningEmpty : l.photosEmpty,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // Agrupa por mês (as fotos já vêm da mais recente para a mais antiga).
    final groups = <(int, int), List<int>>{};
    for (var i = 0; i < _items.length; i++) {
      final d = _items[i].takenAt.toLocal();
      groups.putIfAbsent((d.year, d.month), () => []).add(i);
    }
    final locale = Localizations.localeOf(context).toLanguageTag();
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 800) _loadMore();
        return false;
      },
      child: CustomScrollView(
        slivers: [
          for (final MapEntry(key: (year, month), value: indexes)
              in groups.entries) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                child: Text(
                  _monthName(l, month, year, locale),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 128,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _tile(_items, indexes[i]),
                childCount: indexes.length,
              ),
            ),
          ],
          if (_items.length < _total)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(List<PhotoItem> items, int index) {
    final p = items[index];
    // Só tem a miniatura: sem o nome, o leitor de ecrã diria apenas "botão".
    return Semantics(
      label: p.name,
      image: true,
      button: true,
      child: InkWell(
        onTap: () => _open(items, index),
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, c) => FileThumbnail(
                entry: p.toEntry(),
                space: widget.space,
                files: widget.files,
                size: c.maxWidth,
                thumbnailSize: 256,
              ),
            ),
            if (p.isVideo)
              const Positioned(
                right: 4,
                bottom: 4,
                child: Icon(Icons.play_circle, color: Colors.white),
              ),
          ],
        ),
      ),
    );
  }

  static String _monthName(
    AppLocalizations l,
    int month,
    int year,
    String locale,
  ) => l.photosMonth(_months(l)[month - 1], year);

  static List<String> _months(AppLocalizations l) => [
    l.monthJan,
    l.monthFeb,
    l.monthMar,
    l.monthApr,
    l.monthMay,
    l.monthJun,
    l.monthJul,
    l.monthAug,
    l.monthSep,
    l.monthOct,
    l.monthNov,
    l.monthDec,
  ];

  Widget _map(AppLocalizations l) {
    final places = _places;
    if (places == null) return const Center(child: CircularProgressIndicator());
    if (places.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.photosNoPlaces, textAlign: TextAlign.center),
        ),
      );
    }
    // Junta as fotos tiradas perto (mesmo quadrado de ~1 km) num só ponto, com o número.
    final clusters = <(int, int), List<PhotoItem>>{};
    for (final p in places) {
      final key = ((p.lat! * 100).round(), (p.lon! * 100).round());
      clusters.putIfAbsent(key, () => []).add(p);
    }
    final points = [for (final p in places) LatLng(p.lat!, p.lon!)];
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: points.length == 1
            ? null
            : CameraFit.coordinates(
                coordinates: points,
                padding: const EdgeInsets.all(48),
              ),
        initialCenter: points.first,
        initialZoom: points.length == 1 ? 12 : 4,
      ),
      children: [
        if (widget.showMapTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'pt.meucloud.meu_cloud',
          ),
        MarkerLayer(
          markers: [
            for (final group in clusters.values)
              Marker(
                point: LatLng(group.first.lat!, group.first.lon!),
                width: 44,
                height: 44,
                child: Semantics(
                  button: true,
                  label: context.l10n.photosMapGroup(group.length),
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => _showGroup(group),
                    child: CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      child: Text('${group.length}'),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (widget.showMapTiles)
          const RichAttributionWidget(
            attributions: [TextSourceAttribution('OpenStreetMap contributors')],
          ),
      ],
    );
  }

  void _showGroup(List<PhotoItem> group) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: GridView.builder(
          padding: const EdgeInsets.all(8),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 112,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: group.length,
          itemBuilder: (_, i) => _tile(group, i),
        ),
      ),
    );
  }
}
