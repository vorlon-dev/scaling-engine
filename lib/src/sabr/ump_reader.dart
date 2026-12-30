/// Port of `sabr/UmpReader.kt` — incremental reader for YouTube's UMP
/// framing.
library;

import 'dart:typed_data';

import 'sabr_models.dart';

/// // data class
class UmpPart {
  final int type;
  final Uint8List data;

  const UmpPart(this.type, this.data);

  @override
  bool operator ==(Object other) =>
      other is UmpPart &&
      other.type == type &&
      other._bytesEquals(data);

  @override
  int get hashCode => 31 * type + Object.hashAll(data);
}

extension on UmpPart {
  bool _bytesEquals(Uint8List other) {
    if (data.length != other.length) return false;
    for (var i = 0; i < data.length; i++) {
      if (data[i] != other[i]) return false;
    }
    return true;
  }
}

/// Incremental reader for YouTube's UMP framing.
class UmpReader {
  UmpReader({
    this.maxPartSize = DEFAULT_MAX_PART_SIZE,
    int Function(int type)? maxPartSizeForType,
  }) : _maxPartSizeForType = maxPartSizeForType ?? ((type) => maxPartSize);

  final int maxPartSize;
  final int Function(int type) _maxPartSizeForType;

  Uint8List _buffer = Uint8List(0);
  int _start = 0;
  int _end = 0;
  int _streamingPartType = -1;
  int _streamingRemainingBytes = 0;

  static const int DEFAULT_MAX_PART_SIZE = 8 * 1024 * 1024;
  static const int _DEFAULT_BUFFER_SIZE = 8 * 1024;
  static const int _MAX_RETAINED_BUFFER_SIZE = 128 * 1024;
  static const int _MAX_HEADER_BYTES = 10;
  static const int _MAX_PENDING_BYTES = 16 * 1024 * 1024;
  static const int _INCOMPLETE_VARINT = -1;

  void reset() {
    _start = 0;
    _end = 0;
    _streamingPartType = -1;
    _streamingRemainingBytes = 0;
    if (_buffer.length > _MAX_RETAINED_BUFFER_SIZE) {
      _buffer = Uint8List(0);
    }
  }

  List<UmpPart> feed(Uint8List chunk) => feedRange(chunk, 0, chunk.length);

  List<UmpPart> feedRange(
    Uint8List chunk,
    int offset,
    int length,
  ) {
    final parts = <UmpPart>[];
    feedInto(chunk, offset, length, (type, data, from, to) {
      parts.add(UmpPart(type, data.sublist(from, to)));
      return true;
    });
    return parts;
  }

  /// Calls [onPart] with each complete part's payload as
  /// `data[from, to)`, without copying it. The range is only valid during
  /// the callback. Return false to stop before the next part.
  void feedInto(
    Uint8List chunk,
    int offset,
    int length,
    bool Function(int type, Uint8List data, int from, int to) onPart,
  ) {
    feedStreaming(
      chunk: chunk,
      offset: offset,
      length: length,
      streamPartType: -1,
      onStreamStart: (type, size) => true,
      onStreamChunk: (data, from, to) => true,
      onStreamEnd: () => true,
      onPart: onPart,
    );
  }

