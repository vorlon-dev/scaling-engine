/// Port of `sabr/SabrProtoCodec.kt`.
library;

import 'dart:typed_data';

import 'proto_wire.dart';
import 'sabr_models.dart';

class SabrProtoCodec {
  SabrProtoCodec._();

  static const int DISCARD_SENTINEL = 2147483647;
  static const int MAX_CONTROL_VALUE_BYTES = 64 * 1024;
  static const int _MAX_CONTEXT_POLICY_ENTRIES = 256;

  static Uint8List encodeRequest(
    SabrBootstrap bootstrap,
    int playerTimeMs,
    bool initialized,
    List<SabrBufferedRange> bufferedRanges,
    Uint8List? playbackCookie,
    Iterable<SabrContext> contexts, {
    Set<int> activeContextTypes = const {},
    SabrMediaType mediaType = SabrMediaType.AUDIO,
    ProtoWriter? writer,
    Uint8List? poToken,
  }) {
    final token = poToken ?? bootstrap.poToken;
    final w = writer ?? ProtoWriter();
    SabrFormatId videoFormat;
    if (mediaType == SabrMediaType.VIDEO) {
      if (bootstrap.selectedVideoFormat == null) {
        throw ArgumentError('SABR video format is not selected');
      }
      videoFormat = bootstrap.selectedVideoFormat!;
    } else {
      videoFormat = bootstrap.discardVideoFormat;
    }
    int videoHeight;
    if (mediaType == SabrMediaType.VIDEO) {
      if (bootstrap.selectedVideoHeight == null) {
        throw ArgumentError('SABR video height is not selected');
      }
      videoHeight = bootstrap.selectedVideoHeight!;
    } else {
      videoHeight = bootstrap.discardVideoHeight;
    }
    w.reset();
    w.message(1, (m) {
      if (videoHeight != 0) m.int32(21, videoHeight);
      if (playerTimeMs != 0) m.int64(28, playerTimeMs);
      m.int32(34, 1);
      m.float(35, 1.0);
      m.int32(40, mediaType == SabrMediaType.AUDIO ? 1 : 2);
      if (bootstrap.isDrc) m.bool_(46, true);
      final audioTrackId = bootstrap.audioTrackId;
      if (audioTrackId != null && audioTrackId.isNotEmpty) {
        m.string(69, audioTrackId);
      }
    });

    if (initialized) {
      w.message(2, (m) {
        _formatId(m,
            mediaType == SabrMediaType.AUDIO ? bootstrap.audioFormat : videoFormat);
      });
    }
    w.message(2, (m) {
      _formatId(m,
          mediaType == SabrMediaType.AUDIO ? videoFormat : bootstrap.audioFormat);
    });
    for (final range in bufferedRanges) {
      w.message(3, (m) => _bufferedRange(m, range));
    }
    w.message(3, (m) {
      _discardRange(m,
          mediaType == SabrMediaType.AUDIO ? videoFormat : bootstrap.audioFormat);
    });
    w.bytes(5, bootstrap.videoPlaybackUstreamerConfig);
    w.message(16, (m) => _formatId(m, bootstrap.audioFormat));
    w.message(17, (m) => _formatId(m, videoFormat));
    w.message(19, (m) {
      m.message(1, (inner) {
        inner.int32(16, bootstrap.clientName);
        inner.string(17, bootstrap.clientVersion);
      });
      if (token != null) m.bytes(2, token);
      if (playbackCookie != null) m.bytes(3, playbackCookie);
      for (final context in contexts) {
        if (activeContextTypes.contains(context.type)) {
          m.message(5, (inner) {
            inner.int32(1, context.type);
            inner.bytes(2, context.value);
          });
        }
      }
      m.packedInt32Emit(6, (emit) {
        for (final context in contexts) {
          if (!activeContextTypes.contains(context.type)) emit(context.type);
        }
      });
    });
    return w.toByteArray();
  }

