import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

import 'package:meu_cloud/core/api/api_client.dart';
import 'package:meu_cloud/core/api/api_exception.dart';

/// Pedido registado pelo [FakeApiClient].
class RecordedRequest {
  RecordedRequest(
    this.method,
    this.path, {
    this.query,
    this.data,
    this.headers,
  });

  final String method;
  final String path;
  final Map<String, dynamic>? query;
  final Object? data;
  final Map<String, String>? headers;
}

/// ApiClient falso: regista os pedidos e devolve respostas preparadas.
/// O [responder] pode devolver um mapa ou lançar uma excepção.
class FakeApiClient implements ApiClient {
  final List<RecordedRequest> requests = [];
  String? currentToken;

  @override
  String baseUrl = 'http://fake';

  @override
  String? publicBaseUrl;

  @override
  String get shareBaseUrl => publicBaseUrl ?? baseUrl;

  Future<Map<String, dynamic>> Function(RecordedRequest request) responder = (
    _,
  ) async => {};

  @override
  set token(String? value) => currentToken = value;

  @override
  String language = 'pt';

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
    Map<String, String>? headers,
  }) => _record(RecordedRequest('GET', path, query: query, headers: headers));

  @override
  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? query,
  }) => _record(RecordedRequest('DELETE', path, query: query));

  /// Resposta de [getBytes]. Por defeito falha (sem miniatura -> a app mostra o ícone).
  Future<Uint8List> Function(RecordedRequest request) bytesResponder =
      (_) async => throw const ApiException(
        code: 'PREVIEW_UNAVAILABLE',
        message: 'x',
        statusCode: 415,
      );

  @override
  Future<Map<String, dynamic>> putBytes(String path, Uint8List bytes) =>
      _record(RecordedRequest('PUT', path, data: bytes));

  /// Junta a stream e regista como um PUT normal (os testes veem os bytes enviados).
  @override
  Future<Map<String, dynamic>> putStream(
    String path,
    Stream<List<int>> data,
    int length,
  ) async {
    final all = BytesBuilder(copy: false);
    await for (final piece in data) {
      all.add(piece);
    }
    return _record(RecordedRequest('PUT', path, data: all.takeBytes()));
  }

  @override
  Future<Uint8List> getBytes(String path, {Map<String, dynamic>? query}) {
    final r = RecordedRequest('GET_BYTES', path, query: query);
    bytesRequests.add(r);
    return bytesResponder(r);
  }

  /// Pedidos de [getBytes] (à parte, para não mudar as contagens de [requests]).
  final List<RecordedRequest> bytesRequests = [];

  @override
  Future<Map<String, dynamic>> put(String path, {Object? data}) =>
      _record(RecordedRequest('PUT', path, data: data));

  @override
  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _record(RecordedRequest('PATCH', path, data: data));

  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) => _record(
    RecordedRequest('POST', path, query: query, data: data, headers: headers),
  );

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

  /// Callback de progresso do último pedaço enviado (envio retomável).
  void Function(int sent, int total)? lastChunkProgress;

  @override
  Future<Map<String, dynamic>> patchChunk(
    String path, {
    required int offset,
    required int length,
    required Stream<List<int>> data,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    lastChunkProgress = onSendProgress;
    // Lê o pedaço (como faria a rede) e regista quantos bytes eram.
    final bytes = await data.fold<int>(0, (n, c) => n + c.length);
    return _record(
      RecordedRequest(
        'PATCH',
        path,
        query: {'offset': offset, 'length': length},
        data: bytes,
      ),
    );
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
