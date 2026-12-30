/// dart:io transport for Zoozy — implements [ZoozyHttpClient] on the
/// HttpClient from `dart:io`. Works on the Dart VM and on Flutter
/// mobile/desktop (not web — supply a custom adapter there).
///
/// ```dart
/// import 'package:zoozy/zoozy.dart';
/// import 'package:zoozy/io.dart';
///
/// final innerTube = InnerTube(IoZoozyHttpClient());
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'src/errors.dart';
import 'src/http.dart';

/// A [ZoozyHttpClient] backed by `dart:io`.
class IoZoozyHttpClient implements ZoozyHttpClient {
  final io.HttpClient _client;
  final bool _noRedirects;

  IoZoozyHttpClient({Duration? connectionTimeout})
      : _client = io.HttpClient()
          ..connectionTimeout = connectionTimeout ?? const Duration(seconds: 20),
        _noRedirects = false;

  IoZoozyHttpClient._(this._client, this._noRedirects);

  @override
  bool get canCloseConnections => true;

  @override
  ZoozyHttpClient noRedirects() {
    if (_noRedirects) return this;
    return IoZoozyHttpClient._(_client, true);
  }

  /// The underlying dart:io client, for callers that need to tune it.
  io.HttpClient get rawClient => _client;

  @override
  Future<ZoozyHttpResponse> send(ZoozyHttpRequest request) async {
    final streaming = await openStream(request);
    final out = BytesBuilder();
    const chunkSize = 64 * 1024;
    final buffer = Uint8List(chunkSize);
    while (true) {
      final count = await streaming.channel.readInto(buffer, 0, chunkSize);
      if (count == 0) break;
      out.add(buffer.sublist(0, count));
    }
    return ZoozyHttpResponse(
      streaming.statusCode,
      streaming.headers,
      out.takeBytes(),
    );
  }

  @override
  Future<ZoozyStreamingResponse> openStream(ZoozyHttpRequest request) async {
    final io.HttpClientRequest ioRequest;
    try {
      ioRequest = await _client.openUrl(request.method, request.url);
    } on io.SocketException catch (error) {
      throw ZoozyIOException(error);
    }

    ioRequest.followRedirects = !_noRedirects;
    ioRequest.maxRedirects = _noRedirects ? 0 : 5;
    // Note: dart:io only follows redirects for GET/HEAD requests, which
    // matches the Kotlin port's checkHttpMethod behaviour for POSTs.
    for (final entry in request.headers.entries) {
      ioRequest.headers.set(entry.key, entry.value);
    }

    final body = request.body;
    final uploadProgress = request.onUpload;
    try {
      if (body is String) {
        final bytes = utf8.encode(body);
        ioRequest.add(bytes);
        uploadProgress?.call(bytes.length, bytes.length);
      } else if (body is List<int>) {
        if (uploadProgress == null) {
          ioRequest.add(body);
        } else {
          const chunkSize = 64 * 1024;
          var sent = 0;
          for (var offset = 0; offset < body.length; offset += chunkSize) {
            final end = (offset + chunkSize) > body.length
                ? body.length
                : offset + chunkSize;
            ioRequest.add(body.sublist(offset, end));
            await ioRequest.flush();
            sent = end;
            uploadProgress(sent, body.length);
          }
        }
      } else if (body is Stream<List<int>>) {
        // Streaming upload: forward chunks without buffering the file.
        var sent = 0;
        await for (final chunk in body) {
          ioRequest.add(chunk);
          await ioRequest.flush();
          sent += chunk.length;
          uploadProgress?.call(sent, null);
        }
      } else if (body is ZoozyFormBody) {
        final encoded = body.encode();
        ioRequest.headers.set(io.HttpHeaders.contentTypeHeader,
            'multipart/form-data; boundary=${body.boundary}');
        ioRequest.add(encoded);
        uploadProgress?.call(encoded.length, encoded.length);
      } else if (body != null) {
        throw ArgumentError('Unsupported request body: ${body.runtimeType}');
      }
      await ioRequest.flush();
    } on io.SocketException catch (error) {
      throw ZoozyIOException(error);
    }

    final io.HttpClientResponse ioResponse;
    try {
      if (request.timeout != null) {
        ioResponse = await ioRequest.done.timeout(request.timeout!);
      } else {
        ioResponse = await ioRequest.done;
      }
    } on TimeoutException {
      ioRequest.abort();
      throw ZoozyRequestTimeoutException();
    } on io.SocketException catch (error) {
      if (error.message.contains('timed out')) {
        throw ZoozyRequestTimeoutException();
      }
      throw ZoozyIOException(error);
    } on io.HttpException catch (error) {
      throw ZoozyIOException(error);
    }

    final headers = <String, String>{};
    ioResponse.headers.forEach((name, values) {
      headers[name.toLowerCase()] = values.join(', ');
    });

    return ZoozyStreamingResponse(
      ioResponse.statusCode,
      headers,
      _ResponseByteChannel(ioResponse),
    );
  }

  @override
  void close() {
    _client.close(force: true);
  }
}

class _ResponseByteChannel extends ZoozyByteChannel {
  final io.HttpClientResponse _response;
  StreamIterator<List<int>>? _iterator;
  Uint8List? _stash;
  int _stashOffset = 0;
  bool _closed = false;

  _ResponseByteChannel(this._response);

  @override
  Future<int> readInto(Uint8List buffer, int offset, int limit) async {
    if (_closed || limit <= 0) return 0;
    if (offset < 0 || offset + limit > buffer.length) {
      throw RangeError('Invalid read range');
    }
    final stash = _stash;
    if (stash != null && _stashOffset < stash.length) {
      final available = stash.length - _stashOffset;
      final count = available < limit ? available : limit;
      buffer.setRange(offset, offset + count, stash, _stashOffset);
      _stashOffset += count;
      if (_stashOffset >= stash.length) {
        _stash = null;
        _stashOffset = 0;
      }
      return count;
    }
    _stash = null;
    _stashOffset = 0;

    final iterator = _iterator ??= StreamIterator<List<int>>(_response);
    final hasMore = await iterator.moveNext();
    if (!hasMore) return 0;
    final chunk = iterator.current;
    final count = chunk.length < limit ? chunk.length : limit;
    buffer.setRange(offset, offset + count, chunk.sublist(0, count));
    if (count < chunk.length) {
      _stash = Uint8List.fromList(chunk);
      _stashOffset = count;
    }
    return count;
  }

  @override
  Future<void> cancel([Object? cause]) async {
    if (_closed) return;
    _closed = true;
    try {
      await _iterator?.cancel();
    } catch (_) {}
    _stash = null;
    try {
      final socket = await _response.detachSocket();
      socket.destroy();
    } catch (_) {}
  }
}
