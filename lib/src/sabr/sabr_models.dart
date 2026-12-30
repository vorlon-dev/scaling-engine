/// Port of `sabr/SabrModels.kt`.
///
/// Dart flattening note: Kotlin's nested `SabrEvent.*` classes become
/// top-level `SabrEvent*` classes extending the sealed [SabrEvent].
library;

import 'dart:typed_data';

/// Marker mirroring Kotlin's `@RequiresOptIn` annotation for experimental
/// SABR API.
class ExperimentalSabrApi {
  const ExperimentalSabrApi();
}

/// // data class
class SabrFormatId {
  final int itag;
  final int lastModified;
  final String? xtags;

  const SabrFormatId(this.itag, {this.lastModified = 0, this.xtags});

  @override
  bool operator ==(Object other) =>
      other is SabrFormatId &&
      other.itag == itag &&
      other.lastModified == lastModified &&
      other.xtags == xtags;

  @override
  int get hashCode => Object.hash(itag, lastModified, xtags);

  @override
  String toString() =>
      'SabrFormatId(itag=$itag, lastModified=$lastModified, xtags=$xtags)';
}

/// // data class
class SabrBootstrap {
  final String videoId;
  final String serverAbrStreamingUrl;
  final Uint8List videoPlaybackUstreamerConfig;
  final int clientName;
  final String clientVersion;
  final SabrFormatId audioFormat;
  final SabrFormatId discardVideoFormat;
  final int discardVideoHeight;
  final SabrFormatId? selectedVideoFormat;
  final int? selectedVideoWidth;
  final int? selectedVideoHeight;
  final int? selectedVideoContentLengthBytes;
  final String? selectedVideoMimeType;
  final int? selectedVideoBitrate;
  final int durationMs;
  final int? contentLengthBytes;
  final String mimeType;
  final String? audioTrackId;
  final bool isDrc;
  final Uint8List? poToken;
  final String? requestUserAgent;
  final String? requestOrigin;

  /// Video renditions this session can also stream, one per height, lowest
  /// first.
  final List<SabrVideoVariant> videoVariants;

  /// Visitor used by the player request, retained for late streaming-token
  /// binding. Never log it.
  final String? tokenVisitorData;

  const SabrBootstrap({
    required this.videoId,
    required this.serverAbrStreamingUrl,
    required this.videoPlaybackUstreamerConfig,
    required this.clientName,
    required this.clientVersion,
    required this.audioFormat,
    required this.discardVideoFormat,
    required this.discardVideoHeight,
    this.selectedVideoFormat,
    this.selectedVideoWidth,
    this.selectedVideoHeight,
    this.selectedVideoContentLengthBytes,
    this.selectedVideoMimeType,
    this.selectedVideoBitrate,
    required this.durationMs,
    this.contentLengthBytes,
    required this.mimeType,
    this.audioTrackId,
    this.isDrc = false,
    this.poToken,
    this.requestUserAgent,
    this.requestOrigin,
    this.videoVariants = const [],
    this.tokenVisitorData,
  });

  @override
  String toString() =>
      'SabrBootstrap(audioItag=${audioFormat.itag}, '
      'videoItag=${selectedVideoFormat?.itag}, '
      'streamingUrlPresent=${serverAbrStreamingUrl.isNotEmpty}, '
      'ustreamerConfigSize=${videoPlaybackUstreamerConfig.length}, '
      'poTokenSize=${poToken?.length ?? 0})';

  /// Returns this session retargeted at [variant]; audio and session
  /// state are unchanged.
  SabrBootstrap withVideoVariant(SabrVideoVariant variant) {
    if (!videoVariants.contains(variant)) {
      throw ArgumentError('Video variant is not part of this SABR session');
    }
    return _copy(
      selectedVideoFormat: variant.format,
      selectedVideoWidth: variant.width,
      selectedVideoHeight: variant.height,
      selectedVideoContentLengthBytes: variant.contentLengthBytes,
      selectedVideoMimeType: variant.mimeType,
      selectedVideoBitrate: variant.bitrate,
    );
  }

