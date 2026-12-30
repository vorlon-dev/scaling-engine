/// Port of `models/response/PlayerResponse.kt`.
library;

import '../../json.dart';
import '../bounded_list_serializer.dart';
import '../thumbnails.dart';

/// Matches the Kotlin `MAX_PRE_ROLL_WAIT_MS`.
const int MAX_PRE_ROLL_WAIT_MS = 35000;

final RegExp _AD_LENGTH_SECONDS =
    RegExp(r'(?:^|&)length_seconds=(-?\d+)(?:&|$)');

const Object _unset = Object();

/// data class
class PlayerResponse {
  final PlayerResponsePlayabilityStatus playabilityStatus;
  final PlayerResponseStreamingData? streamingData;
  final PlayerResponseVideoDetails? videoDetails;
  final PlayerResponsePlaybackTracking? playbackTracking;
  final PlayerResponsePlayerConfig? playerConfig;

  /// Keep this wire-only signal out of the public constructor and copy
  /// contract.
  List<PlayerResponseAdPlacement>? adPlacements;

  PlayerResponse({
    required this.playabilityStatus,
    this.streamingData,
    this.videoDetails,
    this.playbackTracking,
    this.playerConfig,
    this.adPlacements,
  });

  factory PlayerResponse.fromJson(Map<String, Object?> json) =>
      PlayerResponse(
        playabilityStatus: PlayerResponsePlayabilityStatus.fromJson(
            jmap(json['playabilityStatus']) ?? const {}),
        streamingData: _streamingDataOf(json['streamingData']),
        videoDetails: _videoDetailsOf(json['videoDetails']),
        playbackTracking: _playbackTrackingOf(json['playbackTracking']),
        playerConfig: _playerConfigOf(json['playerConfig']),
        adPlacements: _adPlacementsOf(json['adPlacements']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'playabilityStatus': playabilityStatus.toJson(),
        if (streamingData != null) 'streamingData': streamingData!.toJson(),
        if (videoDetails != null) 'videoDetails': videoDetails!.toJson(),
        if (playbackTracking != null)
          'playbackTracking': playbackTracking!.toJson(),
        if (playerConfig != null) 'playerConfig': playerConfig!.toJson(),
        if (adPlacements != null)
          'adPlacements': adPlacements!.map((a) => a.toJson()).toList(),
      };

  /// Anonymous TV media answers 403 until the pre-roll ads would have
  /// finished. shortcut: reads adPlacements only, a response using adSlots
  /// fails with 403; handle adSlots if seen live.
  int preRollWaitMs() {
    var total = 0;
    for (final placement in adPlacements ?? const <PlayerResponseAdPlacement>[]) {
      final renderer = placement.adPlacementRenderer;
      final ad = renderer?.renderer?.instreamVideoAdRenderer;
      if (renderer?.config?.adPlacementConfig?.kind !=
              'AD_PLACEMENT_KIND_START' ||
          ad == null) {
        continue;
      }
      var duration = 0;
      final skipOffset = ad.skipOffsetMilliseconds;
      if (skipOffset != null && skipOffset >= 0) {
        duration = skipOffset;
      } else {
        final match = _AD_LENGTH_SECONDS.firstMatch(ad.playerVars ?? '');
        final group = match?.group(1);
        if (group != null && !group.startsWith('-')) {
          final parsed = int.tryParse(group) ?? 0x7FFFFFFFFFFFFFFF;
          final capped =
              parsed > MAX_PRE_ROLL_WAIT_MS ~/ 1000 ? MAX_PRE_ROLL_WAIT_MS ~/ 1000 : parsed;
          duration = capped * 1000;
        }
      }
      final cappedDuration =
          duration > MAX_PRE_ROLL_WAIT_MS ? MAX_PRE_ROLL_WAIT_MS : duration;
      final sum = total + cappedDuration;
      total = sum > MAX_PRE_ROLL_WAIT_MS ? MAX_PRE_ROLL_WAIT_MS : sum;
    }
    return total;
  }

  /// data class

  /// data class

  /// data class

  /// data class (with a hand-written copy/equals, like the Kotlin original).

  /// data class

  /// data class
}

PlayerResponseStreamingData? _streamingDataOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponse.StreamingDataStreamingData.fromJson(map);
}

PlayerResponseVideoDetails? _videoDetailsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponse.VideoDetailsVideoDetails.fromJson(map);
}

