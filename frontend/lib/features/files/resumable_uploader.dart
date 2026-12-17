import 'dart:async';
import 'dart:math';

import 'package:cross_file/cross_file.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/platform/local_files.dart';
import 'file_entry.dart';

/// A file to upload and the subfolder it goes to, relative to the destination folder
/// (e.g. when uploading the "Fotos" folder, `folder` is "Fotos/2024").
class UploadItem {
  const UploadItem({
    required this.name,
    required this.size,
    required this.openRead,
    this.folder = '',
    this.replace = false,
  });

  /// File picked on mobile (or with the regular picker).
  static Future<UploadItem> fromXFile(XFile file) async => UploadItem(
    name: file.name,
    size: await file.length(),
    openRead: file.openRead,
  );

  /// File picked or dropped in the browser (with its path inside the folder).
  factory UploadItem.fromLocalFile(LocalFile file) => UploadItem(
    name: file.name,
    folder: file.folder,
    size: file.size,
    openRead: file.openRead,
  );

  final String name;

  /// Subfolder relative to the destination folder ('' = the folder itself).
  final String folder;
  final int size;

  /// Reads bytes [start] to [end] (only that chunk).
  final Stream<List<int>> Function(int start, int end) openRead;

  /// A file with this name already exists: replace it (the previous one is kept as a version) instead
  /// of becoming "name (1)".
  final bool replace;

  UploadItem replacing() => UploadItem(
    name: name,
    size: size,
    openRead: openRead,
    folder: folder,
    replace: true,
  );

  String get relativePath => folder.isEmpty ? name : '$folder/$name';
}

/// A file that wasn't uploaded and why (e.g. invalid name).
class UploadFailure {
  const UploadFailure(this.path, this.message);

  final String path;
  final String message;
}

/// Result of a multi-file upload.
class UploadReport {
  const UploadReport({required this.uploaded, this.failures = const []});

  final int uploaded;
  final List<UploadFailure> failures;
}

