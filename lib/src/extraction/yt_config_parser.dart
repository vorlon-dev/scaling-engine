/// Port of `extraction/YtConfigParser.kt`.
library;

import 'extraction_models.dart' show PlayerConfig;

abstract class YtConfigParser {
  /// Sends login cookies only to the validated YouTube watch/embed page.
  Future<PlayerConfig> fetchConfig(
    String videoId, {
    bool useLoginCookies = false,
  });

  Future<PlayerConfig> fetchEmbeddedConfig(
    String videoId, {
    bool useLoginCookies = false,
  }) =>
      fetchConfig(videoId, useLoginCookies: useLoginCookies);
}
