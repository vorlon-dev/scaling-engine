/// Port of `extraction/ExtractionCipherService.kt`.
library;

import 'dart:async';

import '../models/response/player_response.dart';

/// Player cipher operations used by [InnerTubeExtractor].
///
/// `YouTubeCipherService` is the in-process implementation. Hosts can supply
/// their own implementation, for example one that runs the JavaScript solver in
/// a separate process so a native engine crash cannot take down playback.
abstract class ExtractionCipherService {
  Future<void> initialize();

  Future<void> preloadPlayerCode(String playerUrl);

  Future<void> prewarmEjs();

  Future<List<PlayerResponse.StreamingData.Format>> processFormats(
    String playerUrl,
    List<PlayerResponse.StreamingData.Format> formats,
  );
}
