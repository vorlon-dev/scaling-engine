/// Zoozy's transport abstraction — the replacement for Ktor's `HttpClient`.
///
/// The core library is pure Dart and never imports `dart:io`; callers
/// inject an implementation. `package:zoozy/io.dart` provides one built on
/// `dart:io` for the Dart VM and Flutter mobile/desktop. Flutter web users
/// supply their own adapter (e.g. wrapping `package:http`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'errors.dart';

/// One part of a `multipart/form-data` body (Ktor `FormDataContent`).
class ZoozyFormPart {
  /// Form field name; null when this part is an unnamed binary payload.
  final String? name;

  /// Filename for file parts.
  final String? filename;

  /// Content type of the part body.
  final String? contentType;

  /// `String` or `List<int>`.
  final Object? body;

  const ZoozyFormPart({this.name, this.filename, this.contentType, this.body});
}

/// A multipart form body.
class ZoozyFormBody {
  final List<ZoozyFormPart> parts;
  final String boundary;

  ZoozyFormBody(this.parts, {String? boundary})
      : boundary = boundary ??
            'zoozy-${DateTime.now().microsecondsSinceEpoch}-'
                '${_randomToken()}';

  static String _randomToken() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(chars[DateTime.now().microsecond % chars.length]);
    }
    return buffer.toString();
  }

  /// Serializes the body to bytes.
  Uint8List encode() {
    final out = BytesBuilder();
    for (final part in parts) {
      out.add(utf8.encode('--$boundary\r\n'));
      final disposition = StringBuffer('form-data');
      if (part.name != null) disposition.write('; name="${part.name}"');
      if (part.filename != null) {
        disposition.write('; filename="${part.filename}"');
      }
      out.add(utf8.encode('Content-Disposition: $disposition\r\n'));
      if (part.contentType != null) {
        out.add(utf8
            .encode('Content-Type: ${part.contentType}\r\n'));
      }
      out.add(utf8.encode('\r\n'));
      final body = part.body;
      if (body is String) {
        out.add(utf8.encode(body));
      } else if (body is List<int>) {
        out.add(body);
      } else if (body != null) {
        throw ArgumentError('Unsupported form part body: ${body.runtimeType}');
      }
      out.add(utf8.encode('\r\n'));
    }
    out.add(utf8.encode('--$boundary--\r\n'));
    return out.takeBytes();
  }
}

/// A request: method, URL, headers, optional body and timeout.
class ZoozyHttpRequest {
  final String method;
  final Uri url;

  /// Header names may be given in any case; implementations should treat them
  /// case-insensitively (the dart:io adapter lowercases them).
  final Map<String, String> headers;

  /// A `String`, `List<int>`, `Stream<List<int>>` or [ZoozyFormBody].
  final Object? body;

  /// Per-request timeout, covering the whole exchange.
  final Duration? timeout;

  /// Upload progress callback (bytes sent so far, total if known).
  final void Function(int bytesSent, int? total)? onUpload;

  ZoozyHttpRequest({
    required this.method,
    required this.url,
    this.headers = const {},
    this.body,
    this.timeout,
    this.onUpload,
  });

  ZoozyHttpRequest copyWith({
    String? method,
    Uri? url,
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
    void Function(int, int?)? onUpload,
  }) =>
      ZoozyHttpRequest(
        method: method ?? this.method,
        url: url ?? this.url,
        headers: headers ?? this.headers,
        body: body ?? this.body,
        timeout: timeout ?? this.timeout,
        onUpload: onUpload ?? this.onUpload,
      );
}

/// A fully buffered response. Header names are lowercased.
class ZoozyHttpResponse {
  final int statusCode;
  final Map<String, String> headers;
  final List<int> bodyBytes;

  ZoozyHttpResponse(this.statusCode, this.headers, this.bodyBytes);

  factory ZoozyHttpResponse.empty(int statusCode, Map<String, String> headers) =>
      ZoozyHttpResponse(statusCode, headers, const []);

  /// Header lookup, case-insensitive (map keys are lowercased by adapters).
  String? header(String name) => headers[name.toLowerCase()];

  int? get contentLength => int.tryParse(header('content-length') ?? '');

  String get bodyText => String.fromCharCodes(bodyBytes);

  /// HTTP 2xx.
  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  Map<String, Object?> json() {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map<String, Object?>) return decoded;
    if (decoded is Map) return decoded.cast<String, Object?>();
    throw const FormatException('Response body is not a JSON object');
  }
}

/// A streaming response: status and headers first, bytes on demand.
class ZoozyStreamingResponse {
  final int statusCode;
  final Map<String, String> headers;
  final ZoozyByteChannel channel;

  ZoozyStreamingResponse(this.statusCode, this.headers, this.channel);

  String? header(String name) => headers[name.toLowerCase()];
}

/// The byte channel of a streaming response — the Ktor `ByteReadChannel`.
abstract class ZoozyByteChannel {
  /// Reads up to `limit` bytes into `buffer` at `offset`.
  /// Returns the count read; `0` at end of stream.
  Future<int> readInto(Uint8List buffer, int offset, int limit);

  /// Reads whatever is currently available, up to `limit`.
  Future<List<int>> read({int limit = 0}) async {
    final size = limit == 0 ? 8192 : limit;
    final buffer = Uint8List(size);
    final count = await readInto(buffer, 0, size);
    return buffer.sublist(0, count);
  }

  /// Cancels the underlying transfer. `cause` may be null for graceful stop.
  Future<void> cancel([Object? cause]) async {}
}

/// The client interface the core library codes against (Ktor `HttpClient`).
abstract class ZoozyHttpClient {
  /// Performs a request and returns the buffered response.
  Future<ZoozyHttpResponse> send(ZoozyHttpRequest request);

  /// Performs a request without buffering the body: status/headers arrive
  /// first and the body streams through [ZoozyStreamingResponse.channel].
  Future<ZoozyStreamingResponse> openStream(ZoozyHttpRequest request);

  /// A view of this client that never follows redirects (Ktor's
  /// `createNoRedirectClient`). Implementations may cache this.
  ZoozyHttpClient noRedirects();

  /// Whether a `Connection: close` request header makes the transport drop
  /// the connection afterwards (see `ConnectionRepeats` for the reason).
  bool get canCloseConnections;

  /// Releases underlying connections. After this, further calls should fail
  /// with [ZoozyCancellationException]-derived errors.
  void close();
}
