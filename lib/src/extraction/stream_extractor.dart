/// Port of `extraction/StreamExtractor.kt`.
library;

import 'audio_quality.dart';
import 'extraction_models.dart';
import 'playback_nonce.dart';

/// Kotlin's three `prewarm` overloads become [prewarm],
/// [prewarmMintPoToken] and [prewarmWithHints] (Dart has no overloading).
abstract class StreamExtractor {
  Future<void> prewarm();

  /// Like [prewarm]. Pass false for [mintPoToken] when the first stream needs
  /// no PO token, so no browser starts for it.
  Future<void> prewarmMintPoToken(bool mintPoToken) => prewarm();

  /// Prepares only what the clients that need no player script or PO token
  /// use for [hints]: a visitor ID that YouTube accepts and that gets media.
  /// It costs a few kilobytes, so apps can call it at every start.
  Future<void> prewarmWithHints(ContentHints hints) =>
      prewarmMintPoToken(false);

  /// [clientPlaybackNonce] defaults to `generateClientPlaybackNonce()` when
  /// omitted (Kotlin declares that as a parameter default).
  Future<ExtractedStream?> extract(
    String videoId,
    ContentHints hints, {
    Set<String> excludedClients = const {},
    AudioQuality audioQuality = AudioQuality.AUTO,
    String? clientPlaybackNonce,
  });
}
