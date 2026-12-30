/// Port of `sabr/SabrUmpProcessor.kt` — converts framed UMP parts into
/// complete media segments and session-control events.
library;

import 'dart:typed_data';

import 'sabr_models.dart';
import 'sabr_proto_codec.dart';
import 'ump_reader.dart';

class SabrUmpProcessor {
  SabrUmpProcessor({
    int maxPartSize = UmpReader.DEFAULT_MAX_PART_SIZE,
    bool Function(SabrMediaHeader header)? shouldCollectMedia,
    this.maxCollectedSegmentSize = DEFAULT_MAX_COLLECTED_SEGMENT_SIZE,
    this.maxPendingMediaBytes = DEFAULT_MAX_PENDING_MEDIA_BYTES,
    this.maxResponseBytes = DEFAULT_MAX_RESPONSE_BYTES,
    bool Function(SabrMediaHeader header)? shouldDiscardMedia,
    this.maxResponseMediaBytes = 9223372036854775807,
  })  : _shouldCollectMedia = shouldCollectMedia ?? ((header) => true),
        _shouldDiscardMedia = shouldDiscardMedia ?? ((header) => false) {
    reader = UmpReader(
      maxPartSize: maxPartSize,
      maxPartSizeForType: (type) =>
          (type == UmpPartType.SABR_CONTEXT_UPDATE ||
              type == UmpPartType.NEXT_REQUEST_POLICY)
              ? MAX_CONTROL_PART_BYTES
              : maxPartSize,
    );
  }

  static const int INITIAL_SEGMENT_CAPACITY = 4 * 1024;
  static const int MAX_CONTROL_PART_BYTES = 128 * 1024;
  static const int MAX_RESPONSE_HEADERS = 4096;
  static const int COMPRESSION_NONE = 0;
  static const int DEFAULT_MAX_COLLECTED_SEGMENT_SIZE = 16 * 1024 * 1024;
  static const int DEFAULT_MAX_PENDING_MEDIA_BYTES = 32 * 1024 * 1024;
  static const int DEFAULT_MAX_RESPONSE_BYTES = 96 * 1024 * 1024;

  final bool Function(SabrMediaHeader header) _shouldCollectMedia;
  final bool Function(SabrMediaHeader header) _shouldDiscardMedia;
  final int maxCollectedSegmentSize;
  final int maxPendingMediaBytes;
  final int maxResponseBytes;
  final int maxResponseMediaBytes;

  late final UmpReader reader;
  final Map<int, _PendingSegment> pendingSegments = {};

  int get retainedMediaBufferCount =>
      pendingSegments.values.where((it) => it.bytes != null).length;

  int _pendingMediaBytes = 0;
  int _responseBytes = 0;
  int _responseMediaBytes = 0;
  int _responseHeaderCount = 0;
  bool _terminalProtection = false;
  _PendingSegment? _activeMediaSegment;
  bool _expectingMediaHeaderId = false;

  void resetForNextResponse() {
    reader.reset();
    pendingSegments.clear();
    _pendingMediaBytes = 0;
    _responseBytes = 0;
    _responseMediaBytes = 0;
    _responseHeaderCount = 0;
    _terminalProtection = false;
    _activeMediaSegment = null;
    _expectingMediaHeaderId = false;
  }

  List<SabrEvent> feed(Uint8List chunk) => feedLength(chunk, chunk.length);

  List<SabrEvent> feedLength(
    Uint8List chunk,
    int length,
  ) {
    if (_terminalProtection) return const [];
    final events = <SabrEvent>[];
    feedInto(chunk, length, events.add);
    return events;
  }

  void feedInto(
    Uint8List chunk,
    int length,
    void Function(SabrEvent event) onEvent,
  ) {
    if (_terminalProtection) return;
    _accountResponseBytes(length);
    reader.feedStreaming(
      chunk: chunk,
      offset: 0,
      length: length,
      streamPartType: UmpPartType.MEDIA,
      onStreamStart: (type, size) {
        if (size == 0) throw SabrProtocolException('Empty UMP MEDIA part');
        _activeMediaSegment = null;
        _expectingMediaHeaderId = true;
        return true;
      },
      onStreamChunk: (data, from, to) {
        _appendMediaSlice(data, from, to);
        return true;
      },
      onStreamEnd: () {
        _activeMediaSegment = null;
        _expectingMediaHeaderId = false;
        return true;
      },
      onPart: (type, data, from, to) {
        final event = _process(type, data, from, to);
        if (event != null) {
          onEvent(event);
          if (event is SabrEventStreamProtectionStatus && event.status >= 3) {
            _terminalProtection = true;
          }
        }
        return !_terminalProtection;
      },
    );
  }

