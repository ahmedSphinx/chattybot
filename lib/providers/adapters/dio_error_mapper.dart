import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../errors.dart';

/// Maps a [DioException] to the appropriate [AppError] subclass.
///
/// Shared across all provider adapters. Provider-specific HTTP status codes
/// can be handled by passing a custom [statusMapper].
AppError mapDioError(
  DioException e, {
  String providerName = 'Provider',
  AppError Function(int status)? statusMapper,
}) {
  debugPrint('$providerName error: ${e.type} status=${e.response?.statusCode}');

  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
      return NetworkError(
        '$providerName: connection error. Check your network.',
      );

    case DioExceptionType.cancel:
      return const CancelledError();

    case DioExceptionType.badResponse:
      final status = e.response?.statusCode;
      if (status == null) return NetworkError('$providerName: no response.');

      // Let caller override specific codes first.
      if (statusMapper != null) {
        return statusMapper(status);
      }

      return _defaultStatusMap(status, providerName);

    default:
      // DioExceptionType.unknown fires when the server replies but Dio cannot
      // process the response (e.g. empty body on a 4xx, or a socket-level
      // error that isn't a clean timeout). Check the response status if
      // available before falling back to the generic message.
      final status = e.response?.statusCode;
      if (status != null) {
        if (statusMapper != null) return statusMapper(status);
        return _defaultStatusMap(status, providerName);
      }
      return NetworkError(
        '$providerName: unexpected error — ${e.message ?? e.type.name}.',
      );
  }
}

AppError _defaultStatusMap(int status, String provider) {
  if (status == 401 || status == 403) {
    return AuthError(
      '$provider: authentication failed. Check your API key in Settings.',
    );
  }
  if (status == 429) {
    return const RateLimitError();
  }
  if (status == 400) {
    return const InvalidRequestError();
  }
  if (status == 404) {
    return const ModelUnavailableError();
  }
  if (status >= 500) {
    return ProviderUnavailableError(
      '$provider: server error ($status). Try again later.',
    );
  }
  return NetworkError('$provider: HTTP $status.');
}
