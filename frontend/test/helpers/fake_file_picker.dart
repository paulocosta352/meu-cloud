import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';

/// Ficheiro escolhido falso: só tem nome e URI (não lê nada do disco).
/// O [xFile] aponta para o caminho local (file://) ou para o próprio URI (content://).
final class FakePlatformFile extends PlatformFile {
  FakePlatformFile(this.name, this.uri);

  @override
  final String name;

  @override
  final Uri uri;

  @override
  XFile get xFile => XFile(
    uri.isScheme('file') ? uri.toFilePath() : uri.toString(),
    name: name,
  );

  @override
  int? lengthSync() => null;

  @override
  Future<int?> length() async => null;

  @override
  Future<Uint8List> readAsBytes() => throw UnimplementedError();

  @override
  Stream<Uint8List> readAsByteStream() => throw UnimplementedError();
}

/// Implementação de plataforma falsa para [FilePicker]: devolve [result]
/// e conta quantas vezes o seletor foi aberto.
class FakeFilePicker extends FilePickerPlatform {
  List<PlatformFile> result = [];
  int calls = 0;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    return result;
  }

  /// Resultado do "Guardar como" (null = o utilizador cancelou).
  Uri? saveResult;
  int saveCalls = 0;
  String? savedFileName;
  Uint8List? savedBytes;
  String? savedMimeType;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saveCalls++;
    savedFileName = fileName;
    savedBytes = bytes;
    savedMimeType = mimeType;
    return saveResult;
  }
}
