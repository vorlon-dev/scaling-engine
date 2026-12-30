/// Port of `sabr/SabrBootstrapFactory.kt`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../extraction/format_selectors.dart';
import '../models/response/player_response.dart';
import '../models/youtube_client.dart';
import '../utils/iterable.dart';
import 'sabr_models.dart';

/// `PlayerResponse.toSabrBootstrap(client, …)` — builds a SABR bootstrap
/// from a player response and the selected [YouTubeClient].
SabrBootstrap toSabrBootstrap(
  PlayerResponse response, {
  required YouTubeClient client,
  required PlayerResponse.StreamingData.Format audioFormat,
  String? poToken,
  PlayerResponse.StreamingData.Format? videoFormat,
}) {
  if (!client.useSabr) {
    throw ArgumentError('Selected player client is not configured for SABR');
  }
  return toSabrBootstrapForClient(
    response,
    clientId: int.parse(client.clientId),
    clientVersion: client.clientVersion,
    audioFormat: audioFormat,
    poToken: poToken,
    requestUserAgent: client.userAgent,
    requestOrigin: sabrRequestOrigin(client.clientName),
    videoFormat: videoFormat,
  );
}

/// `PlayerResponse.toSabrBootstrap(clientId, …)` — the low-level overload
/// taking explicit client identity.
SabrBootstrap toSabrBootstrapForClient(
  PlayerResponse response, {
  required int clientId,
  required String clientVersion,
  required PlayerResponse.StreamingData.Format audioFormat,
  String? poToken,
  String? requestUserAgent,
  String? requestOrigin,
  String? serverAbrStreamingUrlOverride,
  PlayerResponse.StreamingData.Format? videoFormat,
  bool allowWebmVideo = true,
}) {
  if (clientId <= 0) {
    throw ArgumentError('SABR client ID must be positive');
  }
  final streaming = response.streamingData;
  if (streaming == null) {
    throw ArgumentError('Player response has no streamingData');
  }
  final String serverAbrStreamingUrl;
  if (serverAbrStreamingUrlOverride != null) {
    serverAbrStreamingUrl = serverAbrStreamingUrlOverride;
  } else if (streaming.serverAbrStreamingUrl != null) {
    serverAbrStreamingUrl = streaming.serverAbrStreamingUrl!;
  } else {
    throw ArgumentError('Player response has no serverAbrStreamingUrl');
  }
  requireAllowedSabrUrl(serverAbrStreamingUrl);
  final ustreamerConfig = response
      .playerConfig?.mediaCommonConfig?.mediaUstreamerRequestConfig
      ?.videoPlaybackUstreamerConfig;
  if (ustreamerConfig == null) {
    throw ArgumentError('Player response has no videoPlaybackUstreamerConfig');
  }
  final discardVideo = sabrDiscardVideoFormat(streaming);
  if (discardVideo == null) {
    throw StateError('Player response has no SABR video format to discard');
  }
  final approxMs = audioFormat.approxDurationMs != null
      ? int.tryParse(audioFormat.approxDurationMs!)
      : null;
  final lengthSeconds = response.videoDetails?.lengthSeconds;
  final lengthMs = lengthSeconds != null && int.tryParse(lengthSeconds) != null
      ? int.parse(lengthSeconds) * 1000
      : null;
  final int durationMs;
  if (approxMs != null) {
    durationMs = approxMs;
  } else if (lengthMs != null) {
    durationMs = lengthMs;
  } else {
    throw StateError('Player response has no duration');
  }
  if (durationMs <= 0) {
    throw ArgumentError('Player response has an invalid duration');
  }
  final audioFormatId = _toSabrFormatId(audioFormat);
  final discardVideoFormatId = _toSabrFormatId(discardVideo);
  final selectedVideoFormatId =
      videoFormat != null ? _toSabrFormatId(videoFormat) : null;
  if (audioFormatId.lastModified <= 0) {
    throw ArgumentError('SABR audio format has no last-modified identity');
  }
  if (discardVideoFormatId.lastModified <= 0) {
    throw ArgumentError('SABR video format has no last-modified identity');
  }
  if (selectedVideoFormatId != null && selectedVideoFormatId.lastModified <= 0) {
    throw ArgumentError(
        'Selected SABR video format has no last-modified identity');
  }
  final rawVideoId = response.videoDetails?.videoId;
  if (rawVideoId == null || rawVideoId.trim().isEmpty) {
    throw ArgumentError('Player response has no video ID');
  }
  final videoId = rawVideoId;
  final List<SabrVideoVariant> videoVariants;
  if (videoFormat == null) {
    videoVariants = const [];
  } else {
    final byHeight = <int, List<PlayerResponse.StreamingData.Format>>{};
    for (final format in streaming.adaptiveFormats) {
      final lastModified = (format.lastModified != null
              ? int.tryParse(format.lastModified!)
              : null) ??
          0;
      if (!format.isAudio &&
          (format.height ?? 0) > 0 &&
          lastModified > 0 &&
          (allowWebmVideo ||
              !format.mimeType.toLowerCase().contains('webm'))) {
        byHeight.putIfAbsent(format.height!, () => []).add(format);
      }
    }
    final variants = <SabrVideoVariant>[];
    for (final group in byHeight.values) {
      final best = selectBestVideoFormat(group, requireUrl: false);
      if (best == null) continue;
      final averageBitrate = best.averageBitrate;
      variants.add(SabrVideoVariant(
        format: _toSabrFormatId(best),
        width: best.width,
        height: best.height!,
        bitrate:
            (averageBitrate != null && averageBitrate > 0) ? averageBitrate : best.bitrate,
        mimeType: best.mimeType.substringBefore(';').trim(),
        contentLengthBytes: best.contentLength,
      ));
    }
    variants.sort((a, b) => a.height.compareTo(b.height));
    videoVariants = variants;
  }

  return SabrBootstrap(
    videoId: videoId,
    serverAbrStreamingUrl: serverAbrStreamingUrl,
    videoPlaybackUstreamerConfig: decodeBase64Url(
      ustreamerConfig,
      'videoPlaybackUstreamerConfig',
      _MAX_USTREAMER_CONFIG_BYTES,
    ),
    clientName: clientId,
    clientVersion: clientVersion,
    audioFormat: audioFormatId,
    discardVideoFormat: discardVideoFormatId,
    discardVideoHeight: discardVideo.height ?? 144,
    selectedVideoFormat: selectedVideoFormatId,
    selectedVideoWidth: videoFormat?.width,
    selectedVideoHeight: videoFormat?.height,
    selectedVideoContentLengthBytes: videoFormat?.contentLength,
    selectedVideoMimeType:
        videoFormat?.mimeType.substringBefore(';')?.trim(),
    selectedVideoBitrate: videoFormat?.bitrate,
    durationMs: durationMs,
    contentLengthBytes: audioFormat.contentLength,
    mimeType: audioFormat.mimeType.substringBefore(';').trim(),
    audioTrackId: audioFormat.audioTrack?.id,
    isDrc: audioFormat.isDrc,
    poToken: (poToken != null && poToken.trim().isNotEmpty)
        ? decodeBase64Url(poToken, 'poToken', MAX_PO_TOKEN_BYTES)
        : null,
    requestUserAgent: requestUserAgent,
    requestOrigin: requestOrigin,
    videoVariants: videoVariants,
  );
}

