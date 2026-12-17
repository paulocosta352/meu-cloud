import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:dio/dio.dart';

import '../../l10n/l10n.dart';
import 'api_exception.dart';

/// The app's single point of communication with the server.
/// Attaches the token to every request and converts all errors into [ApiException].
class ApiClient {
  ApiClient({required String baseUrl})
    : _dio = Dio(
        BaseOptions(
          baseUrl: '$baseUrl/api/v1',
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          // Lists in the query as `paths=a&paths=b` (e.g. downloading several files as a ZIP).
          listFormat: ListFormat.multi,
        ),
      );

  final Dio _dio;
  String? _token;

  /// Server address (without `/api/v1`). Can change at runtime (login screen).
  String get baseUrl =>
      _dio.options.baseUrl.replaceFirst(RegExp(r'/api/v1$'), '');
  set baseUrl(String value) => _dio.options.baseUrl = '$value/api/v1';

  /// The server's public address (domain or Tailscale with HTTPS), provided by the server
  /// after login. Public links use it: recipients may not be on our network.
  String? publicBaseUrl;

  /// Base URL for public links and file requests.
  String get shareBaseUrl => publicBaseUrl ?? baseUrl;

  /// Language of the server's error messages (Accept-Language header).
  set language(String code) => _dio.options.headers['Accept-Language'] = code;

  /// Set after login; `null` after logout.
  set token(String? value) => _token = value;

  /// Authentication headers, for widgets that make their own requests
  /// (e.g. Image.network, the video player).
  Map<String, String> get authHeaders => {
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// Full URL of an API route (e.g. to display an image).
  Uri uri(String path, {Map<String, String>? query}) =>
      Uri.parse('${_dio.options.baseUrl}$path').replace(queryParameters: query);

  Options get _options =>
      Options(headers: {if (_token != null) 'Authorization': 'Bearer $_token'});

  /// [_options] with extra headers (e.g. the setup wizard code).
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

  /// Binary response (e.g. thumbnails).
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

  /// Sends raw bytes (`application/octet-stream`), e.g. a vault chunk.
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

  /// Sends bytes as they are produced (e.g. encrypted chunk by chunk), without buffering
  /// them in memory. [length] is the exact total size.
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

  /// Runs the request and handles the response and errors consistently.
  Future<Map<String, dynamic>> _send(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      final response = await request();
      final data = response.data;
      // 204 responses (e.g. delete) have no body.
      return data is Map<String, dynamic> ? data : {};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// Sends one chunk of a resumable upload: [length] bytes starting at [offset].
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

  /// Uploads files (multipart/form-data). [onProgress] receives bytes sent and total.
  Future<Map<String, dynamic>> upload(
    String path, {
    required List<XFile> files,
    Map<String, dynamic>? query,
    void Function(int sent, int total)? onProgress,
  }) async {
    final form = FormData();
    // XFile works on mobile and in the browser; the file is streamed.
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

  /// Streams a download to [savePath] (the file is never fully held in memory).
  /// [onProgress] receives bytes received and total (-1 if the server doesn't report it).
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
