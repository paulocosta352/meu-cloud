import 'package:flutter/services.dart';
import 'package:meu_cloud/core/platform/local_files.dart';

/// FolderPicker falso (o seletor de pastas do Android): devolve a escolha preparada
/// ou lança [error] (ex.: PlatformException do lado nativo).
class FakeFolderPicker implements FolderPicker {
  FolderPick? next;
  PlatformException? error;
  int calls = 0;

  @override
  Future<FolderPick?> pickFolder() async {
    calls++;
    if (error != null) throw error!;
    return next;
  }
}
