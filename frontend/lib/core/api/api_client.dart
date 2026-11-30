import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';

import '../../l10n/l10n.dart';
import 'api_exception.dart';

/// Único ponto de comunicação da app com o servidor.
/// Junta o token a cada pedido e converte todos os erros em [ApiException].
class ApiClient {
  ApiClient({required String baseUrl})
    : _dio = Dio(
        BaseOptions(
          baseUrl: '$baseUrl/api/v1',
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          // Listas na query como `paths=a&paths=b` (ex.: descarregar vários em ZIP).
          listFormat: ListFormat.multi,
        ),
      );

  final Dio _dio;
  String? _token;

  /// Endereço do servidor (sem `/api/v1`). Pode mudar em execução (ecrã de login).
  String get baseUrl =>
      _dio.options.baseUrl.replaceFirst(RegExp(r'/api/v1$'), '');
  set baseUrl(String value) => _dio.options.baseUrl = '$value/api/v1';

  /// Endereço público do servidor (domínio ou Tailscale com HTTPS), dado por ele depois do
  /// login. Os links públicos usam-no: quem os recebe pode não estar na nossa rede.
  String? publicBaseUrl;

  /// Base dos links públicos e dos pedidos de ficheiros.
  String get shareBaseUrl => publicBaseUrl ?? baseUrl;

  /// Língua das mensagens de erro do servidor (cabeçalho Accept-Language).
  set language(String code) => _dio.options.headers['Accept-Language'] = code;

  /// Definido depois do login; `null` depois do logout.
  set token(String? value) => _token = value;

  /// Cabeçalhos de autenticação, para widgets que fazem os seus próprios pedidos
  /// (ex.: Image.network, leitor de vídeo).
  Map<String, String> get authHeaders => {
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// URL completo de uma rota da API (ex.: para mostrar uma imagem).
  Uri uri(String path, {Map<String, String>? query}) =>
      Uri.parse('${_dio.options.baseUrl}$path').replace(queryParameters: query);

  Options get _options =>
      Options(headers: {if (_token != null) 'Authorization': 'Bearer $_token'});

  /// [_options] com cabeçalhos extra (ex.: o código do assistente inicial).
  Options _with(Map<String, String>? headers) => headers == null
      ? _options
      : Options(headers: {..._options.headers!, ...headers});

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) => _send(
    () => _dio.get(path, queryParameters: query, options: _with(headers)),
  );

  /// Resposta binária (ex.: miniaturas).
  Future<Uint8List> getBytes(String path, {Map<String, dynamic>? query}) async {
    try {
      final response = await _dio.get<List<int>>(
        path,
        queryParameters: query,
        options: _options.copyWith(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? query,
  }) =>
      _send(() => _dio.delete(path, queryParameters: query, options: _options));

  /// Envia bytes em bruto (`application/octet-stream`), ex.: um bloco do cofre.
  Future<Map<String, dynamic>> putBytes(String path, Uint8List bytes) => _send(
    () => _dio.put(
      path,
      data: Stream.value(bytes),
      options: _options.copyWith(
        contentType: 'application/octet-stream',
        headers: {..._options.headers!, 'Content-Length': '${bytes.length}'},
      ),
    ),
  );

  /// Envia bytes que vão sendo gerados (ex.: encriptados aos bocados), sem os juntar em
  /// memória. [length] é o tamanho total exato.
  Future<Map<String, dynamic>> putStream(
    String path,
    Stream<List<int>> data,
    int length,
  ) => _send(
    () => _dio.put(
      path,
      data: data,
      options: _options.copyWith(
        contentType: 'application/octet-stream',
        headers: {..._options.headers!, 'Content-Length': '$length'},
      ),
    ),
  );

  Future<Map<String, dynamic>> put(String path, {Object? data}) =>
      _send(() => _dio.put(path, data: data, options: _options));

  Future<Map<String, dynamic>> patch(String path, {Object? data}) =>
      _send(() => _dio.patch(path, data: data, options: _options));

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) => _send(
    () => _dio.post(
      path,
      data: data,
      queryParameters: query,
      options: _with(headers),
    ),
  );

  /// Executa o pedido e trata a resposta e os erros sempre da mesma forma.
  Future<Map<String, dynamic>> _send(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      final response = await request();
      final data = response.data;
      // Respostas 204 (ex.: apagar) não têm corpo.
      return data is Map<String, dynamic> ? data : {};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// Envia um pedaço de um envio retomável: [length] bytes a partir de [offset].
  Future<Map<String, dynamic>> patchChunk(
    String path, {
    required int offset,
    required int length,
    required Stream<List<int>> data,
    void Function(int sent, int total)? onSendProgress,
  }) => _send(
    () => _dio.patch(
      path,
      data: data,
      options: _options.copyWith(
        headers: {
          ..._options.headers!,
          'Content-Type': 'application/offset+octet-stream',
          'Upload-Offset': '$offset',
          Headers.contentLengthHeader: '$length',
        },
      ),
      onSendProgress: onSendProgress,
    ),
  );

  /// Envia ficheiros (multipart/form-data). [onProgress] recebe bytes enviados e total.
  Future<Map<String, dynamic>> upload(
    String path, {
    required List<XFile> files,
    Map<String, dynamic>? query,
    void Function(int sent, int total)? onProgress,
  }) async {
    final form = FormData();
    // XFile funciona no telemóvel e no browser; o ficheiro é lido em stream.
    for (final file in files) {
      form.files.add(
        MapEntry(
          'file',
          MultipartFile.fromStream(
            file.openRead,
            await file.length(),
            filename: file.name,
          ),
        ),
      );
    }
    return _send(
      () => _dio.post(
        path,
        data: form,
        queryParameters: query,
        options: _options,
        onSendProgress: onProgress,
      ),
    );
  }

  /// Descarrega para [savePath] em stream (o ficheiro nunca fica todo em memória).
  /// [onProgress] recebe bytes recebidos e total (-1 se o servidor não o indicar).
  Future<void> download(
    String path, {
    required String savePath,
    Map<String, dynamic>? query,
    void Function(int received, int total)? onProgress,
  }) async {
    await _send(
      () => _dio.download(
        path,
        savePath,
        queryParameters: query,
        options: _options,
        onReceiveProgress: onProgress,
      ),
    );
  }

  ApiException _toApiException(DioException e) {
    final response = e.response;
    if (response == null) return ApiException.network();

    final data = response.data;
    if (data is Map<String, dynamic>) {
      return ApiException.fromJson(data, response.statusCode);
    }
    return ApiException(
      code: 'UNKNOWN_ERROR',
      message: strings.errorUnexpectedResponse,
      statusCode: response.statusCode,
    );
  }
}