  /// Parses UMP parts from `chunk[offset, offset + length)`, streaming
  /// parts of [streamPartType] directly from input chunks without staging
  /// their full payload in the buffer.
  void feedStreaming({
    required Uint8List chunk,
    required int offset,
    required int length,
    required int streamPartType,
    required bool Function(int type, int size) onStreamStart,
    required bool Function(Uint8List data, int from, int to) onStreamChunk,
    required bool Function() onStreamEnd,
    required bool Function(int type, Uint8List data, int from, int to) onPart,
  }) {
    if (!(offset >= 0 && length >= 0 && offset <= chunk.length - length)) {
      throw ArgumentError('Invalid UMP input range');
    }
    var chunkPos = offset;
    final chunkEnd = offset + length;

    while (true) {
      // Drain an active streamed part from pending buffer bytes first,
      // then directly from chunk.
      if (_streamingPartType >= 0) {
        if (_streamingRemainingBytes == 0) {
          _streamingPartType = -1;
          if (!onStreamEnd()) return;
          continue;
        }
        if (pendingSize > 0) {
          final take =
              _streamingRemainingBytes < pendingSize ? _streamingRemainingBytes : pendingSize;
          final payloadStart = _start;
          _start += take;
          if (_start == _end) {
            _start = 0;
            _end = 0;
          }
          _streamingRemainingBytes -= take;
          if (!onStreamChunk(_buffer, payloadStart, payloadStart + take)) {
            return;
          }
          if (_streamingRemainingBytes == 0) {
            _streamingPartType = -1;
            if (!onStreamEnd()) return;
          }
          continue;
        }
        final available = chunkEnd - chunkPos;
        if (available == 0) return;
        final take = _streamingRemainingBytes < available ? _streamingRemainingBytes : available;
        final payloadStart = chunkPos;
        chunkPos += take;
        _streamingRemainingBytes -= take;
        if (!onStreamChunk(chunk, payloadStart, payloadStart + take)) return;
        if (_streamingRemainingBytes == 0) {
          _streamingPartType = -1;
          if (!onStreamEnd()) return;
        }
        continue;
      }

      if (pendingSize == 0) {
        if (chunkPos >= chunkEnd) return;
        final packedType = _readUmpVarint(chunk, chunkPos, chunkEnd);
        if (packedType == _INCOMPLETE_VARINT) {
          _appendToBuffer(chunk, chunkPos, chunkEnd - chunkPos);
          return;
        }
        final type = _varintValue(packedType);
        final typeNext = _varintNextOffset(packedType);
        final packedSize = _readUmpVarint(chunk, typeNext, chunkEnd);
        if (packedSize == _INCOMPLETE_VARINT) {
          _appendToBuffer(chunk, chunkPos, chunkEnd - chunkPos);
          return;
        }
        final size = _varintValue(packedSize);
        final sizeNext = _varintNextOffset(packedSize);
        _validatePartSize(type, size);
        if (type == streamPartType) {
          chunkPos = sizeNext;
          _streamingPartType = type;
          _streamingRemainingBytes = size;
          if (!onStreamStart(type, size)) return;
          if (size == 0) {
            _streamingPartType = -1;
            if (!onStreamEnd()) return;
          }
          continue;
        }
        final partEnd = sizeNext + size;
        if (partEnd <= chunkEnd) {
          chunkPos = partEnd;
          if (!onPart(type, chunk, sizeNext, partEnd)) return;
          continue;
        }
        _appendToBuffer(chunk, chunkPos, chunkEnd - chunkPos);
        return;
      }

      // pendingSize > 0: finish parsing the straddling header or buffered
      // part from buffer.
      final packedType = _readUmpVarint(_buffer, _start, _end);
      if (packedType == _INCOMPLETE_VARINT) {
        if (chunkPos >= chunkEnd) return;
        final capped = pendingSize < _MAX_HEADER_BYTES - 1
            ? pendingSize
            : _MAX_HEADER_BYTES - 1;
        final copy = _MAX_HEADER_BYTES - capped < chunkEnd - chunkPos
            ? _MAX_HEADER_BYTES - capped
            : chunkEnd - chunkPos;
        _appendToBuffer(chunk, chunkPos, copy);
        chunkPos += copy;
        continue;
      }
      final type = _varintValue(packedType);
      final typeNext = _varintNextOffset(packedType);
      final packedSize = _readUmpVarint(_buffer, typeNext, _end);
      if (packedSize == _INCOMPLETE_VARINT) {
        if (chunkPos >= chunkEnd) return;
        final capped = pendingSize < _MAX_HEADER_BYTES - 1
            ? pendingSize
            : _MAX_HEADER_BYTES - 1;
        final copy = _MAX_HEADER_BYTES - capped < chunkEnd - chunkPos
            ? _MAX_HEADER_BYTES - capped
            : chunkEnd - chunkPos;
        _appendToBuffer(chunk, chunkPos, copy);
        chunkPos += copy;
        continue;
      }
      final size = _varintValue(packedSize);
      final sizeNext = _varintNextOffset(packedSize);
      _validatePartSize(type, size);

      if (type == streamPartType) {
        _start = sizeNext;
        if (_start == _end) {
          _start = 0;
          _end = 0;
        }
        _streamingPartType = type;
        _streamingRemainingBytes = size;
        if (!onStreamStart(type, size)) return;
        if (size == 0) {
          _streamingPartType = -1;
          if (!onStreamEnd()) return;
        }
        continue;
      }

      final partEnd = sizeNext + size;
      if (partEnd <= _end) {
        final payloadEnd = partEnd;
        _start = payloadEnd;
        if (_start == _end) {
          _start = 0;
          _end = 0;
        }
        if (!onPart(type, _buffer, sizeNext, payloadEnd)) return;
        continue;
      }

      if (chunkPos >= chunkEnd) return;
      final needed = partEnd - _end;
      final copy = needed < chunkEnd - chunkPos ? needed : chunkEnd - chunkPos;
      _appendToBuffer(chunk, chunkPos, copy);
      chunkPos += copy;
    }
  }

