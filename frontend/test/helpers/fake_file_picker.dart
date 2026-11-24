import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Ficheiro escolhido falso: só tem nome e URI (não lê nada do disco).
final class FakePlatformFile extends PlatformFile {
  FakePlatformFile(this.name, this.uri);

  @override
  final String name;

  @override
  final Uri uri;

  @override
  get xFile => throw UnimplementedError();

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
}