PlayerResponsePlaybackTracking? _playbackTrackingOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponse.PlaybackTrackingPlaybackTracking.fromJson(map);
}

PlayerResponsePlayerConfig? _playerConfigOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponsePlayerConfig.fromJson(map);
}

List<PlayerResponse.AdPlacementAdPlacement> _adPlacementsOf(Object? value) {
  final list = jlist(value);
  if (list == null) return const [];
  return list
      .map((e) => jmap(e))
      .whereType<Map<String, Object?>>()
      .map(PlayerResponse.AdPlacementAdPlacement.fromJson)
      .toList();
}

PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer? _adRendererOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.fromJson(map);
}

PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementConfig? _configOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementConfig.fromJson(map);
}

PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementPlacementConfig? _placementConfigOf(
    Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementPlacementConfig.fromJson(map);
}

PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementContent? _contentOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementContent.fromJson(map);
}

PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementVideoAd? _videoAdOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.AdPlacementAdPlacement.AdPlacementRenderer.AdPlacementVideoAd.fromJson(map);
}

PlayerResponse.StreamingDataStreamingData.StreamingDataFormat.StreamingDataAudioTrack? _audioTrackOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.StreamingDataStreamingData.StreamingDataFormat.StreamingDataAudioTrack.fromJson(map);
}

PlayerResponseMediaCommonConfig? _mediaCommonConfigOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponseMediaCommonConfig.fromJson(map);
}

PlayerResponseAudioConfig? _audioConfigOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : PlayerResponseAudioConfig.fromJson(map);
}

PlayerResponseMediaUstreamerRequestConfig?
    _mediaUstreamerRequestConfigOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponseMediaUstreamerRequestConfig.fromJson(
          map);
}

PlayerResponse.PlaybackTrackingPlaybackTracking.PlaybackTrackingVideostatsUrl? _videostatsUrlOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : PlayerResponse.PlaybackTrackingPlaybackTracking.PlaybackTrackingVideostatsUrl.fromJson(map);
}

Thumbnails? _thumbnailsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Thumbnails.fromJson(map);
}
class PlayerResponseAdPlacement {
  final PlayerResponseRenderer? adPlacementRenderer;

  const PlayerResponseAdPlacement({this.adPlacementRenderer});

