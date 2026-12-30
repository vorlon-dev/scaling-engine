/// Port of `extraction/ExtractionModels.kt`.
library;

import '../models/response/player_response.dart';
import '../models/thumbnails.dart';
import '../sabr/sabr_models.dart';

/// Hints about the media an extraction is for, plus the caller's stream
/// capabilities.
class ContentHints {
  final bool? isExplicit;
  final bool? isKidsContent;
  final bool? isAgeRestricted;
  final bool? isLive;
  final bool? isUploaded;
  final bool? isLocal;
  final String? endpointParams;
  final bool wantVideo;
  final String? playbackClientOverrideId;
  final bool sabrFirst;
  final int? maxVideoHeight;

  /// True only when the caller has independently confirmed YouTube Premium
  /// entitlement.
  bool premium = false; // Kotlin: `var … private set`.

  bool allowHls = true; // Kotlin: `var … private set`.

  bool allowSabr = true; // Kotlin: `var … private set`.

  bool allowBoundedRange = true; // Kotlin: `var … private set`.

  /// Muxed audio/video files; off unless the host player can play audio from
  /// them.
  bool allowProgressive = false; // Kotlin: `var … private set`.

  /// WebM video formats; off for hosts such as AVPlayer that cannot play them.
  bool allowWebmVideo = true; // Kotlin: `var … private set`.

  ContentHints({
    this.isExplicit,
    this.isKidsContent,
    this.isAgeRestricted,
    this.isLive,
    this.isUploaded,
    this.isLocal,
    this.endpointParams,
    this.wantVideo = false,
    this.playbackClientOverrideId,
    this.sabrFirst = false,
    this.maxVideoHeight,
  });

  ContentHints copy({
    bool? isExplicit,
    bool? isKidsContent,
    bool? isAgeRestricted,
    bool? isLive,
    bool? isUploaded,
    bool? isLocal,
    String? endpointParams,
    bool? wantVideo,
    String? playbackClientOverrideId,
    bool? sabrFirst,
    int? maxVideoHeight,
  }) {
    // A copy applies non-null overrides, mirroring the Kotlin data-class copy.
    final copied = ContentHints(
      isExplicit: isExplicit ?? this.isExplicit,
      isKidsContent: isKidsContent ?? this.isKidsContent,
      isAgeRestricted: isAgeRestricted ?? this.isAgeRestricted,
      isLive: isLive ?? this.isLive,
      isUploaded: isUploaded ?? this.isUploaded,
      isLocal: isLocal ?? this.isLocal,
      endpointParams: endpointParams ?? this.endpointParams,
      wantVideo: wantVideo ?? this.wantVideo,
      playbackClientOverrideId:
          playbackClientOverrideId ?? this.playbackClientOverrideId,
      sabrFirst: sabrFirst ?? this.sabrFirst,
      maxVideoHeight: maxVideoHeight ?? this.maxVideoHeight,
    );
    copied
      ..premium = premium
      ..allowHls = allowHls
      ..allowSabr = allowSabr
      ..allowBoundedRange = allowBoundedRange
      ..allowProgressive = allowProgressive
      ..allowWebmVideo = allowWebmVideo;
    return copied;
  }

  /// Returns a copy carrying the caller-confirmed entitlement state.
  ContentHints withPremium({bool premium = true}) {
    final copied = copy();
    copied.premium = premium;
    return copied;
  }

  ContentHints withStreamCapabilities({
    bool allowHls = true,
    bool allowSabr = true,
    bool allowBoundedRange = true,
    bool allowProgressive = false,
    bool allowWebmVideo = true,
  }) {
    final copied = copy()
      ..allowHls = allowHls
      ..allowSabr = allowSabr
      ..allowBoundedRange = allowBoundedRange
      ..allowProgressive = allowProgressive
      ..allowWebmVideo = allowWebmVideo;
    return copied;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ContentHints) return false;
    return isExplicit == other.isExplicit &&
        isKidsContent == other.isKidsContent &&
        isAgeRestricted == other.isAgeRestricted &&
        isLive == other.isLive &&
        isUploaded == other.isUploaded &&
        isLocal == other.isLocal &&
        endpointParams == other.endpointParams &&
        wantVideo == other.wantVideo &&
        playbackClientOverrideId == other.playbackClientOverrideId &&
        sabrFirst == other.sabrFirst &&
        maxVideoHeight == other.maxVideoHeight &&
        premium == other.premium &&
        allowHls == other.allowHls &&
        allowSabr == other.allowSabr &&
        allowBoundedRange == other.allowBoundedRange &&
        allowProgressive == other.allowProgressive &&
        allowWebmVideo == other.allowWebmVideo;
  }

  @override
  int get hashCode {
    var result = isExplicit.hashCode;
    result = 31 * result + isKidsContent.hashCode;
    result = 31 * result + isAgeRestricted.hashCode;
    result = 31 * result + isLive.hashCode;
    result = 31 * result + isUploaded.hashCode;
    result = 31 * result + isLocal.hashCode;
    result = 31 * result + endpointParams.hashCode;
    result = 31 * result + wantVideo.hashCode;
    result = 31 * result + playbackClientOverrideId.hashCode;
    result = 31 * result + sabrFirst.hashCode;
    result = 31 * result + (maxVideoHeight ?? 0);
    result = 31 * result + premium.hashCode;
    result = 31 * result + allowHls.hashCode;
    result = 31 * result + allowSabr.hashCode;
    result = 31 * result + allowBoundedRange.hashCode;
    result = 31 * result + allowProgressive.hashCode;
    result = 31 * result + allowWebmVideo.hashCode;
    return result;
  }

  @override
  String toString() => diagnosticSummary(this);
}

