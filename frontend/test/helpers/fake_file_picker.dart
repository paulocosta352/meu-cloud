import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';

/// Fake picked file: only has a name and URI (reads nothing from disk).
/// [xFile] points to the local path (file://) or to the URI itself (content://).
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

/// Fake platform implementation for [FilePicker]: returns [result]
/// and counts how many times the picker was opened.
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

  /// "Save as" result (null = the user cancelled).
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
