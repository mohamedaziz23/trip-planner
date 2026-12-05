class FieldError {
  const FieldError(this.path, this.message);
  final String path;
  final String message;
}

/// The API answered with a 4xx/5xx envelope `{ data, message, errors }`.
class ApiException implements Exception {
  const ApiException(this.status, this.message, {this.errors = const [], this.data});

  final int status;
  final String message;
  final List<FieldError> errors;

  /// `data` of the error envelope (e.g. the server copy on a 409 conflict).
  final dynamic data;

  String? fieldError(String path) {
    for (final e in errors) {
      if (e.path == path) return e.message;
    }
    return null;
  }

  @override
  String toString() => 'ApiException($status): $message';
}

/// The request never reached the API (offline, DNS, timeout, proxy error page...).
class NetworkException implements Exception {
  const NetworkException([this.message = 'You appear to be offline', this.cause]);
  final String message;

  /// The low-level error (DioException...), for diagnostics only.
  final Object? cause;

  @override
  String toString() => cause == null ? message : '$message ($cause)';
}

/// Message that can be shown to the user for any error.
String errorMessage(Object? err) {
  if (err is ApiException) return err.message;
  if (err is NetworkException) return err.message;
  return 'Something went wrong';
}