  SabrBootstrap _copy({
    Object? selectedVideoFormat = _unset,
    Object? selectedVideoWidth = _unset,
    Object? selectedVideoHeight = _unset,
    Object? selectedVideoContentLengthBytes = _unset,
    Object? selectedVideoMimeType = _unset,
    Object? selectedVideoBitrate = _unset,
  }) =>
      SabrBootstrap(
        videoId: videoId,
        serverAbrStreamingUrl: serverAbrStreamingUrl,
        videoPlaybackUstreamerConfig: videoPlaybackUstreamerConfig,
        clientName: clientName,
        clientVersion: clientVersion,
        audioFormat: audioFormat,
        discardVideoFormat: discardVideoFormat,
        discardVideoHeight: discardVideoHeight,
        selectedVideoFormat: identical(selectedVideoFormat, _unset)
            ? this.selectedVideoFormat
            : selectedVideoFormat as SabrFormatId?,
        selectedVideoWidth: identical(selectedVideoWidth, _unset)
            ? this.selectedVideoWidth
            : selectedVideoWidth as int?,
        selectedVideoHeight: identical(selectedVideoHeight, _unset)
            ? this.selectedVideoHeight
            : selectedVideoHeight as int?,
        selectedVideoContentLengthBytes:
            identical(selectedVideoContentLengthBytes, _unset)
                ? this.selectedVideoContentLengthBytes
                : selectedVideoContentLengthBytes as int?,
        selectedVideoMimeType: identical(selectedVideoMimeType, _unset)
            ? this.selectedVideoMimeType
            : selectedVideoMimeType as String?,
        selectedVideoBitrate: identical(selectedVideoBitrate, _unset)
            ? this.selectedVideoBitrate
            : selectedVideoBitrate as int?,
        durationMs: durationMs,
        contentLengthBytes: contentLengthBytes,
        mimeType: mimeType,
        audioTrackId: audioTrackId,
        isDrc: isDrc,
        poToken: poToken,
        requestUserAgent: requestUserAgent,
        requestOrigin: requestOrigin,
        videoVariants: videoVariants,
        tokenVisitorData: tokenVisitorData,
      );

  @override
  bool operator ==(Object other) =>
      other is SabrBootstrap &&
      videoId == other.videoId &&
      serverAbrStreamingUrl == other.serverAbrStreamingUrl &&
      _bytesEquals(
          videoPlaybackUstreamerConfig, other.videoPlaybackUstreamerConfig) &&
      clientName == other.clientName &&
      clientVersion == other.clientVersion &&
      audioFormat == other.audioFormat &&
      discardVideoFormat == other.discardVideoFormat &&
      discardVideoHeight == other.discardVideoHeight &&
      selectedVideoFormat == other.selectedVideoFormat &&
      selectedVideoWidth == other.selectedVideoWidth &&
      selectedVideoHeight == other.selectedVideoHeight &&
      selectedVideoContentLengthBytes == other.selectedVideoContentLengthBytes &&
      selectedVideoMimeType == other.selectedVideoMimeType &&
      selectedVideoBitrate == other.selectedVideoBitrate &&
      durationMs == other.durationMs &&
      contentLengthBytes == other.contentLengthBytes &&
      mimeType == other.mimeType &&
      audioTrackId == other.audioTrackId &&
      isDrc == other.isDrc &&
      requestUserAgent == other.requestUserAgent &&
      requestOrigin == other.requestOrigin &&
      videoVariants == other.videoVariants &&
      tokenVisitorData == other.tokenVisitorData &&
      (poToken == null
          ? other.poToken == null
          : other.poToken != null &&
              _bytesEquals(poToken, other.poToken as Uint8List));