/// Smallest rendition that can identify itself; a malformed 144p entry
/// must not hide a usable 240p one.
PlayerResponse.StreamingData.Format? sabrDiscardVideoFormat(
    PlayerResponse.StreamingData streaming) {
  PlayerResponse.StreamingData.Format? best;
  for (final format in streaming.adaptiveFormats) {
    if (format.isAudio) continue;
    if ((format.height ?? 0) <= 0) continue;
    final lastModified = format.lastModified != null
        ? int.tryParse(format.lastModified!)
        : null;
    if ((lastModified ?? 0) <= 0) continue;
    if (best == null) {
      best = format;
      continue;
    }
    final bestHeight = best.height ?? 0;
    final height = format.height ?? 0;
    if (height < bestHeight || (height == bestHeight && format.bitrate < best.bitrate)) {
      best = format;
    }
  }
  return best;
}

/// Cheap version of the checks [toSabrBootstrap] enforces, so client
/// discovery does not stop on a SABR response that bootstrap construction
/// would reject anyway.
bool hasSabrBootstrapPrerequisites(PlayerResponse response) {
  final streaming = response.streamingData;
  if (streaming == null) return false;
  final audio = streaming.adaptiveFormats
      .where((format) => isSabrAudioCandidate(response, format))
      .toList();
  final ustreamer = response
      .playerConfig?.mediaCommonConfig?.mediaUstreamerRequestConfig
      ?.videoPlaybackUstreamerConfig;
  final serverAbrStreamingUrl = streaming.serverAbrStreamingUrl;
  final videoId = response.videoDetails?.videoId;
  return (serverAbrStreamingUrl != null && serverAbrStreamingUrl.trim().isNotEmpty) &&
      (ustreamer != null && ustreamer.trim().isNotEmpty) &&
      (videoId != null && videoId.trim().isNotEmpty) &&
      sabrDiscardVideoFormat(streaming) != null &&
      audio.isNotEmpty;
}

