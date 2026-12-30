/// Port of `extraction/FormatSelectors.kt`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models/response/player_response.dart';
import '../utils/iterable.dart';
import 'audio_quality.dart';

typedef _Format = PlayerResponse.StreamingData.Format;

_Format? selectBestAudioFormat(
  List<_Format> formats, {
  AudioQuality audioQuality = AudioQuality.AUTO,
  bool requireUrl = true,
}) {
  final validFormats = _originalAudioTrack(formats
      .where((it) =>
          it.isAudio &&
          it.mimeType.toLowerCase().startsWith('audio/') &&
          (!requireUrl || !(it.url == null || it.url!.trim().isEmpty)))
      .toList());
  if (validFormats.isEmpty) return null;
  switch (audioQuality) {
    case AudioQuality.LOW:
      return validFormats
              .where((f) => f.mimeType.toLowerCase().contains('audio/mp4'))
              .toList()
              .minByOrNull((f) => f.bitrate) ??
          validFormats.minByOrNull((f) => f.bitrate);

    case AudioQuality.AUTO:
      return validFormats
              .where((f) => f.mimeType.toLowerCase().contains('audio/webm'))
              .toList()
              .maxByOrNull((f) => _audioFormatScore(f)) ??
          validFormats.maxByOrNull((f) => _audioFormatScore(f));

    case AudioQuality.HIGH:
      return _maxWith(validFormats, _highAudioFormatCompare);

    case AudioQuality.MP4:
      return validFormats
          .where((f) => f.mimeType.toLowerCase().contains('audio/mp4'))
          .toList()
          .maxByOrNull((f) => _audioFormatScore(f));
  }
}

// Multi-language uploads expose one format per dubbed track; a dub can outrank
// the original by bitrate.
List<_Format> _originalAudioTrack(List<_Format> formats) {
  var result =
      formats.where((f) => _audioContent(f) == 'original').toList();
  if (result.isEmpty) {
    result =
        formats.where((f) => f.audioTrack?.audioIsDefault == true).toList();
  }
  return result.isEmpty ? formats : result;
}

