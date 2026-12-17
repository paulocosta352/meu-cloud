import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/l10n.dart';

/// Streams a video from the server.
///
/// The video starts playing without being fully downloaded: the player requests only
/// the parts it needs from the server (HTTP "Range" requests), which also allows seeking
/// to any point in the video.
class VideoViewerScreen extends StatefulWidget {
  const VideoViewerScreen({
    super.key,
    required this.title,
    required this.url,
    required this.headers,
    this.controllerFactory,
  });

  final String title;
  final Uri url;
  final Map<String, String> headers;

  /// Tests only: allows using a fake controller.
  final VideoPlayerController Function(Uri url, Map<String, String> headers)?
  controllerFactory;

  @override
  State<VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends State<VideoViewerScreen> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialized;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controllerFactory?.call(widget.url, widget.headers) ??
        VideoPlayerController.networkUrl(
          widget.url,
          httpHeaders: widget.headers,
        );
    _initialized = _controller.initialize().then((_) => _controller.play());
    // Rebuild when the state changes (playing / paused / position).
    _controller.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  void _togglePlay() {
    _controller.value.isPlaying ? _controller.pause() : _controller.play();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<void>(
        future: _initialized,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(
                context.l10n.videoCantPlay,
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final value = _controller.value;
          return Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _togglePlay,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: value.aspectRatio,
                      child: VideoPlayer(_controller),
                    ),
                  ),
                ),
              ),
              VideoProgressIndicator(
                _controller,
                allowScrubbing: true, // drag to seek forward/back
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${formatDuration(value.position)} / '
                      '${formatDuration(value.duration)}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      iconSize: 40,
                      color: Colors.white,
                      tooltip: value.isPlaying
                          ? context.l10n.videoPause
                          : context.l10n.videoPlay,
                      icon: Icon(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      onPressed: _togglePlay,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 75 s -> "1:15"; 3725 s -> "1:02:05"
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}