/// A running live video has no duration yet, so SABR cannot play it, but
/// YouTube also offers it as an HLS playlist.
bool offersLiveOnlyAsPlaylist(PlayerResponse response) =>
    response.videoDetails?.isLiveContent == true &&
    (response.streamingData?.hlsManifestUrl ?? '').trim().isNotEmpty &&
    !hasSabrBootstrapPrerequisites(response);

bool isSabrAudioCandidate(
  PlayerResponse response,
  PlayerResponse.StreamingData.Format format,
) {
  final approxMs = format.approxDurationMs != null
      ? int.tryParse(format.approxDurationMs!)
      : null;
  final lengthSeconds = response.videoDetails?.lengthSeconds;
  final lengthMs = lengthSeconds != null && int.tryParse(lengthSeconds) != null
      ? int.parse(lengthSeconds) * 1000
      : null;
  final durationMs = approxMs ?? lengthMs ?? 0;
  final lastModified = format.lastModified != null
      ? int.tryParse(format.lastModified!)
      : null;
  return format.isAudio &&
      format.itag > 0 &&
      (lastModified ?? 0) > 0 &&
      durationMs > 0;
}

String? sabrRequestOrigin(String clientName) {
  switch (clientName) {
    case 'WEB_REMIX':
      return 'https://music.youtube.com';
    case 'MWEB':
      return 'https://m.youtube.com';
    case 'WEB':
      return 'https://www.youtube.com';
    default:
      return null;
  }
}

/// `SabrFormatId.matches(other)` — receiver is the locally selected format.
bool matchesSabrFormatId(SabrFormatId formatId, SabrFormatId other) =>
    formatId.itag == other.itag &&
    (other.lastModified == 0 || formatId.lastModified == other.lastModified) &&
    ((other.xtags ?? '').isEmpty || formatId.xtags == other.xtags);

String requireAllowedSabrUrl(String value) {
  Uri url;
  try {
    url = Uri.parse(value);
  } catch (_) {
    throw SabrProtocolException('Invalid SABR streaming URL');
  }
  final host = url.host.toLowerCase();
  if (url.scheme != 'https' ||
      url.port != 443 ||
      (host != 'googlevideo.com' && !host.endsWith('.googlevideo.com')) ||
      url.path != '/videoplayback' ||
      url.userInfo.isNotEmpty) {
    throw SabrProtocolException(
        'SABR streaming URL is not an HTTPS googlevideo endpoint');
  }
  return value;
}

SabrFormatId _toSabrFormatId(PlayerResponse.StreamingData.Format format) {
  final lastModified = format.lastModified != null
      ? int.tryParse(format.lastModified!)
      : null;
  return SabrFormatId(format.itag,
      lastModified: lastModified ?? 0, xtags: format.xtags);
}

Uint8List decodeBase64Url(
  String value,
  String fieldName,
  int maxDecodedBytes,
) {
  final maxEncodedLength = ((maxDecodedBytes + 2) ~/ 3) * 4;
  if (value.length > maxEncodedLength) {
    throw SabrProtocolException(
        'Player response $fieldName exceeded the size limit');
  }
  final standard = value.replaceAll('-', '+').replaceAll('_', '/');
  final paddedLength =
      standard.length + (4 - standard.length % 4) % 4;
  final padded = standard.padRight(paddedLength, '=');
  Uint8List decoded;
  try {
    decoded = base64Decode(padded);
  } catch (_) {
    throw SabrProtocolException('Player response has an invalid $fieldName');
  }
  if (decoded.length > maxDecodedBytes) {
    throw SabrProtocolException(
        'Player response $fieldName exceeded the size limit');
  }
  return decoded;
}

const int _MAX_USTREAMER_CONFIG_BYTES = 64 * 1024;
const int MAX_PO_TOKEN_BYTES = 16 * 1024;
