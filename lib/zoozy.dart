/// Zoozy — a pure-Dart port of InnerTubeX (MetrolistGroup/innertubex).
///
/// A client for YouTube's InnerTube APIs: browse, search, player, stream
/// extraction, PO tokens, player cipher deobfuscation and SABR/UMP streaming.
///
/// The core is pure Dart and transport-agnostic: inject a [ZoozyHttpClient]
/// (see `package:zoozy/io.dart` for a dart:io implementation).
///
/// ```dart
/// import 'package:zoozy/zoozy.dart';
/// import 'package:zoozy/io.dart';
///
/// final tube = Zoozy(IoZoozyHttpClient());
/// final response = await tube.browse(YouTubeClient.WEB_REMIX);
/// ```
library;

// Core client and transport abstractions.
export 'src/innertube.dart' show InnerTube, InnerTubeHttpException;
export 'src/http.dart';
export 'src/errors.dart';
export 'src/logger.dart';
export 'src/response_body.dart';
export 'src/captions.dart';

// Models.
export 'src/models/models.dart';
export 'src/models/body/browse_body.dart';
export 'src/models/body/feedback_body.dart';
export 'src/models/body/get_queue_body.dart';
export 'src/models/body/get_search_suggestions_body.dart';
export 'src/models/body/get_transcript_body.dart';
export 'src/models/body/like_body.dart';
export 'src/models/body/next_body.dart';
export 'src/models/body/player_body.dart';
export 'src/models/body/perform_comment_action_body.dart';
export 'src/models/body/playlist_delete_body.dart';
export 'src/models/body/resolve_url_body.dart';
export 'src/models/body/search_body.dart';
export 'src/models/body/subscribe_body.dart';
export 'src/models/body/create_playlist_body.dart';
export 'src/models/body/edit_playlist_body.dart';
export 'src/models/body/create_comment_body.dart';
export 'src/models/body/create_comment_reply_body.dart';
export 'src/models/body/delete_privately_owned_entity_body.dart';
export 'src/models/body/account_menu_body.dart';
export 'src/models/body/accounts_list_body.dart';
export 'src/models/response/next_response.dart';
export 'src/models/response/search_response.dart';
export 'src/models/response/browse_response.dart';
export 'src/models/response/get_search_suggestions_response.dart';
export 'src/models/response/player_response.dart';
export 'src/models/response/create_playlist_response.dart';
export 'src/models/response/image_upload_response.dart';
export 'src/models/response/get_queue_response.dart';
export 'src/models/response/get_transcript_response.dart';
export 'src/models/response/accounts_list_response.dart';
export 'src/models/response/account_menu_response.dart';

// YouTube page parsing.
export 'src/youtube/youtube_models.dart';
export 'src/youtube/youtube_pages.dart';
export 'src/youtube/feed_parser.dart';
export 'src/youtube/channel_parser.dart';
export 'src/youtube/comment_parser.dart';
export 'src/youtube/notification_parser.dart';
export 'src/youtube/player_parser.dart';
export 'src/youtube/post_parser.dart';
export 'src/youtube/watch_parser.dart';
export 'src/youtube/rich_text_parser.dart';
export 'src/youtube/stream_words.dart';
export 'src/youtube/feed_filter.dart';

// Music page parsing.
export 'src/pages/page_models.dart';
export 'src/pages/page_parser.dart';
export 'src/pages/inner_tube_pages.dart';

// Stream extraction.
export 'src/extraction/extraction_models.dart';
export 'src/extraction/audio_quality.dart';
export 'src/extraction/format_selectors.dart';
export 'src/extraction/inner_tube_extractor.dart';
export 'src/extraction/player_client_director.dart';
export 'src/extraction/playability_failure.dart';
export 'src/extraction/token_provider.dart';
export 'src/extraction/watch_reporter.dart';
export 'src/extraction/youtube_streams.dart';
export 'src/extraction/strategy/playback_client_catalog.dart';
export 'src/extraction/strategy/playback_client_manifest.dart';
export 'src/extraction/strategy/client_fallback_strategy.dart';
export 'src/extraction/strategy/client_health_tracker.dart';
export 'src/extraction/strategy/content_aware_fallback_strategy.dart';

// Cipher and SABR.
export 'src/cipher/cipher_dispatcher.dart';
export 'src/cipher/youtube_cipher_service.dart';
export 'src/cipher/player_config_repository.dart';
export 'src/sabr/sabr_models.dart';
export 'src/sabr/sabr_audio_stream.dart';
export 'src/sabr/sabr_proto_codec.dart';
export 'src/sabr/sabr_ump_processor.dart';
export 'src/sabr/sabr_bootstrap_factory.dart';
export 'src/sabr/ump_reader.dart';
export 'src/sabr/proto_wire.dart';

// Utilities.
export 'src/json.dart';
export 'src/utils/utils.dart';
export 'src/utils/iterable.dart';
export 'src/utils/youtube_url_parser.dart';

/// The Zoozy client is the InnerTube port; [Zoozy] is its friendly name.
typedef Zoozy = InnerTube;
