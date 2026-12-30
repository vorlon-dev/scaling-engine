/// Port of `models/BoundedListSerializer.kt`.
///
/// The Kotlin original is a kotlinx `KSerializer` wrapper that rejects a list
/// as soon as it grows past its limit while decoding. Decoding goes through
/// `fromJson` factories here, so the limit is enforced by
/// [BoundedListSerializer.deserialize] before any element is converted.
library;

import '../json.dart';
import 'response/get_transcript_response.dart';
import 'response/player_response.dart';

/// Rejects a list as soon as it grows past [maxSize] while decoding, so a
/// body that fits the byte limit cannot still allocate millions of tiny
/// elements (`[{},{},...]`) before a post-decode count check runs.
class BoundedListSerializer {
  BoundedListSerializer._();

  static List<T> deserialize<T>(
    Object? raw,
    int maxSize,
    T Function(Map<String, Object?> json) decode,
  ) {
    final items = jlist(raw) ?? const <Object?>[];
    if (items.length > maxSize) {
      throw FormatException('List exceeded $maxSize elements');
    }
    final result = <T>[];
    for (final item in items) {
      final map = jmap(item);
      if (map != null) result.add(decode(map));
    }
    return result;
  }
}

/// Callers reject more than 2,048 formats in total; each list stops at that
/// size while decoding.
class PlayerFormatListSerializer {
  PlayerFormatListSerializer._();

  static List<PlayerResponseFormat> deserialize(Object? raw) =>
      BoundedListSerializer.deserialize(
          raw, 2048, PlayerResponseFormat.fromJson);
}

class TranscriptActionListSerializer {
  TranscriptActionListSerializer._();

  static List<TranscriptAction> deserialize(Object? raw) =>
      BoundedListSerializer.deserialize(
          raw, 64, TranscriptAction.fromJson);
}

/// Matches the 20,000-cue limit applied by transcript parsing.
class TranscriptCueGroupListSerializer {
  TranscriptCueGroupListSerializer._();

  static List<TranscriptCueGroup> deserialize(Object? raw) =>
      BoundedListSerializer.deserialize(
          raw, 20000, TranscriptCueGroup.fromJson);
}

class TranscriptCueListSerializer {
  TranscriptCueListSerializer._();

  static List<TranscriptCue> deserialize(Object? raw) =>
      BoundedListSerializer.deserialize(
          raw, 64, TranscriptCue.fromJson);
}
