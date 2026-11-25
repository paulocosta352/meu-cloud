import 'dart:io';

import 'package:cross_file/cross_file.dart';

import 'package:meu_cloud/core/api/api_client.dart';

/// Pedido registado pelo [FakeApiClient].
class RecordedRequest {
  RecordedRequest(this.method, this.path, {this.query, this.data});

  final String method;
  final String path;
  final Map<String, dynamic>? query;
  final Object? data;
}

/// ApiClient falso: regista os pedidos e devolve respostas preparadas.
/// O [responder] pode devolver um mapa ou lançar uma excepção.
class FakeApiClient implements ApiClient {
  final List<RecordedRequest> requests = [];
  String? currentToken;

  @override
  String baseUrl = 'http://fake';

  Future<Map<String, dynamic>> Function(RecordedRequest request) responder = (
    _,
  ) async => {};

  @override
  set token(String? value) => currentToken = value;

  @override
  Map<String, String> get authHeaders => {
    if (currentToken != null) 'Authorization': 'Bearer $currentToken',
  };

  @override
  Uri uri(String path, {Map<String, String>? query}) =>
      Uri.parse('http://fake/api/v1$path').replace(queryParameters: query);

  Future<Map<String, dynamic>> _record(RecordedRequest r) {
    requests.add(r);
    return responder(r);
  }

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) => _record(RecordedRequest('GET', path, query: query));

  @override
  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? query,
  }) => _record(RecordedRequest('DELETE', path, query: query));

  @override
  Future<Map<String, dynamic>> put(String path, {Object? data}) =>
      _record(RecordedRequest('PUT', path, data: data));

  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
  }) => _record(RecordedRequest('POST', path, query: query, data: data));

  @override
  Future<Map<String, dynamic>> upload(
    String path, {
    required List<XFile> files,
    Map<String, dynamic>? query,
    void Function(int sent, int total)? onProgress,
  }) {
    lastOnProgress = onProgress;
    return _record(RecordedRequest('UPLOAD', path, query: query, data: files));
  }

  /// Callback de progresso recebido no último upload (para simular envio).
  void Function(int sent, int total)? lastOnProgress;

  /// Bytes que o [download] falso escreve em `savePath`.
  List<int> downloadBytes = [1, 2, 3];

  /// Callback de progresso recebido no último download.
  void Function(int received, int total)? lastDownloadProgress;

  @override
  Future<void> download(
    String path, {
    required String savePath,
    Map<String, dynamic>? query,
    void Function(int received, int total)? onProgress,
  }) async {
    lastDownloadProgress = onProgress;
    await _record(
      RecordedRequest('DOWNLOAD', path, query: query, data: savePath),
    );
    onProgress?.call(downloadBytes.length, downloadBytes.length);
    await File(savePath).writeAsBytes(downloadBytes);
  }
}