  void finish() {
    final remaining = pendingSize + _streamingRemainingBytes;
    if (remaining > 0 || _streamingPartType >= 0) {
      throw SabrProtocolException('Truncated UMP response ($remaining bytes remain)');
    }
  }

  int get pendingSize => _end - _start;

  void _validatePartSize(
    int type,
    int size,
  ) {
    final allowed = _maxPartSizeForType(type);
    final limit = maxPartSize < allowed ? maxPartSize : allowed;
    if (size > limit) {
      throw SabrProtocolException('UMP part is too large: $size bytes');
    }
  }

  void _appendToBuffer(
    Uint8List source,
    int offset,
    int count,
  ) {
    if (count <= 0) return;
    _ensureCapacity(count);
    _buffer.setRange(_end, _end + count, source, offset);
    _end += count;
  }

  void _ensureCapacity(int additionalBytes) {
    final required = pendingSize + additionalBytes;
    if (required > _MAX_PENDING_BYTES) {
      throw SabrProtocolException(
          'Incomplete UMP part exceeded the pending byte limit');
    }
    if (_buffer.length - _end >= additionalBytes) return;
    if (_start > 0 && _buffer.length >= required) {
      _buffer.setRange(0, _end - _start, _buffer, _start);
      _end = pendingSize;
      _start = 0;
      return;
    }

    final baseCapacity = _buffer.length < _DEFAULT_BUFFER_SIZE
        ? _DEFAULT_BUFFER_SIZE
        : _buffer.length;
    final doubledCapacity = baseCapacity * 2;
    var newCapacity = required > doubledCapacity ? required : doubledCapacity;
    if (newCapacity > _MAX_PENDING_BYTES) newCapacity = _MAX_PENDING_BYTES;
    final expanded = Uint8List(newCapacity);
    expanded.setRange(0, _end - _start, _buffer, _start);
    _end = pendingSize;
    _start = 0;
    _buffer = expanded;
  }

  int _readUmpVarint(
    Uint8List data,
    int offset,
    int limit,
  ) {
    if (offset >= limit) return _INCOMPLETE_VARINT;
    final first = data[offset] & 0xff;
    int byteLength;
    if (first < 0x80) {
      byteLength = 1;
    } else if (first < 0xc0) {
      byteLength = 2;
    } else if (first < 0xe0) {
      byteLength = 3;
    } else if (first < 0xf0) {
      byteLength = 4;
    } else {
      byteLength = 5;
    }
    if (limit - offset < byteLength) return _INCOMPLETE_VARINT;

    int value;
    switch (byteLength) {
      case 1:
        value = first;
      case 2:
        value = (first & 0x3f) + 64 * (data[offset + 1] & 0xff);
      case 3:
        value = (first & 0x1f) +
            32 * ((data[offset + 1] & 0xff) + 256 * (data[offset + 2] & 0xff));
      case 4:
        value = (first & 0x0f) +
            16 * ((data[offset + 1] & 0xff) +
                256 * ((data[offset + 2] & 0xff) +
                    256 * (data[offset + 3] & 0xff)));
      default:
        value = (data[offset + 1] & 0xff) +
            256 * ((data[offset + 2] & 0xff) +
                256 * ((data[offset + 3] & 0xff) +
                    256 * (data[offset + 4] & 0xff)));
    }
    if (value > 2147483647) {
      throw SabrProtocolException('UMP varint exceeds Int.MAX_VALUE');
    }
    return ((offset + byteLength) << 32) | value;
  }

  int _varintValue(int packed) => packed & 0xffffffff;

  int _varintNextOffset(int packed) => packed >>> 32;
}

class UmpPartType {
  UmpPartType._();

  static const int MEDIA_HEADER = 20;
  static const int MEDIA = 21;
  static const int MEDIA_END = 22;
  static const int NEXT_REQUEST_POLICY = 35;
  static const int FORMAT_INITIALIZATION_METADATA = 42;
  static const int SABR_REDIRECT = 43;
  static const int SABR_ERROR = 44;
  static const int RELOAD_PLAYER_RESPONSE = 46;
  static const int SABR_CONTEXT_UPDATE = 57;
  static const int STREAM_PROTECTION_STATUS = 58;
  static const int SABR_CONTEXT_SENDING_POLICY = 59;
  static const int END_OF_TRACK = 62;
}