/// Port of the `ContentHints.diagnosticSummary()` extension.
String diagnosticSummary(ContentHints hints) =>
    '{explicit=${hints.isExplicit}, kids=${hints.isKidsContent}, '
    'ageRestricted=${hints.isAgeRestricted}, '
    'live=${hints.isLive}, uploaded=${hints.isUploaded}, '
    'local=${hints.isLocal}, '
    'endpointParamsPresent=${hints.endpointParams != null}, '
    'wantVideo=${hints.wantVideo}, '
    'clientOverride=${hints.playbackClientOverrideId}, '
    'sabrFirst=${hints.sabrFirst}, maxVideoHeight=${hints.maxVideoHeight}, '
    'premium=${hints.premium}, allowHls=${hints.allowHls}, '
    'allowSabr=${hints.allowSabr}, '
    'allowBoundedRange=${hints.allowBoundedRange}, '
    'allowProgressive=${hints.allowProgressive}, '
    'allowWebmVideo=${hints.allowWebmVideo}}';

// data class
class PlayerConfig {
  final String playerUrl;
  final int? signatureTimestamp;
  final String? visitorData;
  final String? clientVersion;
  final String? encryptedHostFlags;

  const PlayerConfig(
    this.playerUrl,
    this.signatureTimestamp,
    this.visitorData,
    this.clientVersion, [
    this.encryptedHostFlags,
  ]);

  @override
  String toString() =>
      'PlayerConfig('
      'playerUrl=${_presence(playerUrl)}, '
      'signatureTimestamp=${signatureTimestamp != null}, '
      'visitorData=${_presence(visitorData)}, '
      'clientVersion=${_presence(clientVersion)}, '
      'encryptedHostFlags=${_presence(encryptedHostFlags)})';
}

/// data class
class ClientResult {
  final String clientName;
  final String profileId;
  final String userAgent;
  final PlayerResponse response;
  final bool usedPoToken;
  final String? streamingDataPoToken;
  final int clientId;
  final String clientVersion;
  final bool useSabr;
  final bool bearerAuthenticated;
  final String? visitorData;
  final int? responseReceivedAtEpochSeconds;
  final int clockAheadSeconds;

  const ClientResult({
    required this.clientName,
    required this.profileId,
    required this.userAgent,
    required this.response,
    this.usedPoToken = false,
    this.streamingDataPoToken,
    this.clientId = 0,
    this.clientVersion = '',
    this.useSabr = false,
    this.bearerAuthenticated = false,
    this.visitorData,
    this.responseReceivedAtEpochSeconds,
    this.clockAheadSeconds = 0,
  });

  @override
  String toString() =>
      'ClientResult('
      'clientName=$clientName, '
      'profileId=$profileId, '
      'usedPoToken=$usedPoToken, '
      'streamingDataPoToken=${_presence(streamingDataPoToken)}, '
      'clientId=$clientId, '
      'clientVersion=${_presence(clientVersion)}, '
      'useSabr=$useSabr, '
      'bearerAuthenticated=$bearerAuthenticated)';
}

/// Playback-statistics URLs are session data and must not be logged or
/// serialized unintentionally.
///
/// data class
class PlaybackTrackingData {
  final String clientPlaybackNonce;
  final String? playbackUrl;
  final String? watchtimeUrl;
  final List<int>? scheduledFlushWalltimeSeconds;
  final int? defaultFlushIntervalSeconds;
  final int resolvedAtEpochMs;

  const PlaybackTrackingData({
    required this.clientPlaybackNonce,
    required this.playbackUrl,
    required this.watchtimeUrl,
    required this.scheduledFlushWalltimeSeconds,
    required this.defaultFlushIntervalSeconds,
    required this.resolvedAtEpochMs,
  });