/// xtags is a base64url protobuf map of repeated {1: key, 2: value} entries,
/// e.g. acont=original.
///
/// The Kotlin original walks the entries with the shared `ProtoReader`; this
/// port uses an equivalent inline protobuf scanner so the module does not
/// depend on the in-flight `sabr` port for a two-field map.
String? _audioContent(_Format format) {
  final encoded = format.xtags;
  if (encoded == null || encoded.length > _maxXtagsLength) return null;
  try {
    final bytes = _decodeBase64Url(encoded);
    if (bytes == null) return null;
    var pos = 0;
    while (pos < bytes.length) {
      final tag = _readVarint(bytes, pos);
      if (tag == null) return null;
      pos = tag.$2;
      final field = tag.$1 >> 3;
      final wireType = tag.$1 & 7;
      if (field != 1 || wireType != 2) {
        final skipped = _skipField(bytes, pos, wireType);
        if (skipped == null) return null;
        pos = skipped;
        continue;
      }
      final length = _readVarint(bytes, pos);
      if (length == null) return null;
      pos = length.$2;
      final end = pos + length.$1;
      if (end > bytes.length) return null;
      final entry = bytes.sublist(pos, end);
      pos = end;
      String? key;
      Uint8List? valueBytes;
      var entryPos = 0;
      while (entryPos < entry.length) {
        final entryTag = _readVarint(entry, entryPos);
        if (entryTag == null) return null;
        entryPos = entryTag.$2;
        final entryField = entryTag.$1 >> 3;
        final entryWire = entryTag.$1 & 7;
        if (entryField == 1 && entryWire == 2) {
          final len = _readVarint(entry, entryPos);
          if (len == null) return null;
          entryPos = len.$2;
          final valueEnd = entryPos + len.$1;
          if (valueEnd > entry.length) return null;
          key = utf8.decode(entry.sublist(entryPos, valueEnd));
          entryPos = valueEnd;
        } else if (entryField == 2 && entryWire == 2) {
          final len = _readVarint(entry, entryPos);
          if (len == null) return null;
          entryPos = len.$2;
          final valueEnd = entryPos + len.$1;
          if (valueEnd > entry.length) return null;
          valueBytes = Uint8List.fromList(entry.sublist(entryPos, valueEnd));
          entryPos = valueEnd;
        } else {
          final skipped = _skipField(entry, entryPos, entryWire);
          if (skipped == null) return null;
          entryPos = skipped;
        }
      }
      if (key == 'acont') {
        return valueBytes == null
            ? null
            : utf8.decode(valueBytes, allowMalformed: true);
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

const int _maxXtagsLength = 1024;

_Format? selectBestVideoFormat(
  List<_Format> formats, {
  bool requireUrl = true,
  int maxHeight = 2160,
}) {
  final validFormats = requireUrl
      ? formats
          .where((f) => !(f.url == null || f.url!.trim().isEmpty))
          .toList()
      : formats;
  final videoFormats = validFormats
      .where((f) => f.width != null && (f.height ?? 0) > 0)
      .toList();
  if (videoFormats.isEmpty) return null;
  final withinCap =
      videoFormats.where((f) => f.height! <= maxHeight).toList();
  if (withinCap.isNotEmpty) return _maxWith(withinCap, _videoFormatCompare);
  final grouped = <int, List<_Format>>{};
  for (final format in videoFormats) {
    final height = format.height!;
    grouped[height] = [...(grouped[height] ?? const <_Format>[]), format];
  }
  final minEntry = grouped.entries.minByOrNull((e) => e.key);
  return minEntry == null ? null : _maxWith(minEntry.value, _videoFormatCompare);
}

int _audioFormatScore(_Format format) {
  final codecRank;
  {
    final mime = format.mimeType.toLowerCase();
    if (mime.contains('audio/webm')) {
      codecRank = 100;
    } else if (mime.contains('audio/mp4')) {
      codecRank = 50;
    } else {
      codecRank = 0;
    }
  }
  final channelBonus;
  {
    final channels = format.audioChannels;
    if (channels == 2) {
      channelBonus = 50000;
    } else if (channels == 1) {
      channelBonus = 0;
    } else {
      channelBonus = 25000;
    }
  }
  return codecRank * 1000000 +
      channelBonus +
      format.bitrate +
      (format.audioSampleRate ?? 0).clamp(0, 48000) ~/ 10;
}

int _highAudioFormatCompare(_Format a, _Format b) {
  var c = a.bitrate.compareTo(b.bitrate);
  if (c != 0) return c;
  c = _audioChannelRank(a).compareTo(_audioChannelRank(b));
  if (c != 0) return c;
  final sampleA = (a.audioSampleRate ?? 0).clamp(0, 48000);
  final sampleB = (b.audioSampleRate ?? 0).clamp(0, 48000);
  c = sampleA.compareTo(sampleB);
  if (c != 0) return c;
  return _audioContainerRank(a).compareTo(_audioContainerRank(b));
}

int _audioChannelRank(_Format format) {
  final channels = format.audioChannels;
  if (channels == 2) return 2;
  if (channels == null) return 1;
  return 0;
}

int _audioContainerRank(_Format format) {
  final mime = format.mimeType.toLowerCase();
  if (mime.contains('audio/webm')) return 2;
  if (mime.contains('audio/mp4')) return 1;
  return 0;
}

// AVC and VP9 both have broad native decoding support; avoid excess bitrate at
// the same resolution.
int _videoFormatCompare(_Format a, _Format b) {
  var c = (a.height ?? 0).compareTo(b.height ?? 0);
  if (c != 0) return c;
  c = _videoCodecRank(a).compareTo(_videoCodecRank(b));
  if (c != 0) return c;
  // thenByDescending on `bitrate.takeIf { > 0 } ?: MAX_VALUE`.
  final bitrateA = a.bitrate > 0 ? a.bitrate : 0x7FFFFFFF;
  final bitrateB = b.bitrate > 0 ? b.bitrate : 0x7FFFFFFF;
  return bitrateB.compareTo(bitrateA);
}

int _videoCodecRank(_Format format) {
  final codec = format.mimeType.toLowerCase();
  if (codec.contains('av01')) return 1;
  if (codec.contains('avc1') ||
      codec.contains('vp09') ||
      codec.contains('vp9') ||
      codec.contains('video/mp4') ||
      codec.contains('video/webm')) {
    return 2;
  }
  return 0;
}

/// Kotlin `maxWithOrNull(comparator)`: first element wins ties.
_Format? _maxWith(List<_Format> list, int Function(_Format, _Format) compare) {
  if (list.isEmpty) return null;
  var best = list.first;
  for (final format in list) {
    if (compare(format, best) > 0) best = format;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Minimal protobuf/base64url helpers for the xtags map (see _audioContent).
// ---------------------------------------------------------------------------

Uint8List? _decodeBase64Url(String value) {
  final standard = value.replaceAll('-', '+').replaceAll('_', '/');
  final padded =
      standard + '=' * ((4 - standard.length % 4) % 4);
  try {
    return Uint8List.fromList(base64Decode(padded));
  } catch (_) {
    return null;
  }
}

(int, int)? _readVarint(Uint8List bytes, int position) {
  var value = 0;
  var shift = 0;
  var pos = position;
  while (pos < bytes.length) {
    final byte = bytes[pos++];
    value |= (byte & 0x7F) << shift;
    if (byte & 0x80 == 0) return (value, pos);
    shift += 7;
    if (shift > 63) return null;
  }
  return null;
}

int? _skipField(Uint8List bytes, int position, int wireType) {
  switch (wireType) {
    case 0:
      return _readVarint(bytes, position)?.$2;
    case 1:
      return position + 8 <= bytes.length ? position + 8 : null;
    case 2:
      final length = _readVarint(bytes, position);
      if (length == null) return null;
      final end = length.$2 + length.$1;
      return end <= bytes.length ? end : null;
    case 5:
      return position + 4 <= bytes.length ? position + 4 : null;
    default:
      return null;
  }
}
