import 'package:dio/dio.dart';

/// Typed network failures. The data layer converts every [DioException] into
/// one of these so nothing above it depends on dio.
sealed class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  /// Whether retrying later could succeed (used by the sync backoff).
  bool get isRetryable;

  @override
  String toString() => message;

  static ApiException fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const TimeoutApiException();
      case DioExceptionType.connectionError:
        return const NoConnectionException();
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode ?? 0;
        return ServerException(code);
      case DioExceptionType.cancel:
        return const RequestCancelledException();
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return UnknownApiException(e.message ?? 'Unexpected network error');
    }
  }
}

class NoConnectionException extends ApiException {
  const NoConnectionException() : super('No internet connection');
  @override
  bool get isRetryable => true;
}

class TimeoutApiException extends ApiException {
  const TimeoutApiException() : super('The server took too long to respond');
  @override
  bool get isRetryable => true;
}

class ServerException extends ApiException {
  ServerException(this.statusCode) : super('Server error ($statusCode)');
  final int statusCode;

  /// 4xx (except 408 and 429) means the request itself is wrong; retrying
  /// will not help. A 404 on update or delete means the record no longer
  /// exists on the server.
  @override
  bool get isRetryable =>
      statusCode >= 500 || statusCode == 408 || statusCode == 429;

  bool get isNotFound => statusCode == 404;
}

class RequestCancelledException extends ApiException {
  const RequestCancelledException() : super('Request cancelled');
  @override
  bool get isRetryable => true;
}

class UnknownApiException extends ApiException {
  const UnknownApiException(super.message);
  @override
  bool get isRetryable => true;
}