  void _accountResponseBytes(int bytes) {
    if (bytes < 0) {
      throw ArgumentError('Response byte count must not be negative');
    }
    if (_responseBytes > maxResponseBytes - bytes) {
      throw SabrProtocolException(
          'SABR response exceeded $maxResponseBytes bytes');
    }
    _responseBytes += bytes;
  }

  void finish() {
    if (_terminalProtection) return;
    reader.finish();
    if (pendingSegments.isNotEmpty) {
      throw SabrProtocolException(
          'SABR response ended with incomplete media headers: '
          '${(pendingSegments.keys.toList()..sort()).join(', ')}');
    }
  }

  SabrEvent? _process(
    int type,
    Uint8List data,
    int from,
    int to,
  ) {
    if (type == UmpPartType.MEDIA_HEADER) {
      if (++_responseHeaderCount > MAX_RESPONSE_HEADERS) {
        throw SabrProtocolException(
            'SABR response exceeded the media header limit');
      }
      final header = SabrProtoCodec.decodeMediaHeader(data, from, to);
      if (pendingSegments.containsKey(header.headerId)) {
        throw SabrProtocolException(
            'Duplicate SABR media header ID ${header.headerId}');
      }
      final selected = _shouldCollectMedia(header);
      if (selected && header.compressionAlgorithm != COMPRESSION_NONE) {
        throw SabrProtocolException(
            'Unsupported compression ${header.compressionAlgorithm} for SABR media segment');
      }
      if (selected && header.contentLength > maxCollectedSegmentSize) {
        throw SabrProtocolException(
            'SABR segment is too large: ${header.contentLength} bytes');
      }
      pendingSegments[header.headerId] = _PendingSegment(
          header, selected, selected && !_shouldDiscardMedia(header));
      return SabrEventMediaHeader(header);
    }

    if (type == UmpPartType.MEDIA_END) return _finalizeMedia(data, from, to);

    if (type == UmpPartType.FORMAT_INITIALIZATION_METADATA) {
      return SabrEventFormatInitialized(
          SabrProtoCodec.decodeFormatInitialization(data, from, to));
    }

    if (type == UmpPartType.NEXT_REQUEST_POLICY) {
      return SabrProtoCodec.decodeNextRequestPolicy(data, from, to);
    }

    if (type == UmpPartType.SABR_REDIRECT) {
      final url = SabrProtoCodec.decodeRedirect(data, from, to);
      return url != null ? SabrEventRedirect(url) : null;
    }

    if (type == UmpPartType.SABR_ERROR) {
      return SabrProtoCodec.decodeError(data, from, to);
    }

    if (type == UmpPartType.RELOAD_PLAYER_RESPONSE) {
      return const SabrEventReloadPlayerResponse();
    }

    if (type == UmpPartType.SABR_CONTEXT_UPDATE) {
      final context = SabrProtoCodec.decodeContextUpdate(data, from, to);
      return context != null ? SabrEventContextUpdate(context) : null;
    }

    if (type == UmpPartType.STREAM_PROTECTION_STATUS) {
      return SabrProtoCodec.decodeStreamProtectionStatus(data, from, to);
    }

    if (type == UmpPartType.SABR_CONTEXT_SENDING_POLICY) {
      return SabrProtoCodec.decodeContextSendingPolicy(data, from, to);
    }

    if (type == UmpPartType.END_OF_TRACK) {
      return const SabrEventEndOfTrack();
    }

    return null;
  }

