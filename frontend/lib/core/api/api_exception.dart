import '../../l10n/l10n.dart';

/// Erro devolvido pela API (ou de rede), já interpretado.
/// Espelha o formato do backend: {error: { code, message, details, requestId } }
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

  /// Constroi a partir do JSON de erro do servidor.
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

  /// Sem resposta do servidor (sem rede, servidor desligado, timeout, etc).
  factory ApiException.network() =>
      ApiException(code: 'NETWORK_ERROR', message: strings.errorNetwork);

  bool get isUnauthenticated => code == 'UNAUTHENTICATED';
  bool get isRateLimited => code == 'RATE_LIMITED';

  @override
  String toString() => 'ApiException($code, $statusCode): $message';
}
