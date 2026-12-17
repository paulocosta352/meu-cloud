import '../../l10n/l10n.dart';

/// An error returned by the API (or a network error), already parsed.
/// Mirrors the backend format: {error: { code, message, details, requestId } }
class ApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;
  final String? requestId;
  final Object? details;

  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.requestId,
    this.details,
  });

  /// Builds from the server's error JSON.
  factory ApiException.fromJson(Map<String, dynamic> json, int? statusCode) {
    final error = json['error'] as Map<String, dynamic>?;

    return ApiException(
      code: error?['code'] as String? ?? 'UNKNOWN_ERROR',
      message: error?['message'] as String? ?? strings.errorUnknown,
      statusCode: statusCode,
      requestId: error?['requestId'] as String?,
      details: error?['details'],
    );
  }

  /// No response from the server (no network, server down, timeout, etc.).
  factory ApiException.network() =>
      ApiException(code: 'NETWORK_ERROR', message: strings.errorNetwork);

  bool get isUnauthenticated => code == 'UNAUTHENTICATED';
  bool get isRateLimited => code == 'RATE_LIMITED';

  @override
  String toString() => 'ApiException($code, $statusCode): $message';
}