/// Uploads files in chunks, resuming after network failures.
///
/// For each file:
///   1. `POST /uploads` with name, folder and size (the server checks the quota right here);
///   2. `PATCH /uploads/:id` with each chunk and its starting byte (`Upload-Offset`);
///   3. if the network fails, waits a bit (1 s, 2 s, 4 s... up to 30 s), asks the
///      server how much arrived (`GET /uploads/:id`) and continues FROM THERE — not from the start.
class ResumableUploader {
  ResumableUploader(
    this._api, {
    this.maxRetries = 8,
    this.extraQuery = const {},
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  /// Parameters added when creating each upload (e.g. `share` in a shared folder).
  final Map<String, dynamic> extraQuery;

  final ApiClient _api;

  /// Consecutive failures tolerated on a file before giving up.
  final int maxRetries;
  final Future<void> Function(Duration) _delay;

  static const _defaultChunk = 8 * 1024 * 1024;

  /// Errors that only concern ONE file (the upload continues with the others).
  /// The rest (quota, network down, expired session...) stop everything.
  static const _perFileErrors = {
    'INVALID_NAME',
    'INVALID_PATH',
    'FILE_TOO_LARGE',
    'NOT_A_FOLDER',
    'VALIDATION_ERROR',
  };

  /// Uploads [files] (picked with the regular picker) to folder [folder] of [space].
  Future<UploadReport> upload({
    required Space space,
    required String folder,
    required List<XFile> files,
    void Function(int done, int total)? onBytes,
  }) async => uploadItems(
    space: space,
    folder: folder,
    items: [for (final f in files) await UploadItem.fromXFile(f)],
    onBytes: onBytes,
  );

  /// Uploads [items] to [folder] of [space], each to its own subfolder.
  /// [onBytes] receives the confirmed bytes of ALL files and the total;
  /// [onFileUploaded] is called for each completed file.
  Future<UploadReport> uploadItems({
    required Space space,
    required String folder,
    required List<UploadItem> items,
    void Function(int done, int total)? onBytes,
    void Function()? onFileUploaded,
  }) async {
    final total = items.fold<int>(0, (sum, item) => sum + item.size);
    final failures = <UploadFailure>[];
    var uploaded = 0;
    var before = 0;
    for (final item in items) {
      final base = before;
      try {
        await _uploadOne(
          space,
          _join(folder, item.folder),
          item,
          (sent) => onBytes?.call(base + sent, total),
        );
        uploaded++;
        onFileUploaded?.call();
      } on ApiException catch (e) {
        if (!_perFileErrors.contains(e.code)) rethrow;
        failures.add(UploadFailure(item.relativePath, e.message));
      }
      before += item.size;
    }
    return UploadReport(uploaded: uploaded, failures: failures);
  }

  static String _join(String a, String b) =>
      a.isEmpty ? b : (b.isEmpty ? a : '$a/$b');

  Future<void> _uploadOne(
    Space space,
    String folder,
    UploadItem item,
    void Function(int sent) progress,
  ) => uploadFile(space: space, folder: folder, item: item, onBytes: progress);

  /// Uploads ONE file to [folder] of [space].
  ///
  /// With [resumeId] (an upload started earlier, e.g. the app was closed midway), asks
  /// the server how much has arrived and continues from there. If the server no longer knows it
  /// (expired, or belongs to another file), starts a new upload.
  /// [onCreated] receives the upload id as soon as it exists, for callers that want to store it
  /// and resume later. [onBytes] receives the bytes of this file already sent.
  /// With [cancelOnGiveUp] set to `false`, giving up due to no network does NOT cancel the upload on
  /// the server (whoever stored the id resumes it later; it expires after 24 h).
  Future<void> uploadFile({
    required Space space,
    required String folder,
    required UploadItem item,
    String? resumeId,
    FutureOr<void> Function(String id)? onCreated,
    void Function(int sent)? onBytes,
    bool cancelOnGiveUp = true,
  }) async {
    String? id;
    var offset = 0;
    var chunk = _defaultChunk;
    if (resumeId != null) {
      try {
        final status = await _api.get('/uploads/$resumeId');
        if ((status['size'] as int?) == item.size) {
          id = resumeId;
          offset = status['offset'] as int;
          chunk = (status['chunkSize'] as int?) ?? chunk;
        } else {
          // The file changed since then: the old upload is no longer usable.
          await _api
              .delete('/uploads/$resumeId')
              .catchError((_) => <String, dynamic>{});
        }
      } on ApiException catch (e) {
        if (e.code != 'UPLOAD_NOT_FOUND') rethrow;
      }
    }
    if (id == null) {
      final created = await _api.post(
        '/uploads',
        query: {'space': space.name, ...extraQuery},
        data: {
          'path': folder,
          'name': item.name,
          'size': item.size,
          if (item.replace) 'replace': true,
        },
      );
      id = created['id'] as String;
      chunk = (created['chunkSize'] as int?) ?? _defaultChunk;
      await onCreated?.call(id);
    }
    if (offset > 0) onBytes?.call(offset); // when resuming, it was already here
    await _sendFrom(
      id,
      item,
      offset,
      chunk,
      (sent) => onBytes?.call(sent),
      cancelOnGiveUp: cancelOnGiveUp,
    );
  }

  /// Sends [item]'s chunks starting at [offset] until the server says it's done.
  Future<void> _sendFrom(
    String id,
    UploadItem item,
    int offset,
    int chunk,
    void Function(int sent) progress, {
    required bool cancelOnGiveUp,
  }) async {
    var failures = 0;
    while (true) {
      try {
        final end = min(offset + chunk, item.size);
        final start = offset;
        final result = await _api.patchChunk(
          '/uploads/$id',
          offset: start,
          length: end - start,
          data: item.openRead(start, end),
          onSendProgress: (sent, _) => progress(start + sent),
        );
        offset = result['offset'] as int;
        progress(offset);
        failures = 0;
        if (result['done'] == true) return;
      } on ApiException catch (e) {
        final retryable = _retryable(e);
        if (!retryable || ++failures > maxRetries) {
          // Permanent error (e.g. quota), or too many consecutive network failures.
          if (retryable && !cancelOnGiveUp) {
            rethrow; // the upload stays on the server, to resume later
          }
          // The server discards the upload.
          await _api
              .delete('/uploads/$id')
              .catchError((_) => <String, dynamic>{});
          rethrow;
        }
        await _delay(backoff(failures));
        try {
          final status = await _api.get('/uploads/$id');
          offset = status['offset'] as int;
        } on ApiException catch (e2) {
          if (!_retryable(e2)) rethrow;
          // The network is still down: the next loop iteration tries again.
        }
      }
    }
  }

  /// Worth retrying: no network, server problems, or the server
  /// has a different offset (ask how much arrived and continue).
  static bool _retryable(ApiException e) =>
      e.code == 'NETWORK_ERROR' ||
      e.code == 'UPLOAD_CONFLICT' ||
      (e.statusCode ?? 0) >= 500;

  /// 1 s, 2 s, 4 s, 8 s, 16 s, then 30 s.
  static Duration backoff(int failures) =>
      Duration(seconds: min(30, 1 << (failures - 1)));
}