  @override
  int get hashCode => Object.hashAll([
        serverAbrStreamingUrl,
        Object.hashAll(videoPlaybackUstreamerConfig),
        clientName,
        clientVersion,
        audioFormat,
        discardVideoFormat,
        discardVideoHeight,
        selectedVideoFormat,
        selectedVideoWidth,
        selectedVideoHeight,
        selectedVideoContentLengthBytes,
        selectedVideoMimeType,
        selectedVideoBitrate,
        durationMs,
        contentLengthBytes,
        mimeType,
        audioTrackId,
        isDrc,
        poToken == null ? null : Object.hashAll(poToken!),
        requestUserAgent,
        requestOrigin,
        Object.hashAllUnordered(videoVariants),
        tokenVisitorData,
      ]);

  static const Object _unset = Object();
}

/// // data class
class SabrVideoVariant {
  final SabrFormatId format;
  final int? width;
  final int height;

  /// Average bitrate when YouTube reports one, otherwise the peak bitrate.
  final int bitrate;
  final String mimeType;
  final int? contentLengthBytes;

  const SabrVideoVariant({
    required this.format,
    required this.width,
    required this.height,
    required this.bitrate,
    required this.mimeType,
    required this.contentLengthBytes,
  });

  @override
  bool operator ==(Object other) =>
      other is SabrVideoVariant &&
      other.format == format &&
      other.width == width &&
      other.height == height &&
      other.bitrate == bitrate &&
      other.mimeType == mimeType &&
      other.contentLengthBytes == contentLengthBytes;

  @override
  int get hashCode =>
      Object.hash(format, width, height, bitrate, mimeType, contentLengthBytes);
}

enum SabrMediaType { AUDIO, VIDEO }

/// // data class
class SabrMediaHeader {
  final int headerId;
  final String? videoId;
  final SabrFormatId formatId;
  final int startRange;
  final int compressionAlgorithm;
  final bool isInitSegment;
  final int sequenceNumber;
  final int startMs;
  final int durationMs;
  final int contentLength;

  const SabrMediaHeader({
    required this.headerId,
    this.videoId,
    this.formatId = const SabrFormatId(0),
    this.startRange = 0,
    this.compressionAlgorithm = 0,
    this.isInitSegment = false,
    this.sequenceNumber = 0,
    this.startMs = 0,
    this.durationMs = 0,
    this.contentLength = 0,
  });
}

/// // data class
class SabrFormatInitialization {
  final SabrFormatId formatId;
  final int? endTimeMs;
  final int? endSegmentNumber;
  final int? durationMs;

  const SabrFormatInitialization(
    this.formatId,
    this.endTimeMs,
    this.endSegmentNumber,
    this.durationMs,
  );
}

/// // data class
class SabrSegment {
  final SabrMediaHeader header;
  final Uint8List data;

  const SabrSegment(this.header, this.data);

  @override
  bool operator ==(Object other) =>
      other is SabrSegment &&
      other.header == header &&
      _bytesEquals(data, other.data);

  @override
  int get hashCode => 31 * header.hashCode + Object.hashAll(data);
}

/// [data] is a whole segment, or one piece of it when the stream was asked
/// for partial segments.
///
/// // data class
class SabrChunk {
  final Uint8List data;
  final int startRange;
  final bool isInitialization;
  final int? sequenceNumber;

  /// [startMs] and [durationMs] describe the whole segment on each of its
  /// pieces.
  final int? startMs;
  final int? durationMs;

  /// False while more pieces of this segment follow.
  final bool isSegmentEnd;

  const SabrChunk({
    required this.data,
    required this.startRange,
    required this.isInitialization,
    required this.sequenceNumber,
    required this.startMs,
    required this.durationMs,
    this.isSegmentEnd = true,
  });

  int get endRangeExclusive {
    if (startRange < 0 || startRange > 9223372036854775807 - data.length) {
      throw ArgumentError('SABR chunk has an invalid byte range');
    }
    return startRange + data.length;
  }

  @override
  bool operator ==(Object other) =>
      other is SabrChunk &&
      other.startRange == startRange &&
      other.isInitialization == isInitialization &&
      other.sequenceNumber == sequenceNumber &&
      other.startMs == startMs &&
      other.durationMs == durationMs &&
      other.isSegmentEnd == isSegmentEnd &&
      _bytesEquals(data, other.data);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(data),
        startRange,
        isInitialization,
        sequenceNumber,
        startMs,
        durationMs,
        isSegmentEnd,
      );
}

