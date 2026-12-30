/// Port of `cipher/RestrictedHttpFetch.kt`.
///
/// Bounded GET helpers that run on a redirect-disabled view of the caller's
/// HTTP client. `createNoRedirectClient` maps onto
/// [ZoozyHttpClient.noRedirects] from the foundation HTTP layer.
library;

import 'dart:async';

import '../http.dart';
import '../response_body.dart';

/// Bounded GET response: status, headers and (on success) the body.
///
/// // data class
class RestrictedTextResponse {
  /// HTTP status code (Ktor `HttpStatusCode`).
  final int statusCode;

  /// Response headers (names lowercased by the transport adapter).
  final Map<String, String> headers;

  /// The bounded body on a 2xx response; null otherwise.
  final String? body;

  const RestrictedTextResponse(this.statusCode, this.headers, this.body);
}

/// Mutable subset of Ktor's `HttpRequestBuilder` used by the restricted
/// fetch helpers: header entries plus the three timeout knobs.
///
/// Ktor's no-redirect client installs default timeouts (request 30 s,
/// connect 10 s, socket 10 s) which per-request `timeout {}` blocks
/// override. The foundation [ZoozyHttpRequest] exposes a single
/// whole-exchange timeout, so [requestTimeoutMillis] is used as that cap;
/// the connect and socket values are kept for API fidelity with the
/// Kotlin call sites.
class RestrictedRequestBuilder {
  final Map<String, String> headers = {};

  /// Whole-exchange request timeout in milliseconds.
  int requestTimeoutMillis = DEFAULT_REQUEST_TIMEOUT_MS;

  /// Connect timeout in milliseconds.
  int connectTimeoutMillis = DEFAULT_CONNECT_TIMEOUT_MS;

  /// Socket (inactivity) timeout in milliseconds.
  int socketTimeoutMillis = DEFAULT_SOCKET_TIMEOUT_MS;

  /// `header(name, value)` from the Ktor request builder.
  void header(String name, String value) => headers[name] = value;

  /// `timeout { requestTimeoutMillis = …; connectTimeoutMillis = …;
  /// socketTimeoutMillis = … }` from the Ktor request builder.
  void timeout({
    required int requestTimeoutMillis,
    required int connectTimeoutMillis,
    required int socketTimeoutMillis,
  }) {
    this.requestTimeoutMillis = requestTimeoutMillis;
    this.connectTimeoutMillis = connectTimeoutMillis;
    this.socketTimeoutMillis = socketTimeoutMillis;
  }
}

/// Executes a bounded GET on an already-isolated no-redirect client
/// (the caller obtained it via `client.noRedirects()` and owns its
/// lifetime).
///
/// A fresh client does not inherit the caller's timeouts; per-request
/// `timeout {}` blocks override these defaults.
Future<RestrictedTextResponse> getTextOnDirectClient(
  ZoozyHttpClient client,
  Uri url,
  int maxBytes, {
  FutureOr<bool> Function(String prefix)? stopWhen,
  void Function(RestrictedRequestBuilder)? configure,
}) async {
  final builder = RestrictedRequestBuilder();
  configure?.call(builder);
  final request = ZoozyHttpRequest(
    method: 'GET',
    url: url,
    headers: builder.headers,
    timeout: Duration(milliseconds: builder.requestTimeoutMillis),
  );
  final response = await client.openStream(request);
  final statusCode = response.statusCode;
  if (statusCode >= 200 && statusCode < 300) {
    final body = await bodyAsTextLimited(response, maxBytes, stopWhen: stopWhen);
    return RestrictedTextResponse(statusCode, response.headers, body);
  }
  await response.channel.cancel(null);
  return RestrictedTextResponse(statusCode, response.headers, null);
}

/// Uses the caller's engine without inheriting its redirect policy or
/// taking engine ownership.
///
/// The body is streamed, so [maxBytes] bounds memory and [stopWhen] can
/// end the download early.
Future<RestrictedTextResponse> getTextWithoutRedirects(
  ZoozyHttpClient client,
  Uri url,
  int maxBytes, {
  FutureOr<bool> Function(String prefix)? stopWhen,
  void Function(RestrictedRequestBuilder)? configure,
}) async {
  final directClient = client.noRedirects();
  try {
    return await getTextOnDirectClient(
      directClient,
      url,
      maxBytes,
      stopWhen: stopWhen,
      configure: configure,
    );
  } finally {
    directClient.close();
  }
}

const int DEFAULT_REQUEST_TIMEOUT_MS = 30000;
const int DEFAULT_CONNECT_TIMEOUT_MS = 10000;
const int DEFAULT_SOCKET_TIMEOUT_MS = 10000;
