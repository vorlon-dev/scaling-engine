/// Port of `models/body/PlayerBody.kt` (nested classes flattened to
/// `PlayerBody*` names, as the Dart callers spell them).
library;

import '../context.dart';

/// data class
class PlayerBody {
  final Context context;
  final String videoId;
  final String? playlistId;
  final PlayerBodyPlaybackContext? playbackContext;
  final PlayerBodyThirdParty? thirdParty;
  final PlayerBodyServiceIntegrityDimensions? serviceIntegrityDimensions;
  final bool contentCheckOk;
  final bool racyCheckOk;
  final bool? videoCheckOk;

  const PlayerBody({
    required this.context,
    required this.videoId,
    this.playlistId,
    this.playbackContext,
    this.thirdParty,
    this.serviceIntegrityDimensions,
    required this.contentCheckOk,
    required this.racyCheckOk,
    this.videoCheckOk,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'videoId': videoId,
        if (playlistId != null) 'playlistId': playlistId,
        if (playbackContext != null) 'playbackContext': playbackContext!.toJson(),
        if (thirdParty != null) 'thirdParty': thirdParty!.toJson(),
        if (serviceIntegrityDimensions != null)
          'serviceIntegrityDimensions': serviceIntegrityDimensions!.toJson(),
        'contentCheckOk': contentCheckOk,
        'racyCheckOk': racyCheckOk,
        if (videoCheckOk != null) 'videoCheckOk': videoCheckOk,
      };
}

/// Port of `PlayerBody.PlaybackContext`.
/// data class
class PlayerBodyPlaybackContext {
  final PlayerBodyPlaybackContentContext contentPlaybackContext;

  const PlayerBodyPlaybackContext(this.contentPlaybackContext);

  Map<String, Object?> toJson() =>
      {'contentPlaybackContext': contentPlaybackContext.toJson()};
}

/// Port of `PlayerBody.PlaybackContext.ContentPlaybackContext`.
/// data class
class PlayerBodyPlaybackContentContext {
  final String? html5Preference;
  final int? signatureTimestamp;
  final String? encryptedHostFlags;

  const PlayerBodyPlaybackContentContext({
    this.html5Preference,
    this.signatureTimestamp,
    this.encryptedHostFlags,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        if (html5Preference != null) 'html5Preference': html5Preference,
        if (signatureTimestamp != null) 'signatureTimestamp': signatureTimestamp,
        if (encryptedHostFlags != null)
          'encryptedHostFlags': encryptedHostFlags,
      };
}

/// Port of `PlayerBody.ServiceIntegrityDimensions`.
/// data class
class PlayerBodyServiceIntegrityDimensions {
  final String poToken;

  const PlayerBodyServiceIntegrityDimensions(this.poToken);

  Map<String, Object?> toJson() => {'poToken': poToken};
}

/// Port of `PlayerBody.ThirdParty`.
/// data class
class PlayerBodyThirdParty {
  final String embedUrl;

  const PlayerBodyThirdParty(this.embedUrl);

  Map<String, Object?> toJson() => {'embedUrl': embedUrl};
}