/// // data class
class SabrBufferedRange {
  final SabrFormatId formatId;
  final int startTimeMs;
  final int durationMs;
  final int startSegmentIndex;
  final int endSegmentIndex;

  const SabrBufferedRange({
    required this.formatId,
    required this.startTimeMs,
    required this.durationMs,
    required this.startSegmentIndex,
    required this.endSegmentIndex,
  });
}

/// // data class
class SabrResponseDiagnostics {
  final int requestNumber;
  final int requestPlayerTimeMs;
  final int? observedPlaybackPositionMs;
  final List<SabrBufferedRange> bufferedRanges;
  final List<int> receivedSequences;
  final List<int> receivedStartRanges;
  final List<int> receivedContentLengths;
  final bool initializationReceived;
  final int playbackCookieSize;
  final Set<int> contextTypes;
  final Set<int> activeContextTypes;
  final int targetAudioReadaheadMs;
  final int minAudioReadaheadMs;
  final int maxTimeSinceLastRequestMs;
  final int backoffTimeMs;
  final int responseBytes;
  final int selectedMediaBytes;
  final int cumulativeMediaBytes;
  final int selectedSegmentCount;
  final int cumulativeSegmentCount;
  final int transientRetryCount;
  final int noProgressRequestCount;
  final int? protectionStatus;
  final int? protectionMaxRetries;
  final int? httpStatus;
  final String? contentType;
  final String? failureCategory;
  final String? failureMessage;

  /// Time spent waiting for response body bytes, for throughput estimates.
  final int networkReadMs;

  const SabrResponseDiagnostics({
    required this.requestNumber,
    required this.requestPlayerTimeMs,
    required this.observedPlaybackPositionMs,
    required this.bufferedRanges,
    required this.receivedSequences,
    required this.receivedStartRanges,
    required this.receivedContentLengths,
    required this.initializationReceived,
    required this.playbackCookieSize,
    required this.contextTypes,
    required this.activeContextTypes,
    required this.targetAudioReadaheadMs,
    required this.minAudioReadaheadMs,
    required this.maxTimeSinceLastRequestMs,
    required this.backoffTimeMs,
    this.responseBytes = 0,
    this.networkReadMs = 0,
    this.selectedMediaBytes = 0,
    this.cumulativeMediaBytes = 0,
    this.selectedSegmentCount = 0,
    this.cumulativeSegmentCount = 0,
    this.transientRetryCount = 0,
    this.noProgressRequestCount = 0,
    this.protectionStatus,
    this.protectionMaxRetries,
    this.httpStatus,
    this.contentType,
    this.failureCategory,
    this.failureMessage,
  });
}

/// // data class
class SabrContext {
  final int type;
  final Uint8List value;
  final bool sendByDefault;
  final int writePolicy;

  const SabrContext(this.type, this.value, this.sendByDefault, this.writePolicy);

  @override
  String toString() =>
      'SabrContext(type=$type, valueSize=${value.length}, '
      'sendByDefault=$sendByDefault, writePolicy=$writePolicy)';

  @override
  bool operator ==(Object other) =>
      other is SabrContext &&
      other.type == type &&
      _bytesEquals(value, other.value) &&
      other.sendByDefault == sendByDefault &&
      other.writePolicy == writePolicy;

  @override
  int get hashCode =>
      (((type * 31) + Object.hashAll(value)) * 31 + sendByDefault.hashCode) *
          31 +
      writePolicy;
}

/// The sealed `SabrEvent` interface; Kotlin's nested classes become
/// top-level `SabrEvent*` classes.
sealed class SabrEvent {
  const SabrEvent();
}

/// // data class
class SabrEventMediaHeader extends SabrEvent {
  final SabrMediaHeader header;

  const SabrEventMediaHeader(this.header);
}

/// // data class
class SabrEventSegment extends SabrEvent {
  final SabrSegment segment;