  void _appendMediaSlice(
    Uint8List data,
    int from,
    int to,
  ) {
    var pos = from;
    if (_expectingMediaHeaderId) {
      if (pos >= to) return;
      final headerId = data[pos++] & 0xff;
      final pending = pendingSegments[headerId];
      if (pending == null) {
        throw SabrProtocolException(
            'UMP MEDIA refers to unknown header ID $headerId');
      }
      _activeMediaSegment = pending;
      _expectingMediaHeaderId = false;
    }
    final segment = _activeMediaSegment!;
    final payloadSize = to - pos;
    if (payloadSize <= 0) return;
    final destinationOffset = segment.byteCount;
    segment.byteCount += payloadSize;
    if (segment.header.contentLength > 0 &&
        segment.byteCount > segment.header.contentLength) {
      throw SabrProtocolException(
          'SABR segment ${segment.header.sequenceNumber} exceeded its content length');
    }
    if (segment.selected && segment.byteCount > maxCollectedSegmentSize) {
      throw SabrProtocolException(
          'SABR segment is too large: ${segment.byteCount} bytes');
    }
    if (!segment.collect) return;
    Uint8List? bytes = segment.bytes;
    if (bytes == null || bytes.length < segment.byteCount) {
      final int capacity;
      if (segment.header.contentLength > 0) {
        capacity = segment.header.contentLength;
      } else {
        final growthBase =
            bytes != null ? bytes.length : INITIAL_SEGMENT_CAPACITY ~/ 2;
        var grown =
            segment.byteCount > growthBase * 2 ? segment.byteCount : growthBase * 2;
        if (grown > maxCollectedSegmentSize) grown = maxCollectedSegmentSize;
        capacity = grown;
      }
      // Reserve both buffers during growth; the previous allocation is
      // still live during the copy.
      _reservePendingBytes(segment, capacity);
      final expanded = Uint8List(capacity);
      if (bytes != null) {
        expanded.setRange(0, destinationOffset, bytes);
      }
      final previousCapacity = bytes?.length ?? 0;
      _pendingMediaBytes -= previousCapacity;
      segment.reservedBytes -= previousCapacity;
      bytes = expanded;
      segment.bytes = expanded;
    }
    bytes!.setRange(destinationOffset, destinationOffset + payloadSize, data, pos);
  }

  void _reservePendingBytes(
    _PendingSegment segment,
    int bytes,
  ) {
    if (_pendingMediaBytes + bytes > maxPendingMediaBytes) {
      throw SabrProtocolException(
          'SABR pending media exceeded $maxPendingMediaBytes bytes');
    }
    _pendingMediaBytes += bytes;
    segment.reservedBytes += bytes;
  }

  /// Copies what an unfinished segment has received beyond the offset
  /// [sentBytes] gives for its header; null skips it. [SabrEventSegment]
  /// always keeps some bytes to deliver: a segment that has all its bytes
  /// is left to it, and one of unknown length holds its latest byte back.
  /// A copy that would exceed the memory limit is left to it too.
  SabrSegment? partialSegment(int? Function(SabrMediaHeader header) sentBytes) {
    for (final pending in pendingSegments.values) {
      final bytes = pending.bytes;
      if (bytes == null) continue;
      final length = pending.header.contentLength;
      if (length > 0 && pending.byteCount >= length) continue;
      final sent = sentBytes(pending.header);
      if (sent == null) continue;
      final end = length > 0 ? pending.byteCount : pending.byteCount - 1;
      if (end > sent && _pendingMediaBytes + (end - sent) <= maxPendingMediaBytes) {
        return SabrSegment(pending.header, bytes.sublist(sent, end));
      }
    }
    return null;
  }

  SabrEventSegment? _finalizeMedia(
    Uint8List data,
    int from,
    int to,
  ) {
    if (from >= to) {
      throw SabrProtocolException('Empty UMP MEDIA_END part');
    }
    final headerId = data[from] & 0xff;
    final pending = pendingSegments.remove(headerId);
    if (pending == null) {
      throw SabrProtocolException(
          'UMP MEDIA_END refers to unknown header ID $headerId');
    }
    if (pending.header.contentLength > 0 &&
        pending.byteCount != pending.header.contentLength) {
      throw SabrProtocolException(
          'SABR segment ${pending.header.sequenceNumber} has '
          '${pending.byteCount} bytes, expected ${pending.header.contentLength}');
    }
    if (!pending.selected) return null;
    if (pending.byteCount == 0) {
      throw SabrProtocolException('Empty selected SABR media segment');
    }
    if (_responseMediaBytes > maxResponseMediaBytes - pending.byteCount) {
      throw SabrProtocolException(
          'SABR response media exceeded the memory limit');
    }
    _responseMediaBytes += pending.byteCount;
    if (!pending.collect) return null;
    final buffer = pending.bytes!;
    final size = pending.byteCount;
    final Uint8List bytes;
    if (buffer.length == size) {
      bytes = buffer;
    } else {
      _reservePendingBytes(pending, size);
      bytes = buffer.sublist(0, size);
    }
    _pendingMediaBytes -= pending.reservedBytes;
    return SabrEventSegment(SabrSegment(pending.header, bytes));
  }
}

class _PendingSegment {
  final SabrMediaHeader header;
  final bool selected;
  final bool collect;
  Uint8List? bytes;
  int byteCount = 0;
  int reservedBytes = 0;

  _PendingSegment(this.header, this.selected, this.collect);
}
