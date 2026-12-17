import 'package:flutter/services.dart';
import 'package:meu_cloud/core/platform/local_files.dart';

/// Fake FolderPicker (the Android folder picker): returns the canned choice
/// or throws [error] (e.g. a PlatformException from the native side).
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
