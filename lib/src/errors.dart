/// Shared exception types for the Zoozy port.
///
/// Dart has no Ktor `IOException`/`HttpRequestTimeoutException` in pure
/// libraries, so transport-level failure types live here and the dart:io
/// adapter (`package:zoozy/io.dart`) maps socket errors onto them.
library;

/// A bounded response body exceeded its limit; deterministic, so callers
/// should not retry it. Port of `ResponseTooLargeException`.
class ResponseTooLargeException extends Error {
  final int maxBytes;

  ResponseTooLargeException(this.maxBytes);

  @override
  String toString() => 'ResponseTooLargeException: Response exceeded the '
      '$maxBytes byte limit';
}

/// Transport-level IO failure (socket errors, DNS, closed connections).
/// Maps to Ktor's `IOException`.
class ZoozyIOException extends Error {
  final Object? cause;

  ZoozyIOException([this.cause]);

  @override
  String toString() =>
      'ZoozyIOException${cause == null ? '' : ': $cause'}';
}

/// Request timed out. Maps to Ktor's `HttpRequestTimeoutException`.
class ZoozyRequestTimeoutException extends ZoozyIOException {
  ZoozyRequestTimeoutException() : super('Request timed out');

  @override
  String toString() => 'ZoozyRequestTimeoutException: Request timed out';
}

/// Cooperative cancellation, mapped from Kotlin's `CancellationException`.
/// Thrown by `CancellationToken.ensureActive()` and by scopes.
class ZoozyCancellationException implements Exception {
  final String? message;

  ZoozyCancellationException([this.message]);

  @override
  String toString() =>
      'ZoozyCancellationException${message == null ? '' : ': $message'}';
}

/// The InnerTube instance was already closed. Port of the closed-client
/// `CancellationException("InnerTube is closed")`.
class InnerTubeClosedException extends ZoozyCancellationException {
  InnerTubeClosedException() : super('InnerTube is closed');
}

/// A response failed with an HTTP error status after all retries.
class HttpStatusException extends ZoozyIOException {
  final int statusCode;

  HttpStatusException(this.statusCode) : super('HTTP $statusCode');

  @override
  String toString() => 'HttpStatusException: HTTP $statusCode';
}
