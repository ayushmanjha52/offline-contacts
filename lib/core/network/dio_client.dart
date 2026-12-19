import 'package:dio/dio.dart';

/// Builds the shared [Dio] instance with timeouts suited to a mobile app.
Dio buildDio({String baseUrl = 'https://dummyjson.com'}) {
  return Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 10),
      headers: const {'Content-Type': 'application/json'},
    ),
  );
}