  @override
  String toString() =>
      'PlaybackTrackingData('
      'clientPlaybackNonce=${_presence(clientPlaybackNonce)}, '
      'playbackUrl=${_presence(playbackUrl)}, '
      'watchtimeUrl=${_presence(watchtimeUrl)}, '
      'scheduledFlushWalltimeSeconds=${scheduledFlushWalltimeSeconds?.length ?? 0}, '
      'defaultFlushIntervalSeconds=$defaultFlushIntervalSeconds, '
      'resolvedAtEpochMs=$resolvedAtEpochMs)';
}

/// Media metadata is sensitive and intentionally redacted from [toString].
///
/// data class
class ExtractedMediaMetadata {
  final String? title;
  final String? author;
  final String? channelId;
  final int? durationSeconds;
  final String? musicVideoType;
  final String? viewCount;
  final List<Thumbnail> thumbnails;
  final bool isLive;

  const ExtractedMediaMetadata({
    required this.title,
    required this.author,
    required this.channelId,
    required this.durationSeconds,
    required this.musicVideoType,
    required this.viewCount,
    required this.thumbnails,
    required this.isLive,
  });

  @override
  String toString() =>
      'ExtractedMediaMetadata('
      'title=${_presence(title)}, '
      'author=${_presence(author)}, '
      'channelId=${_presence(channelId)}, '
      'durationSeconds=$durationSeconds, '
      'musicVideoType=$musicVideoType, '
      'viewCount=${_presence(viewCount)}, '
      'thumbnailCount=${thumbnails.length}, '
      'isLive=$isLive)';
}

/// Signed media URLs and request headers are sensitive and intentionally
/// redacted from [toString].
class ExtractedStream {
  final String videoId;
  final String audioUrl;
  final Map<String, String> headers;
  final double? loudnessDb;
  final DateTime? expiresAt;
  final int? contentLengthBytes;
  final int itag;
  final String? mimeType;
  final String? codecs;
  final int? bitrate;
  final int? sampleRate;
  final String clientName;
  final String profileId;
  final bool requireBoundedRange;
  final int rangeChunkSizeBytes;
  final bool useRangeChunks;
  final PlaybackTrackingData? playbackTracking;
  final StreamDiagnostics? streamDiagnostics;
  final String? videoUrl;
  final int? videoWidth;
  final int? videoHeight;
  final String? videoMimeType;
  final String? videoCodecs;
  final int? videoBitrate;
  final int? videoItag;
  final int? videoContentLengthBytes;
  final SabrBootstrap? sabrBootstrap;
  final SabrBootstrap? sabrVideoBootstrap;
  final List<int> availableVideoHeights;

  double? perceptualLoudnessDb; // Kotlin: `var … internal set`.
  ExtractedMediaMetadata? mediaMetadata; // Kotlin: `var … internal set`.

  ExtractedStream({
    required this.videoId,
    required this.audioUrl,
    required this.headers,
    required this.loudnessDb,
    required this.expiresAt,
    required this.contentLengthBytes,
    required this.itag,
    required this.mimeType,
    required this.codecs,
    required this.bitrate,
    required this.sampleRate,
    required this.clientName,
    required this.profileId,
    required this.requireBoundedRange,
    required this.rangeChunkSizeBytes,
    this.useRangeChunks = false,
    this.playbackTracking,
    this.streamDiagnostics,
    this.videoUrl,
    this.videoWidth,
    this.videoHeight,
    this.videoMimeType,
    this.videoCodecs,
    this.videoBitrate,
    this.videoItag,
    this.videoContentLengthBytes,
    this.sabrBootstrap,
    this.sabrVideoBootstrap,
    this.availableVideoHeights = const [],
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ExtractedStream) return false;
    return videoId == other.videoId &&
        audioUrl == other.audioUrl &&
        headers == other.headers &&
        loudnessDb == other.loudnessDb &&
        expiresAt == other.expiresAt &&
        contentLengthBytes == other.contentLengthBytes &&
        itag == other.itag &&
        mimeType == other.mimeType &&
        codecs == other.codecs &&
        bitrate == other.bitrate &&
        sampleRate == other.sampleRate &&
        clientName == other.clientName &&
        profileId == other.profileId &&
        requireBoundedRange == other.requireBoundedRange &&
        rangeChunkSizeBytes == other.rangeChunkSizeBytes &&
        useRangeChunks == other.useRangeChunks &&
        playbackTracking == other.playbackTracking &&
        streamDiagnostics == other.streamDiagnostics &&
        videoUrl == other.videoUrl &&
        videoWidth == other.videoWidth &&
        videoHeight == other.videoHeight &&
        videoMimeType == other.videoMimeType &&
        videoCodecs == other.videoCodecs &&
        videoBitrate == other.videoBitrate &&
        videoItag == other.videoItag &&
        videoContentLengthBytes == other.videoContentLengthBytes &&
        sabrBootstrap == other.sabrBootstrap &&
        sabrVideoBootstrap == other.sabrVideoBootstrap &&
        availableVideoHeights == other.availableVideoHeights &&
        perceptualLoudnessDb == other.perceptualLoudnessDb &&
        mediaMetadata == other.mediaMetadata;
  }

