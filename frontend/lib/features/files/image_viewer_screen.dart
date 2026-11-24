import 'package:material_ui/material_ui.dart';

/// Mostra uma imagem do servidor em ecrã inteiro, com zoom.
class ImageViewerScreen extends StatelessWidget {
  const ImageViewerScreen({
    super.key,
    required this.title,
    required this.url,
    required this.headers,
  });

  final String title;
  final Uri url;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(
          child: Image.network(
            url.toString(),
            headers: headers,
            loadingBuilder: (context, child, progress) =>
                progress == null ? child : const CircularProgressIndicator(),
            errorBuilder: (context, error, stack) => const Text(
              'Não foi possível abrir a imagem',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
