import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'file_entry.dart';
import 'video_viewer_screen.dart';
import '../../l10n/l10n.dart';

/// URL (and headers) to display a file.
typedef ViewSource = ({Uri url, Map<String, String> headers});

/// Full-screen viewer: swipe between the folder's photos, videos and PDFs.
///
/// - Photos with zoom (pinch, mouse wheel or double tap). When zoomed, dragging pans the
///   photo instead of changing page.
/// - Keyboard ← → arrows (web/desktop) and side buttons on wide screens.
/// - PDFs inside the app; videos open in the player.
/// Each file's URL is only requested when its page appears ([resolve]: on the web it is
/// a short-lived signed link).
class MediaViewerScreen extends StatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.entries,
    required this.initialIndex,
    required this.resolve,
    this.onDownload,
    this.pdfBuilder,
  });

  final List<FileEntry> entries;
  final int initialIndex;
  final Future<ViewSource> Function(FileEntry entry) resolve;
  final void Function(FileEntry entry)? onDownload;

  /// For tests: the real PDF needs the native engine.
  final Widget Function(ViewSource source)? pdfBuilder;

  /// Can be shown in this viewer.
  static bool canShow(FileEntry e) => e.isImage || e.isVideo || e.isPdf;

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  final _sources = <String, Future<ViewSource>>{};

  /// When a photo is zoomed, dragging pans the photo (doesn't change page).
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<ViewSource> _source(FileEntry e) =>
      _sources[e.path] ??= widget.resolve(e)..ignore();

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.entries.length) return;
    _pages.animateToPage(
      next,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _go(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entries[_index];
    final total = widget.entries.length;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (total > 1)
                Text(
                  context.l10n.viewerPosition(_index + 1, total),
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
            ],
          ),
          actions: [
            if (widget.onDownload != null)
              IconButton(
                icon: const Icon(Icons.download),
                tooltip: context.l10n.download,
                onPressed: () => widget.onDownload!(entry),
              ),
          ],
        ),
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              physics: _zoomed
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: total,
              onPageChanged: (i) => setState(() {
                _index = i;
                _zoomed = false;
              }),
              itemBuilder: (context, i) => _page(widget.entries[i]),
            ),
            if (wide && _index > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: _NavButton(
                  icon: Icons.chevron_left,
                  tooltip: context.l10n.previous,
                  onPressed: () => _go(-1),
                ),
              ),
            if (wide && _index < total - 1)
              Align(
                alignment: Alignment.centerRight,
                child: _NavButton(
                  icon: Icons.chevron_right,
                  tooltip: context.l10n.next,
                  onPressed: () => _go(1),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _page(FileEntry e) => FutureBuilder<ViewSource>(
    key: ValueKey(e.path),
    future: _source(e),
    builder: (context, snapshot) {
      final source = snapshot.data;
      if (snapshot.hasError) {
        return _Message(context.l10n.viewerCantOpen);
      }
      if (source == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (e.isImage) {
        return _ZoomableImage(
          source: source,
          onZoomChanged: (z) {
            if (z != _zoomed) setState(() => _zoomed = z);
          },
        );
      }
      if (e.isPdf) {
        return widget.pdfBuilder?.call(source) ??
            PdfViewer.uri(source.url, headers: source.headers);
      }
      return _VideoCard(entry: e, source: source);
    },
  );
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.source, required this.onZoomChanged});

  final ViewSource source;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final _transform = TransformationController();
  TapDownDetails? _doubleTap;

  @override
  void initState() {
    super.initState();
    _transform.addListener(
      () => widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01),
    );
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  /// Double tap: zooms 2.5× at the tapped spot, or resets.
  void _toggleZoom() {
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
      return;
    }
    final p = _doubleTap?.localPosition ?? Offset.zero;
    const scale = 2.5;
    _transform.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (scale - 1), -p.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => _doubleTap = d,
    onDoubleTap: _toggleZoom,
    child: InteractiveViewer(
      transformationController: _transform,
      maxScale: 6,
      child: Center(
        child: Image.network(
          widget.source.url.toString(),
          headers: widget.source.headers,
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : const CircularProgressIndicator(),
          errorBuilder: (_, _, _) => _Message(context.l10n.viewerCantOpenImage),
        ),
      ),
    ),
  );
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({required this.entry, required this.source});

  final FileEntry entry;
  final ViewSource source;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          iconSize: 64,
          tooltip: context.l10n.viewerWatchVideo,
          icon: const Icon(Icons.play_arrow),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VideoViewerScreen(
                title: entry.name,
                url: source.url,
                headers: source.headers,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(entry.name, style: const TextStyle(color: Colors.white)),
      ],
    ),
  );
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: IconButton.filledTonal(
      iconSize: 32,
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: const TextStyle(color: Colors.white)),
  );
}