  factory PlayerResponseAdPlacement.fromJson(Map<String, Object?> json) => PlayerResponseAdPlacement(
        adPlacementRenderer: _adRendererOf(json['adPlacementRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (adPlacementRenderer != null)
          'adPlacementRenderer': adPlacementRenderer!.toJson(),
      };

  /// data class
}

class PlayerResponseRenderer {
  final PlayerResponseConfig? config;
  final MusicShelfContent? renderer;

  const PlayerResponseRenderer({this.config, this.renderer});

  factory PlayerResponseRenderer.fromJson(Map<String, Object?> json) => PlayerResponseRenderer(
        config: _configOf(json['config']),
        renderer: _contentOf(json['renderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (config != null) 'config': config!.toJson(),
        if (renderer != null) 'renderer': renderer!.toJson(),
      };

  /// data class

  /// data class

  /// data class

  /// data class
}

class PlayerResponseConfig {
  final PlayerResponsePlacementConfig? adPlacementConfig;

  const PlayerResponseConfig({this.adPlacementConfig});

  factory PlayerResponseConfig.fromJson(Map<String, Object?> json) => PlayerResponseConfig(
        adPlacementConfig:
            _placementConfigOf(json['adPlacementConfig']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (adPlacementConfig != null)
          'adPlacementConfig': adPlacementConfig!.toJson(),
      };
}

class PlayerResponsePlacementConfig {
  final String? kind;

  const PlayerResponsePlacementConfig({this.kind});

  factory PlayerResponsePlacementConfig.fromJson(Map<String, Object?> json) =>
      PlayerResponsePlacementConfig(kind: jstr(json['kind']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (kind != null) 'kind': kind,
      };
}

class PlayerResponseContent {
  final PlayerResponseVideoAd? instreamVideoAdRenderer;

  const MusicShelfContent({this.instreamVideoAdRenderer});

  factory MusicShelfContent.fromJson(Map<String, Object?> json) => MusicShelfContent(
        instreamVideoAdRenderer:
            _videoAdOf(json['instreamVideoAdRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (instreamVideoAdRenderer != null)
          'instreamVideoAdRenderer': instreamVideoAdRenderer!.toJson(),
      };
}

class PlayerResponseVideoAd {
  final String? playerVars;
  final int? skipOffsetMilliseconds;

  const PlayerResponseVideoAd({this.playerVars, this.skipOffsetMilliseconds});

  factory PlayerResponseVideoAd.fromJson(Map<String, Object?> json) => PlayerResponseVideoAd(
        playerVars: jstr(json['playerVars']),
        skipOffsetMilliseconds: jint(json['skipOffsetMilliseconds']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (playerVars != null) 'playerVars': playerVars,
        if (skipOffsetMilliseconds != null)
          'skipOffsetMilliseconds': skipOffsetMilliseconds,
      };
}

class PlayerResponsePlayabilityStatus {
  final String status;
  final String? reason;

  /// Keep this wire-only signal out of the public constructor and copy
  /// contract.
  int? desktopLegacyAgeGateReason;

  PlayerResponsePlayabilityStatus({required this.status, this.reason});

  factory PlayerResponsePlayabilityStatus.fromJson(Map<String, Object?> json) =>
      PlayerResponsePlayabilityStatus(
        status: jstr(json['status']) ?? '',
        reason: jstr(json['reason']),
        desktopLegacyAgeGateReason: jint(json['desktopLegacyAgeGateReason']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'status': status,
        if (reason != null) 'reason': reason,
        if (desktopLegacyAgeGateReason != null)
          'desktopLegacyAgeGateReason': desktopLegacyAgeGateReason,
      };
}

class PlayerResponseStreamingData {
  final List<PlayerResponseFormat>? formats;
  final List<PlayerResponseFormat> adaptiveFormats;
  final int? expiresInSeconds;
  final String? hlsManifestUrl;
  final String? dashManifestUrl;
  final String? serverAbrStreamingUrl;

  const PlayerResponseStreamingData({
    this.formats,
    this.adaptiveFormats = const [],
    this.expiresInSeconds,
    this.hlsManifestUrl,
    this.dashManifestUrl,
    this.serverAbrStreamingUrl,
  });

  factory PlayerResponseStreamingData.fromJson(Map<String, Object?> json) =>
      PlayerResponseStreamingData(
        formats: json.containsKey('formats') && json['formats'] != null
            ? PlayerFormatListSerializer.deserialize(json['formats'])
            : null,
        adaptiveFormats: json.containsKey('adaptiveFormats') &&
                json['adaptiveFormats'] != null
            ? PlayerFormatListSerializer.deserialize(json['adaptiveFormats'])
            : const [],
        expiresInSeconds: jint(json['expiresInSeconds']),
        hlsManifestUrl: jstr(json['hlsManifestUrl']),
        dashManifestUrl: jstr(json['dashManifestUrl']),
        serverAbrStreamingUrl: jstr(json['serverAbrStreamingUrl']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (formats != null)
          'formats': formats!.map((f) => f.toJson()).toList(),
        'adaptiveFormats': adaptiveFormats.map((f) => f.toJson()).toList(),
        if (expiresInSeconds != null) 'expiresInSeconds': expiresInSeconds,
        if (hlsManifestUrl != null) 'hlsManifestUrl': hlsManifestUrl,
        if (dashManifestUrl != null) 'dashManifestUrl': dashManifestUrl,
        if (serverAbrStreamingUrl != null)
          'serverAbrStreamingUrl': serverAbrStreamingUrl,
      };

  /// data class
}

class PlayerResponseFormat {
  final int itag;
  final String? url;
  final String mimeType;
  final int bitrate;
  final int? averageBitrate;
  final int? width;
  final int? height;
  final int? contentLength;
  final String? quality;
  final String? audioQuality;
  final String? approxDurationMs;
  final int? audioSampleRate;
  final int? audioChannels;
  final double? loudnessDb;
  final String? lastModified;
  final String? xtags;
  final PlayerResponseAudioTrack? audioTrack;
  final bool isDrc;
  final String? signatureCipher;
  final String? cipher;

  const PlayerResponseFormat({
    this.itag = -1,
    this.url,
    this.mimeType = '',
    this.bitrate = 0,
    this.averageBitrate,
    this.width,
    this.height,
    this.contentLength,
    this.quality,
    this.audioQuality,
    this.approxDurationMs,
    this.audioSampleRate,
    this.audioChannels,
    this.loudnessDb,
    this.lastModified,
    this.xtags,
    this.audioTrack,
    this.isDrc = false,
    this.signatureCipher,
    this.cipher,
  });

  factory PlayerResponseFormat.fromJson(Map<String, Object?> json) => PlayerResponseFormat(
        itag: jint(json['itag']) ?? -1,
        url: jstr(json['url']),
        mimeType: jstr(json['mimeType']) ?? '',
        bitrate: jint(json['bitrate']) ?? 0,
        averageBitrate: jint(json['averageBitrate']),
        width: jint(json['width']),
        height: jint(json['height']),
        contentLength: jint(json['contentLength']),
        quality: jstr(json['quality']),
        audioQuality: jstr(json['audioQuality']),
        approxDurationMs: jstr(json['approxDurationMs']),
        audioSampleRate: jint(json['audioSampleRate']),
        audioChannels: jint(json['audioChannels']),
        loudnessDb: jdouble(json['loudnessDb']),
        lastModified: jstr(json['lastModified']),
        xtags: jstr(json['xtags']),
        audioTrack: _audioTrackOf(json['audioTrack']),
        isDrc: jbool(json['isDrc']) ?? false,
        signatureCipher:
            jstr(json['signatureCipher']) ?? jstr(json['signature_cipher']),
        cipher: jstr(json['cipher']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'itag': itag,
        if (url != null) 'url': url,
        'mimeType': mimeType,
        'bitrate': bitrate,
        if (averageBitrate != null) 'averageBitrate': averageBitrate,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (contentLength != null) 'contentLength': contentLength,
        if (quality != null) 'quality': quality,
        if (audioQuality != null) 'audioQuality': audioQuality,
        if (approxDurationMs != null) 'approxDurationMs': approxDurationMs,
        if (audioSampleRate != null) 'audioSampleRate': audioSampleRate,
        if (audioChannels != null) 'audioChannels': audioChannels,
        if (loudnessDb != null) 'loudnessDb': loudnessDb,
        if (lastModified != null) 'lastModified': lastModified,
        if (xtags != null) 'xtags': xtags,
        if (audioTrack != null) 'audioTrack': audioTrack!.toJson(),
        'isDrc': isDrc,
        if (signatureCipher != null) 'signatureCipher': signatureCipher,
        if (cipher != null) 'cipher': cipher,
      };

  bool get isAudio => width == null;

  /// Kotlin data-class `copy`, including explicit null overrides: pass
  /// `_unset` (the default) to keep a value, `null` to clear it.
  PlayerResponseFormat copy({
    Object? itag = _unset,
    Object? url = _unset,
    Object? mimeType = _unset,
    Object? bitrate = _unset,
    Object? averageBitrate = _unset,
    Object? width = _unset,
    Object? height = _unset,
    Object? contentLength = _unset,
    Object? quality = _unset,
    Object? audioQuality = _unset,
    Object? approxDurationMs = _unset,
    Object? audioSampleRate = _unset,
    Object? audioChannels = _unset,
    Object? loudnessDb = _unset,
    Object? lastModified = _unset,
    Object? xtags = _unset,
    Object? audioTrack = _unset,
    Object? isDrc = _unset,
    Object? signatureCipher = _unset,
    Object? cipher = _unset,
  }) =>
      PlayerResponseFormat(
        itag: itag == _unset ? this.itag : itag as int,
        url: url == _unset ? this.url : url as String?,
        mimeType: mimeType == _unset ? this.mimeType : mimeType as String?,
        bitrate: bitrate == _unset ? this.bitrate : bitrate as int,
        averageBitrate: averageBitrate == _unset
            ? this.averageBitrate
            : averageBitrate as int?,
        width: width == _unset ? this.width : width as int?,
        height: height == _unset ? this.height : height as int?,
        contentLength: contentLength == _unset
            ? this.contentLength
            : contentLength as int?,
        quality: quality == _unset ? this.quality : quality as String?,
        audioQuality: audioQuality == _unset
            ? this.audioQuality
            : audioQuality as String?,
        approxDurationMs: approxDurationMs == _unset
            ? this.approxDurationMs
            : approxDurationMs as String?,
        audioSampleRate: audioSampleRate == _unset
            ? this.audioSampleRate
            : audioSampleRate as int?,
        audioChannels: audioChannels == _unset
            ? this.audioChannels
            : audioChannels as int?,
        loudnessDb: loudnessDb == _unset
            ? this.loudnessDb
            : loudnessDb as double?,
        lastModified: lastModified == _unset
            ? this.lastModified
            : lastModified as String?,
        xtags: xtags == _unset ? this.xtags : xtags as String?,
        audioTrack:
            audioTrack == _unset ? this.audioTrack : audioTrack as PlayerResponseAudioTrack?,
        isDrc: isDrc == _unset ? this.isDrc : isDrc as bool,
        signatureCipher: signatureCipher == _unset
            ? this.signatureCipher
            : signatureCipher as String?,
        cipher: cipher == _unset ? this.cipher : cipher as String?,
      );

  /// data class
}

class PlayerResponseAudioTrack {
  final String? id;
  final String? displayName;
  final bool? audioIsDefault;

  const PlayerResponseAudioTrack({this.id, this.displayName, this.audioIsDefault});

  factory PlayerResponseAudioTrack.fromJson(Map<String, Object?> json) => PlayerResponseAudioTrack(
        id: jstr(json['id']),
        displayName: jstr(json['displayName']),
        audioIsDefault: jbool(json['audioIsDefault']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (id != null) 'id': id,
        if (displayName != null) 'displayName': displayName,
        if (audioIsDefault != null) 'audioIsDefault': audioIsDefault,
      };
}

class PlayerResponsePlayerConfig {
  final PlayerResponseMediaCommonConfig? mediaCommonConfig;
  PlayerResponseAudioConfig? audioConfig;

  PlayerResponsePlayerConfig({this.mediaCommonConfig, this.audioConfig});

  factory PlayerResponsePlayerConfig.fromJson(Map<String, Object?> json) => PlayerResponsePlayerConfig(
        mediaCommonConfig: _mediaCommonConfigOf(json['mediaCommonConfig']),
        audioConfig: _audioConfigOf(json['audioConfig']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (mediaCommonConfig != null)
          'mediaCommonConfig': mediaCommonConfig!.toJson(),
        if (audioConfig != null) 'audioConfig': audioConfig!.toJson(),
      };

  PlayerResponsePlayerConfig copyWith({PlayerResponseMediaCommonConfig? mediaCommonConfig}) =>
      PlayerResponsePlayerConfig(mediaCommonConfig, audioConfig);

  @override
  bool operator ==(Object other) =>
      other is PlayerResponsePlayerConfig &&
      other.mediaCommonConfig == mediaCommonConfig &&
      other.audioConfig == audioConfig;

  @override
  int get hashCode =>
      31 * (mediaCommonConfig?.hashCode ?? 0) + (audioConfig?.hashCode ?? 0);

  @override
  String toString() =>
      'PlayerResponsePlayerConfig(mediaCommonConfig=$mediaCommonConfig, '
      'audioConfig=$audioConfig)';

  /// data class

  /// data class
}

class PlayerResponseAudioConfig {
  final double? loudnessDb;
  final double? perceptualLoudnessDb;

  const PlayerResponseAudioConfig({this.loudnessDb, this.perceptualLoudnessDb});

  factory PlayerResponseAudioConfig.fromJson(Map<String, Object?> json) => PlayerResponseAudioConfig(
        loudnessDb: jdouble(json['loudnessDb']),
        perceptualLoudnessDb: jdouble(json['perceptualLoudnessDb']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (loudnessDb != null) 'loudnessDb': loudnessDb,
        if (perceptualLoudnessDb != null)
          'perceptualLoudnessDb': perceptualLoudnessDb,
      };
}

class PlayerResponseMediaCommonConfig {
  final PlayerResponseMediaUstreamerRequestConfig? mediaUstreamerRequestConfig;

  const PlayerResponseMediaCommonConfig({this.mediaUstreamerRequestConfig});

  factory PlayerResponseMediaCommonConfig.fromJson(Map<String, Object?> json) =>
      PlayerResponseMediaCommonConfig(
        mediaUstreamerRequestConfig: _mediaUstreamerRequestConfigOf(
            json['mediaUstreamerRequestConfig']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (mediaUstreamerRequestConfig != null)
          'mediaUstreamerRequestConfig': mediaUstreamerRequestConfig!.toJson(),
      };

  /// data class
}

class PlayerResponseMediaUstreamerRequestConfig {
  final String? videoPlaybackUstreamerConfig;

  const PlayerResponseMediaUstreamerRequestConfig({this.videoPlaybackUstreamerConfig});

  factory PlayerResponseMediaUstreamerRequestConfig.fromJson(Map<String, Object?> json) =>
      PlayerResponseMediaUstreamerRequestConfig(
        videoPlaybackUstreamerConfig:
            jstr(json['videoPlaybackUstreamerConfig']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
            if (videoPlaybackUstreamerConfig != null)
              'videoPlaybackUstreamerConfig': videoPlaybackUstreamerConfig,
          };
}

class PlayerResponseVideoDetails {
  final String videoId;
  final String? title;
  final String? author;
  final String? channelId;
  final String? lengthSeconds;
  final String? musicVideoType;
  final String? viewCount;
  final Thumbnails? thumbnail;
  final bool? isLiveContent;

  const PlayerResponseVideoDetails({
    this.videoId = '',
    this.title,
    this.author,
    this.channelId,
    this.lengthSeconds,
    this.musicVideoType,
    this.viewCount,
    this.thumbnail,
    this.isLiveContent,
  });

  factory PlayerResponseVideoDetails.fromJson(Map<String, Object?> json) => PlayerResponseVideoDetails(
        videoId: jstr(json['videoId']) ?? '',
        title: jstr(json['title']),
        author: jstr(json['author']),
        channelId: jstr(json['channelId']),
        lengthSeconds: jstr(json['lengthSeconds']),
        musicVideoType: jstr(json['musicVideoType']),
        viewCount: jstr(json['viewCount']),
        thumbnail: _thumbnailsOf(json['thumbnail']),
        isLiveContent: jbool(json['isLiveContent']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'videoId': videoId,
        if (title != null) 'title': title,
        if (author != null) 'author': author,
        if (channelId != null) 'channelId': channelId,
        if (lengthSeconds != null) 'lengthSeconds': lengthSeconds,
        if (musicVideoType != null) 'musicVideoType': musicVideoType,
        if (viewCount != null) 'viewCount': viewCount,
        if (thumbnail != null) 'thumbnail': thumbnail!.toJson(),
        if (isLiveContent != null) 'isLiveContent': isLiveContent,
      };
}

class PlayerResponsePlaybackTracking {
  final PlayerResponseVideostatsUrl? videostatsPlaybackUrl;
  final PlayerResponseVideostatsUrl? videostatsWatchtimeUrl;
  final PlayerResponseVideostatsUrl? atrUrl;
  final List<int>? videostatsScheduledFlushWalltimeSeconds;
  final int? videostatsDefaultFlushIntervalSeconds;

  const PlayerResponsePlaybackTracking({
    this.videostatsPlaybackUrl,
    this.videostatsWatchtimeUrl,
    this.atrUrl,
    this.videostatsScheduledFlushWalltimeSeconds,
    this.videostatsDefaultFlushIntervalSeconds,
  });

  factory PlayerResponsePlaybackTracking.fromJson(Map<String, Object?> json) =>
      PlayerResponsePlaybackTracking(
        videostatsPlaybackUrl: _videostatsUrlOf(json['videostatsPlaybackUrl']),
        videostatsWatchtimeUrl:
            _videostatsUrlOf(json['videostatsWatchtimeUrl']),
        atrUrl: _videostatsUrlOf(json['atrUrl']),
        videostatsScheduledFlushWalltimeSeconds:
            (jlist(json['videostatsScheduledFlushWalltimeSeconds']) ?? const [])
                .map(jint)
                .whereType<int>()
                .toList(),
        videostatsDefaultFlushIntervalSeconds:
            jint(json['videostatsDefaultFlushIntervalSeconds']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (videostatsPlaybackUrl != null)
          'videostatsPlaybackUrl': videostatsPlaybackUrl!.toJson(),
        if (videostatsWatchtimeUrl != null)
          'videostatsWatchtimeUrl': videostatsWatchtimeUrl!.toJson(),
        if (atrUrl != null) 'atrUrl': atrUrl!.toJson(),
        if (videostatsScheduledFlushWalltimeSeconds != null)
          'videostatsScheduledFlushWalltimeSeconds':
              videostatsScheduledFlushWalltimeSeconds,
        if (videostatsDefaultFlushIntervalSeconds != null)
          'videostatsDefaultFlushIntervalSeconds':
              videostatsDefaultFlushIntervalSeconds,
      };

  /// data class
}

class PlayerResponseVideostatsUrl {
  final String baseUrl;

  const PlayerResponseVideostatsUrl({required this.baseUrl});

  factory PlayerResponseVideostatsUrl.fromJson(Map<String, Object?> json) =>
      PlayerResponseVideostatsUrl(baseUrl: jstr(json['baseUrl']) ?? '');

  Map<String, Object?> toJson() => {'baseUrl': baseUrl};
}