  @override
  int get hashCode {
    var result = videoId.hashCode;
    result = 31 * result + audioUrl.hashCode;
    result = 31 * result + headers.hashCode;
    result = 31 * result + (loudnessDb?.hashCode ?? 0);
    result = 31 * result + (expiresAt?.hashCode ?? 0);
    result = 31 * result + (contentLengthBytes?.hashCode ?? 0);
    result = 31 * result + itag.hashCode;
    result = 31 * result + (mimeType?.hashCode ?? 0);
    result = 31 * result + (codecs?.hashCode ?? 0);
    result = 31 * result + (bitrate?.hashCode ?? 0);
    result = 31 * result + (sampleRate?.hashCode ?? 0);
    result = 31 * result + clientName.hashCode;
    result = 31 * result + profileId.hashCode;
    result = 31 * result + requireBoundedRange.hashCode;
    result = 31 * result + rangeChunkSizeBytes.hashCode;
    result = 31 * result + useRangeChunks.hashCode;
    result = 31 * result + (playbackTracking?.hashCode ?? 0);
    result = 31 * result + (streamDiagnostics?.hashCode ?? 0);
    result = 31 * result + (videoUrl?.hashCode ?? 0);
    result = 31 * result + (videoWidth?.hashCode ?? 0);
    result = 31 * result + (videoHeight?.hashCode ?? 0);
    result = 31 * result + (videoMimeType?.hashCode ?? 0);
    result = 31 * result + (videoCodecs?.hashCode ?? 0);
    result = 31 * result + (videoBitrate?.hashCode ?? 0);
    result = 31 * result + (videoItag?.hashCode ?? 0);
    result = 31 * result + (videoContentLengthBytes?.hashCode ?? 0);
    result = 31 * result + (sabrBootstrap?.hashCode ?? 0);
    result = 31 * result + (sabrVideoBootstrap?.hashCode ?? 0);
    result = 31 * result + availableVideoHeights.hashCode;
    result = 31 * result + (perceptualLoudnessDb?.hashCode ?? 0);
    result = 31 * result + (mediaMetadata?.hashCode ?? 0);
    return result;
  }

  @override
  String toString() =>
      'ExtractedStream('
      'videoId=${_presence(videoId)}, '
      'audioUrl=${_presence(audioUrl)}, '
      'headerCount=${headers.length}, '
      'contentLengthBytes=$contentLengthBytes, '
      'itag=$itag, '
      'mimeType=$mimeType, '
      'clientName=$clientName, '
      'profileId=$profileId, '
      'mediaMetadata=${mediaMetadata != null}, '
      'videoUrl=${_presence(videoUrl)}, '
      'videoItag=$videoItag, '
      'sabr=${sabrBootstrap != null}, '
      'sabrVideo=${sabrVideoBootstrap != null})';
}

/// data class
class StreamAttemptDiagnostic {
  final String clientName;
  final String? profileId;
  final String userAgent;
  final String outcome;

  const StreamAttemptDiagnostic(
    this.clientName,
    this.profileId,
    this.userAgent,
    this.outcome,
  );
}

/// data class
class StreamDiagnostics {
  final List<StreamAttemptDiagnostic> attempts;
  final bool usedAuthenticatedWatchPage;

  const StreamDiagnostics({
    required this.attempts,
    required this.usedAuthenticatedWatchPage,
  });
}

/// Port of `StreamResolveException`: a [StateError] carrying the reason
/// there is no stream and optional diagnostics.
class StreamResolveException extends StateError {
  final StreamResolveExceptionReason reason;
  final Object? cause;
  final StreamDiagnostics? diagnostics;

  StreamResolveException(
    this.reason,
    String message, {
    this.cause,
    this.diagnostics,
  }) : super(message);
}

/// Kotlin's `StreamResolveException.Reason` — Dart enums cannot nest inside
/// classes, so the reason enum is flattened to this top-level name.
enum StreamResolveExceptionReason {
  NO_PLAYABLE_STREAM,
  EXPLICIT_UNSUPPORTED,
  UNAVAILABLE,
  AGE_RESTRICTED,
  NO_MUSIC_VIDEO,
  NETWORK,
  UNKNOWN,
}

String _presence(String? value) =>
    value == null || value.trim().isEmpty ? 'missing' : 'present';
