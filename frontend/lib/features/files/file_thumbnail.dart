import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'file_entry.dart';
import 'files_repository.dart';
import '../../theme/app_theme.dart';

/// Ícone de um ficheiro ou pasta (sem miniatura).
IconData iconFor(FileEntry entry) {
  if (entry.isFolder) return Icons.folder;
  if (entry.isImage) return Icons.image;
  if (entry.isVideo) return Icons.movie;
  return Icons.insert_drive_file;
}

/// Miniatura de uma foto ou vídeo (pedida ao servidor); ícone para o resto
/// ou enquanto carrega / se falhar. Vídeos têm um ▶ por cima.
class FileThumbnail extends StatelessWidget {
  const FileThumbnail({
    super.key,
    required this.entry,
    required this.space,
    required this.files,
    required this.size,
    this.thumbnailSize = 128,
  });

  final FileEntry entry;
  final Space space;
  final FilesRepository files;

  /// Tamanho do quadrado no ecrã.
  final double size;

  /// Tamanho pedido ao servidor (128, 256 ou 512).
  final int thumbnailSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = Icon(
      iconFor(entry),
      size: size * 0.6,
      color: entry.isFolder
          ? context.appColors.folder
          : colors.onSurfaceVariant,
    );
    if (!entry.hasPreview) {
      return SizedBox.square(
        dimension: size,
        child: Center(child: icon),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: FutureBuilder<Uint8List?>(
        future: files.thumbnail(space, entry, thumbnailSize),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return Center(child: icon);
          return Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Center(child: icon),
                ),
              ),
              if (entry.isVideo)
                Center(
                  child: Icon(
                    Icons.play_circle_fill,
                    size: size * 0.4,
                    color: Colors.white.withValues(alpha: 0.9),
                    shadows: const [Shadow(blurRadius: 6)],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
