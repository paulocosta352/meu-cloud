import 'dart:async';
import 'dart:convert';

import 'package:meu_cloud/features/backup/backup_runner.dart';

import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/backup_store.dart';
import 'package:meu_cloud/features/backup/backup_worker.dart';
import 'package:meu_cloud/features/backup/media_library.dart';

import 'fake_api_client.dart';

/// [BackupStore] em memória (sem ficheiros: os testes de widgets não precisam de IO).
class MemoryBackupStore implements BackupStore {
  BackupSettings settings = const BackupSettings();
  BackupStatus status = const BackupStatus();
  final done = <String>{};
  Map<String, PendingUpload> pending = {};
  String? owner;
  bool locked = false;
  int writes = 0;

  /// Estados escritos, por ordem (para ver o progresso).
  final statuses = <BackupStatus>[];

  @override
  Future<BackupSettings> readSettings() async => settings;
  @override
  Future<void> writeSettings(BackupSettings s) async => settings = s;
  @override
  Future<BackupStatus> readStatus() async => status;
  @override
  Future<void> writeStatus(BackupStatus s) async {
    status = s;
    statuses.add(s);
  }

  @override
  Future<Set<String>> readDone() async => {...done};
  @override
  Future<void> addDone(String assetId) async => done.add(assetId);
  @override
  Future<Map<String, PendingUpload>> readPending() async => {...pending};
  @override
  Future<void> writePending(Map<String, PendingUpload> p) async {
    writes++;
    pending = {...p};
  }

  @override
  Future<void> resetIfOwnerChanged(String o) async {
    if (owner == o) return;
    done.clear();
    pending = {};
    owner = o;
  }

  @override
  Future<bool> tryLock({Duration stale = const Duration(minutes: 2)}) async {
    if (locked) return false;
    return locked = true;
  }

  @override
  Future<void> touchLock() async {}
  @override
  Future<void> unlock() async => locked = false;
}

/// Uma foto em memória.
MediaAsset memAsset(
  String id,
  String name,
  DateTime createdAt, {
  String content = 'foto',
  bool isVideo = false,
  bool missing = false,
}) {
  final bytes = utf8.encode(content);
  return MediaAsset(
    id: id,
    name: name,
    createdAt: createdAt,
    isVideo: isVideo,
    open: () async => missing
        ? null
        : MediaFile(
            size: bytes.length,
            openRead: (start, end) => Stream.value(bytes.sublist(start, end)),
          ),
  );
}

/// Galeria falsa.
class FakeMediaLibrary implements MediaLibrary {
  MediaAccess currentAccess = MediaAccess.granted;

  /// Resposta quando a app pede acesso (janela do Android).
  MediaAccess answer = MediaAccess.granted;
  int requests = 0;
  int settingsOpened = 0;

  List<MediaAlbum> albumList = const [
    MediaAlbum(id: 'cam', name: 'Camera', count: 2, isCamera: true),
    MediaAlbum(id: 'wa', name: 'WhatsApp Images', count: 1),
  ];

  /// Fotos por álbum.
  Map<String, List<MediaAsset>> byAlbum = {};

  /// Último pedido de [assets].
  bool? lastIncludeVideos;

  @override
  Future<MediaAccess> access({bool request = false}) async {
    if (request) {
      requests++;
      currentAccess = answer;
    }
    return currentAccess;
  }

  @override
  Future<List<MediaAlbum>> albums() async => albumList;

  @override
  Future<List<MediaAsset>> assets(
    List<String> albumIds, {
    required bool includeVideos,
  }) async {
    lastIncludeVideos = includeVideos;
    final list = [
      for (final id in albumIds)
        for (final a in byAlbum[id] ?? const <MediaAsset>[])
          if (includeVideos || !a.isVideo) a,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class FakeNetwork implements NetworkInfo {
  NetworkKind kind = NetworkKind.unmetered;

  @override
  Future<NetworkKind> current() async => kind;
}

class FakeScheduler implements BackupScheduler {
  /// `allowMobileData` de cada agendamento.
  final scheduled = <bool>[];
  int cancels = 0;

  @override
  Future<void> schedule({required bool allowMobileData}) async =>
      scheduled.add(allowMobileData);

  @override
  Future<void> cancel() async => cancels++;
}

/// Passagem do backup falsa: conta quantas vezes correu e termina quando se quiser.
class FakeRunner extends BackupRunner {
  FakeRunner(this.runs, this.finish)
    : super(
        api: FakeApiClient(),
        store: MemoryBackupStore(),
        library: FakeMediaLibrary(),
        network: FakeNetwork(),
      );

  final List<int> runs;
  final Completer<BackupOutcome>? finish;

  @override
  Future<BackupOutcome> run() {
    runs.add(1);
    return finish?.future ?? Future.value(BackupOutcome.complete);
  }
}
