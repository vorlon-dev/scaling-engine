/// Port of `HttpResponseBody.kt`: reads a response body while enforcing a
/// byte limit before and during streaming.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'errors.dart';
import 'http.dart';

const int _defaultReadBufferSize = 8 * 1024;
const int _firstStopCheckBytes = 32 * 1024;

/// Reads the streamed body of [response] as text while enforcing [maxBytes].
///
/// Like the Kotlin original: [stopWhen] returns as soon as it accepts the
/// prefix read so far, and the rest of the body is cancelled. [stopWhen] is
/// checked at doubling intervals so a full read stays linear. Only effective
/// on streaming responses; a non-streaming call has already buffered the
/// whole body.
Future<String> bodyAsTextLimited(
  ZoozyStreamingResponse response,
  int maxBytes, {
  FutureOr<bool> Function(String prefix)? stopWhen,
}) async {
  requirePositive(maxBytes);
  final channel = response.channel;
  final declaredLength = _declaredLength(response);
  if (stopWhen == null && declaredLength != null && declaredLength > maxBytes) {
    await channel.cancel(null);
    throw ResponseTooLargeException(maxBytes);
  }

  final readBuffer = Uint8List(
      _defaultReadBufferSize < maxBytes ? _defaultReadBufferSize : maxBytes);
  var initialCapacity = declaredLength ?? _defaultReadBufferSize;
  final capacityCap = stopWhen != null
      ? (_firstStopCheckBytes * 2 < maxBytes
          ? _firstStopCheckBytes * 2
          : maxBytes)
      : maxBytes;
  if (initialCapacity > capacityCap) initialCapacity = capacityCap;
  if (initialCapacity < 0) initialCapacity = 0;
  var bytes = Uint8List(initialCapacity);
  var size = 0;
  var nextCheck = _firstStopCheckBytes;
  final decoded = stopWhen != null ? StringBuffer() : null;
  var decodedBytes = 0;
  try {
    while (true) {
      // Check the final legal prefix before a read can consume bytes beyond
      // the limit.
      final int readSize;
      if (size < maxBytes) {
        readSize =
            readBuffer.length < maxBytes - size ? readBuffer.length : maxBytes - size;
      } else {
        readSize = 1;
      }
      final count = await channel.readInto(readBuffer, 0, readSize == 0 ? 1 : readSize);
      if (count == 0) break;
      if (size > maxBytes - count) {
        throw ResponseTooLargeException(maxBytes);
      }
      if (size + count > bytes.length) {
        final grown = size + count > bytes.length * 2 ? size + count : bytes.length * 2;
        final target = grown > maxBytes ? maxBytes : grown;
        final next = Uint8List(target);
        next.setRange(0, size, bytes);
        bytes = next;
      }
      bytes.setRange(size, size + count, readBuffer.sublist(0, count));
      size += count;
      if (stopWhen != null && (size >= nextCheck || size == maxBytes)) {
        nextCheck = size * 2;
        final safeEnd = completeUtf8End(bytes, decodedBytes, size);
        if (safeEnd > decodedBytes) {
          decoded!.write(_decodeRange(bytes, decodedBytes, safeEnd));
          decodedBytes = safeEnd;
        }
        final prefix = decoded!.toString();
        if (await stopWhen(prefix)) {
          await channel.cancel(null);
          return prefix;
        }
      }
    }
  } catch (error) {
    await channel.cancel(error);
    rethrow;
  }
  if (decoded != null) {
    if (size > decodedBytes) {
      decoded.write(_decodeRange(bytes, decodedBytes, size));
    }
    return decoded.toString();
  }
  return _decodeRange(bytes, 0, size);
}

/// Reads a fully buffered response body as text with a size cap.
String bufferedBodyAsTextLimited(ZoozyHttpResponse response, int maxBytes) {
  requirePositive(maxBytes);
  if (response.bodyBytes.length > maxBytes) {
    throw ResponseTooLargeException(maxBytes);
  }
  return utf8.decode(response.bodyBytes, allowMalformed: true);
}

/// Reads the whole channel as bytes with a hard cap.
Future<List<int>> channelAsBytesLimited(
    ZoozyByteChannel channel, int maxBytes) async {
  requirePositive(maxBytes);
  final out = BytesBuilder();
  final buffer = Uint8List(8192 < maxBytes ? 8192 : maxBytes);
  while (true) {
    final count = await channel.readInto(buffer, 0, buffer.length);
    if (count == 0) break;
    if (out.length + count > maxBytes) {
      await channel.cancel(null);
      throw ResponseTooLargeException(maxBytes);
    }
    out.add(buffer.sublist(0, count));
  }
  return out.takeBytes();
}

void requirePositive(int maxBytes) {
  if (maxBytes <= 0) {
    throw ArgumentError('Maximum response size must be positive');
  }
}

String _decodeRange(Uint8List bytes, int from, int end) =>
    utf8.decode(bytes.sublist(from, end), allowMalformed: true);

int? _declaredLength(ZoozyStreamingResponse response) =>
    int.tryParse(response.header('content-length') ?? '');

/// Returns the largest index in `[from, limit]` that does not split a
/// trailing multi-byte UTF-8 sequence, so incremental decoding never emits
/// spurious replacement characters across chunk boundaries.
int completeUtf8End(Uint8List bytes, int from, int limit) {
  if (limit <= from) return from;
  var index = limit - 1;
  var continuations = 0;
  while (index >= from &&
      continuations < 3 &&
      (bytes[index] & 0xC0) == 0x80) {
    continuations++;
    index--;
  }
  if (index < from) return limit;
  final lead = bytes[index] & 0xFF;
  int expectedLength;
  if (lead < 0x80) {
    expectedLength = 1;
  } else if (lead >= 0xC2 && lead <= 0xDF) {
    expectedLength = 2;
  } else if (lead >= 0xE0 && lead <= 0xEF) {
    expectedLength = 3;
  } else if (lead >= 0xF0 && lead <= 0xF4) {
    expectedLength = 4;
  } else {
    return limit;
  }
  return limit - index < expectedLength ? index : limit;
}