  const SabrEventSegment(this.segment);
}

/// // data class
class SabrEventFormatInitialized extends SabrEvent {
  final SabrFormatInitialization? initialization;

  const SabrEventFormatInitialized(this.initialization);
}

/// // data class
class SabrEventNextRequestPolicy extends SabrEvent {
  final int targetAudioReadaheadMs;
  final int maxTimeSinceLastRequestMs;
  final int backoffTimeMs;
  final int minAudioReadaheadMs;
  final Uint8List? playbackCookie;

  const SabrEventNextRequestPolicy({
    required this.targetAudioReadaheadMs,
    required this.maxTimeSinceLastRequestMs,
    required this.backoffTimeMs,
    required this.minAudioReadaheadMs,
    required this.playbackCookie,
  });

  @override
  String toString() =>
      'NextRequestPolicy(targetAudioReadaheadMs=$targetAudioReadaheadMs, '
      'maxTimeSinceLastRequestMs=$maxTimeSinceLastRequestMs, '
      'backoffTimeMs=$backoffTimeMs, minAudioReadaheadMs=$minAudioReadaheadMs, '
      'playbackCookieSize=${playbackCookie?.length ?? 0})';
}

/// // data class
class SabrEventRedirect extends SabrEvent {
  final String url;

  const SabrEventRedirect(this.url);

  @override
  String toString() => 'Redirect(urlPresent=${url.isNotEmpty})';
}

/// // data class
class SabrEventContextUpdate extends SabrEvent {
  final SabrContext context;

  const SabrEventContextUpdate(this.context);
}

/// // data class
class SabrEventContextSendingPolicy extends SabrEvent {
  final Set<int> start;
  final Set<int> stop;
  final Set<int> discard;

  const SabrEventContextSendingPolicy(this.start, this.stop, this.discard);
}

/// // data class
class SabrEventStreamProtectionStatus extends SabrEvent {
  final int status;

  /// -1 when the protobuf field is absent (distinct from an explicit zero
  /// allowance).
  final int maxRetries;

  const SabrEventStreamProtectionStatus(this.status, this.maxRetries);
}

/// // data class
class SabrEventError extends SabrEvent {
  final String? type;
  final int code;

  const SabrEventError(this.type, this.code);
}

/// Kotlin `data object ReloadPlayerResponse`.
class SabrEventReloadPlayerResponse extends SabrEvent {
  const SabrEventReloadPlayerResponse();
}

/// Kotlin `data object EndOfTrack`.
class SabrEventEndOfTrack extends SabrEvent {
  const SabrEventEndOfTrack();
}

enum SabrFailureKind { PROTOCOL, ATTESTATION_REQUIRED, RELOAD_PLAYER }

enum SabrRecoveryAction { REFRESH_ATTESTATION, EXCLUDE_PROFILE }

SabrRecoveryAction sabrRecoveryAction(
  SabrFailureKind? failureKind,
  bool attestationRefreshAttempted,
) =>
    (failureKind == SabrFailureKind.ATTESTATION_REQUIRED &&
            !attestationRefreshAttempted)
        ? SabrRecoveryAction.REFRESH_ATTESTATION
        : SabrRecoveryAction.EXCLUDE_PROFILE;

class SabrProtocolException extends StateError {
  final SabrFailureKind kind;
  final int? httpStatusCode;

  SabrProtocolException(
    String message, {
    this.kind = SabrFailureKind.PROTOCOL,
    this.httpStatusCode,
  }) : super(message);
}

SabrProtocolException? findSabrProtocolException(Object error) {
  final visited = <Object>{};
  Object? current = error;
  while (current != null && visited.add(current)) {
    if (current is SabrProtocolException) return current;
    current = _causeOf(current);
  }
  return null;
}

Object? _causeOf(Object error) {
  try {
    final dynamic throwable = error;
    return throwable.cause as Object?;
  } catch (_) {
    return null;
  }
}

bool _bytesEquals(Uint8List? a, Uint8List? b) {
  if (a == null || b == null) return identical(a, b);
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