  static SabrMediaHeader decodeMediaHeader(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    var headerId = 0;
    String? videoId;
    var formatItag = 0;
    var formatLastModified = 0;
    String? formatXtags;
    var startRange = 0;
    var compressionAlgorithm = 0;
    var isInitSegment = false;
    var sequenceNumber = 0;
    var startMs = 0;
    var durationMs = 0;
    var contentLength = 0;
    var hasTimeRange = false;
    var rangeStartTicks = 0;
    var rangeDurationTicks = 0;
    var rangeTimescale = 0;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 0);
          headerId = _intValue(reader, max: 255);
          break;
        case 2:
          _requireWireType(tag, 2);
          videoId = reader.string();
          break;
        case 3:
          _requireWireType(tag, 0);
          formatItag = _intValue(reader);
          break;
        case 4:
          _requireWireType(tag, 0);
          formatLastModified = _unsignedValue(reader);
          break;
        case 5:
          _requireWireType(tag, 2);
          formatXtags = reader.string();
          break;
        case 6:
          _requireWireType(tag, 0);
          startRange = _unsignedValue(reader);
          break;
        case 7:
          _requireWireType(tag, 0);
          compressionAlgorithm = _intValue(reader);
          break;
        case 8:
          _requireWireType(tag, 0);
          isInitSegment = reader.bool_();
          break;
        case 9:
          _requireWireType(tag, 0);
          sequenceNumber = _intValue(reader);
          break;
        case 11:
          _requireWireType(tag, 0);
          startMs = _unsignedValue(reader);
          break;
        case 12:
          _requireWireType(tag, 0);
          durationMs = _unsignedValue(reader);
          break;
        case 13:
          _requireWireType(tag, 2);
          final formatReader = reader.slice();
          while (formatReader.hasRemaining) {
            final subTag = formatReader.tag();
            switch (subTag.field) {
              case 1:
                _requireWireType(subTag, 0);
                formatItag = _intValue(formatReader);
                break;
              case 2:
                _requireWireType(subTag, 0);
                formatLastModified = _unsignedValue(formatReader);
                break;
              case 3:
                _requireWireType(subTag, 2);
                formatXtags = formatReader.string();
                break;
              default:
                formatReader.skip(subTag);
            }
          }
          break;
        case 14:
          _requireWireType(tag, 0);
          contentLength = _unsignedValue(reader);
          break;
        case 15:
          _requireWireType(tag, 2);
          hasTimeRange = true;
          final rangeReader = reader.slice();
          while (rangeReader.hasRemaining) {
            final subTag = rangeReader.tag();
            switch (subTag.field) {
              case 1:
                _requireWireType(subTag, 0);
                rangeStartTicks = _unsignedValue(rangeReader);
                break;
              case 2:
                _requireWireType(subTag, 0);
                rangeDurationTicks = _unsignedValue(rangeReader);
                break;
              case 3:
                _requireWireType(subTag, 0);
                rangeTimescale = _intValue(rangeReader, min: 1);
                break;
              default:
                rangeReader.skip(subTag);
            }
          }
          break;
        default:
          reader.skip(tag);
      }
    }
    if (headerId < 0 || headerId > 255) {
      throw SabrProtocolException('Invalid SABR media header ID $headerId');
    }
    if (formatItag <= 0) {
      throw SabrProtocolException('SABR media header has no format ID');
    }
    if (startRange < 0 || contentLength < 0 || startMs < 0 || durationMs < 0) {
      throw SabrProtocolException(
          'SABR media header contains an overflowing unsigned value');
    }
    if (hasTimeRange && rangeTimescale > 0) {
      if (startMs == 0) startMs = _ticksToMs(rangeStartTicks, rangeTimescale);
      if (durationMs == 0) {
        durationMs = _ticksToMs(rangeDurationTicks, rangeTimescale);
      }
    }
    return SabrMediaHeader(
      headerId: headerId,
      videoId: videoId,
      formatId: SabrFormatId(formatItag,
          lastModified: formatLastModified, xtags: formatXtags),
      startRange: startRange,
      compressionAlgorithm: compressionAlgorithm,
      isInitSegment: isInitSegment,
      sequenceNumber: sequenceNumber,
      startMs: startMs,
      durationMs: durationMs,
      contentLength: contentLength,
    );
  }

  static SabrFormatInitialization? decodeFormatInitialization(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    SabrFormatId? formatId;
    int? endTimeMs;
    int? endSegmentNumber;
    int? durationUnits;
    int? durationTimescale;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 2:
          _requireWireType(tag, 2);
          formatId =
              _decodeFormatId(reader.slice(), formatId ?? const SabrFormatId(0));
          break;
        case 3:
          _requireWireType(tag, 0);
          endTimeMs = _unsignedValue(reader);
          break;
        case 4:
          _requireWireType(tag, 0);
          endSegmentNumber = _intValue(reader);
          break;
        case 9:
          _requireWireType(tag, 0);
          durationUnits = _unsignedValue(reader);
          break;
        case 10:
          _requireWireType(tag, 0);
          durationTimescale = _intValue(reader, min: 1);
          break;
        default:
          reader.skip(tag);
      }
    }
    final id = formatId;
    if (id == null) return null;
    final int? durationMs = (durationUnits != null && durationTimescale != null)
        ? _ticksToMs(durationUnits, durationTimescale)
        : endTimeMs;
    return SabrFormatInitialization(id, endTimeMs, endSegmentNumber, durationMs);
  }

  static SabrEventNextRequestPolicy decodeNextRequestPolicy(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    var targetAudioReadaheadMs = 0;
    var maxTimeSinceLastRequestMs = 0;
    var backoffTimeMs = 0;
    var minAudioReadaheadMs = 0;
    Uint8List? playbackCookie;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 0);
          targetAudioReadaheadMs = _unsignedValue(reader);
          break;
        case 3:
          _requireWireType(tag, 0);
          maxTimeSinceLastRequestMs = _unsignedValue(reader);
          break;
        case 4:
          _requireWireType(tag, 0);
          backoffTimeMs = _unsignedValue(reader);
          break;
        case 5:
          _requireWireType(tag, 0);
          minAudioReadaheadMs = _unsignedValue(reader);
          break;
        case 7:
          _requireWireType(tag, 2);
          playbackCookie = reader.bytes(MAX_CONTROL_VALUE_BYTES);
          break;
        default:
          reader.skip(tag);
      }
    }
    if (targetAudioReadaheadMs < 0 ||
        maxTimeSinceLastRequestMs < 0 ||
        backoffTimeMs < 0 ||
        minAudioReadaheadMs < 0) {
      throw SabrProtocolException(
          'SABR next-request policy contains an overflowing unsigned value');
    }
    return SabrEventNextRequestPolicy(
      targetAudioReadaheadMs: targetAudioReadaheadMs,
      maxTimeSinceLastRequestMs: maxTimeSinceLastRequestMs,
      backoffTimeMs: backoffTimeMs,
      minAudioReadaheadMs: minAudioReadaheadMs,
      playbackCookie: playbackCookie,
    );
  }

  static String? decodeRedirect(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    String? url;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      if (tag.field == 1) {
        _requireWireType(tag, 2);
        url = reader.string();
      } else {
        reader.skip(tag);
      }
    }
    return url;
  }

  static SabrEventError decodeError(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    String? type;
    var code = 0;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 2);
          type = reader.string();
          break;
        case 2:
          _requireWireType(tag, 0);
          code = _intValue(reader);
          break;
        default:
          reader.skip(tag);
      }
    }
    return SabrEventError(type, code);
  }

  static SabrContext? decodeContextUpdate(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    var type = 0;
    Uint8List? value;
    var sendByDefault = false;
    var writePolicy = 0;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 0);
          type = _intValue(reader);
          break;
        case 3:
          _requireWireType(tag, 2);
          value = reader.bytes(MAX_CONTROL_VALUE_BYTES);
          break;
        case 4:
          _requireWireType(tag, 0);
          sendByDefault = reader.bool_();
          break;
        case 5:
          _requireWireType(tag, 0);
          writePolicy = _intValue(reader);
          break;
        default:
          reader.skip(tag);
      }
    }
    return value != null
        ? SabrContext(type, value, sendByDefault, writePolicy)
        : null;
  }

  static SabrEventStreamProtectionStatus decodeStreamProtectionStatus(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    var status = 0;
    // -1 means field 2 was omitted; an explicit zero forbids even the first
    // pending retry.
    var maxRetries = -1;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 0);
          status = _intValue(reader);
          break;
        case 2:
          _requireWireType(tag, 0);
          maxRetries = _intValue(reader);
          if (maxRetries < 0) {
            throw SabrProtocolException(
                'Invalid SABR protection retry allowance');
          }
          break;
        default:
          reader.skip(tag);
      }
    }
    return SabrEventStreamProtectionStatus(status, maxRetries);
  }

  static SabrEventContextSendingPolicy decodeContextSendingPolicy(
    Uint8List data, [
    int from = 0,
    int? to,
  ]) {
    final end = to ?? data.length;
    final reader = ProtoReader(data, from, end);
    final start = <int>{};
    final stop = <int>{};
    final discard = <int>{};
    var entryCount = 0;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      Set<int>? target;
      switch (tag.field) {
        case 1:
          target = start;
        case 2:
          target = stop;
        case 3:
          target = discard;
        default:
          target = null;
      }
      if (target == null) {
        reader.skip(tag);
      } else if (tag.wireType == 2) {
        final packed = reader.slice();
        while (packed.hasRemaining) {
          if (++entryCount > _MAX_CONTEXT_POLICY_ENTRIES) {
            throw SabrProtocolException(
                'SABR context policy exceeded the entry limit');
          }
          target.add(_intValue(packed));
        }
      } else {
        _requireWireType(tag, 0);
        if (++entryCount > _MAX_CONTEXT_POLICY_ENTRIES) {
          throw SabrProtocolException(
              'SABR context policy exceeded the entry limit');
        }
        target.add(_intValue(reader));
      }
    }
    return SabrEventContextSendingPolicy(start, stop, discard);
  }

  static int _ticksToMs(
    int ticks,
    int timescale,
  ) {
    final wholeSeconds = ticks ~/ timescale;
    if (wholeSeconds > 9223372036854775807 ~/ 1000) {
      throw SabrProtocolException(
          'SABR time range exceeds the supported duration');
    }
    final wholeMilliseconds = wholeSeconds * 1000;
    final fractionalMilliseconds = (ticks % timescale) * 1000 ~/ timescale;
    if (fractionalMilliseconds > 9223372036854775807 - wholeMilliseconds) {
      throw SabrProtocolException(
          'SABR time range exceeds the supported duration');
    }
    return wholeMilliseconds + fractionalMilliseconds;
  }

  static void _formatId(ProtoWriter w, SabrFormatId formatId) {
    w.int32(1, formatId.itag);
    if (formatId.lastModified != 0) w.int64(2, formatId.lastModified);
    final xtags = formatId.xtags;
    if (xtags != null && xtags.isNotEmpty) w.string(3, xtags);
  }

  static void _bufferedRange(ProtoWriter w, SabrBufferedRange range) {
    w.message(1, (m) => _formatId(m, range.formatId));
    if (range.startTimeMs != 0) w.int64(2, range.startTimeMs);
    w.int64(3, range.durationMs);
    w.int32(4, range.startSegmentIndex);
    w.int32(5, range.endSegmentIndex);
    w.message(6, (m) {
      if (range.startTimeMs != 0) m.int64(1, range.startTimeMs);
      m.int64(2, range.durationMs);
      m.int32(3, 1000);
    });
  }

  static void _discardRange(ProtoWriter w, SabrFormatId formatId) {
    w.message(1, (m) => _formatId(m, formatId));
    w.int64(3, DISCARD_SENTINEL);
    w.int32(4, DISCARD_SENTINEL);
    w.int32(5, DISCARD_SENTINEL);
    w.message(6, (m) {
      m.int64(2, DISCARD_SENTINEL);
      m.int32(3, 1000);
    });
  }

  static SabrFormatId _decodeFormatId(
    ProtoReader reader,
    SabrFormatId previous,
  ) {
    var itag = previous.itag;
    var lastModified = previous.lastModified;
    String? xtags = previous.xtags;
    while (reader.hasRemaining) {
      final tag = reader.tag();
      switch (tag.field) {
        case 1:
          _requireWireType(tag, 0);
          itag = _intValue(reader);
          break;
        case 2:
          _requireWireType(tag, 0);
          lastModified = _unsignedValue(reader);
          break;
        case 3:
          _requireWireType(tag, 2);
          xtags = reader.string();
          break;
        default:
          reader.skip(tag);
      }
    }
    return SabrFormatId(itag, lastModified: lastModified, xtags: xtags);
  }

  static void _requireWireType(ProtoTag tag, int expected) {
    if (tag.wireType != expected) {
      throw SabrProtocolException(
          'Unexpected protobuf wire type ${tag.wireType} for field ${tag.field}');
    }
  }

  static int _unsignedValue(ProtoReader reader) {
    final value = reader.varint();
    if (value < 0) {
      throw SabrProtocolException('Protobuf unsigned value exceeds Long');
    }
    return value;
  }

  static int _intValue(
    ProtoReader reader, {
    int max = 2147483647,
    int min = 0,
  }) {
    final value = _unsignedValue(reader);
    if (value < min || value > max) {
      throw SabrProtocolException(
          'Protobuf unsigned value $value does not fit in Int');
    }
    return value;
  }
}
