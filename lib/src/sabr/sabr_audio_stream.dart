/// Port of `sabr/SabrAudioStream.kt` — fixed-format SABR transports.
///
/// Kotlin's `Flow`/`channelFlow` pipeline maps onto Dart `Stream`s built
/// from a `StreamController`; `buffer(0)` rendezvous behaviour is approx
///imated by the controller's default buffering.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../errors.dart';
import '../http.dart';
import '../logger.dart';
import '../utils/concurrency.dart';
import '../utils/utils.dart';
import 'sabr_bootstrap_factory.dart';
import 'sabr_models.dart';
import 'proto_wire.dart';
import 'sabr_proto_codec.dart';
import 'sabr_ump_processor.dart';

/// Fixed-format, audio-only SABR transport.
class SabrAudioStream {
  SabrAudioStream(
    this.httpClient,
    this.bootstrap, {
    this.maxRequestsWithoutProgress = 3,
    this.playbackPositionMs,
    this.onResponse,
    FutureOr<void> Function(int delayMillis)? requestRetryDelay,
    this.initialPlayerTimeMs = 0,
    InnerTubeLogger? logger,
    this.tokenSupplier,
  })  : requestRetryDelay =
            requestRetryDelay ?? SabrMediaStream.defaultRetryDelay,
        _delegate = SabrMediaStream(
          httpClient: httpClient,
          bootstrap: bootstrap,
          mediaType: SabrMediaType.AUDIO,
          tokenSupplier: tokenSupplier,
          maxRequestsWithoutProgress: maxRequestsWithoutProgress,
          playbackPositionMs: playbackPositionMs,
          onResponse: onResponse,
          requestRetryDelay: requestRetryDelay,
          initialPlayerTimeMs: initialPlayerTimeMs,
          logger: logger,
        );

  final ZoozyHttpClient httpClient;
  final SabrBootstrap bootstrap;
  final int maxRequestsWithoutProgress;
  final int Function()? playbackPositionMs;
  final void Function(SabrResponseDiagnostics diagnostics)? onResponse;
  final FutureOr<void> Function(int delayMillis) requestRetryDelay;
  final int initialPlayerTimeMs;
  final Future<Uint8List?> Function()? tokenSupplier;

  final SabrMediaStream _delegate;

  Stream<Uint8List> bytes() => chunks().map((it) => it.data);

  /// Emits one complete segment per chunk. With [partialSegments] a
  /// segment arrives in consecutive pieces as it downloads, so a player
  /// can start on its first frames. The last piece has
  /// [SabrChunk.isSegmentEnd] set. A retried request does not repeat
  /// bytes.
  Stream<SabrChunk> chunks([bool partialSegments = false]) =>
      _delegate.chunks(partialSegments);
}

/// Fixed-format SABR video transport synchronized to an external playback
/// clock.
class SabrVideoStream {
  SabrVideoStream(
    this.httpClient,
    this.bootstrap, {
    this.maxRequestsWithoutProgress = 3,
    this.playbackPositionMs,
    this.onResponse,
    FutureOr<void> Function(int delayMillis)? requestRetryDelay,
    this.initialPlayerTimeMs = 0,
    InnerTubeLogger? logger,
    this.tokenSupplier,
  })  : requestRetryDelay =
            requestRetryDelay ?? SabrMediaStream.defaultRetryDelay,
        _delegate = SabrMediaStream(
          httpClient: httpClient,
          bootstrap: bootstrap,
          mediaType: SabrMediaType.VIDEO,
          tokenSupplier: tokenSupplier,
          maxRequestsWithoutProgress: maxRequestsWithoutProgress,
          playbackPositionMs: playbackPositionMs,
          onResponse: onResponse,
          requestRetryDelay: requestRetryDelay,
          initialPlayerTimeMs: initialPlayerTimeMs,
          logger: logger,
        );

  final ZoozyHttpClient httpClient;
  final SabrBootstrap bootstrap;
  final int maxRequestsWithoutProgress;
  final int Function()? playbackPositionMs;
  final void Function(SabrResponseDiagnostics diagnostics)? onResponse;
  final FutureOr<void> Function(int delayMillis) requestRetryDelay;
  final int initialPlayerTimeMs;
  final Future<Uint8List?> Function()? tokenSupplier;

  final SabrMediaStream _delegate;

  Stream<Uint8List> bytes() => chunks().map((it) => it.data);

  /// Emits one complete segment per chunk. With [partialSegments] a
  /// segment arrives in consecutive pieces as it downloads, so a player
  /// can start on its first frames. The last piece has
  /// [SabrChunk.isSegmentEnd] set. A retried request does not repeat
  /// bytes.
  Stream<SabrChunk> chunks([bool partialSegments = false]) =>
      _delegate.chunks(partialSegments);
}

class SabrMediaStream {
  SabrMediaStream({
    required this.httpClient,
    required this.bootstrap,
    required this.mediaType,
    required this.maxRequestsWithoutProgress,
    this.playbackPositionMs,
    this.onResponse,
    FutureOr<void> Function(int delayMillis)? requestRetryDelay,
    required this.initialPlayerTimeMs,
    InnerTubeLogger? logger,
    this.tokenSupplier,
  })  : requestRetryDelay = requestRetryDelay ?? defaultRetryDelay,
        logger = logger ?? innerTubeLoggerNone;

  static Future<void> defaultRetryDelay(int delayMillis) =>
      Future<void>.delayed(Duration(milliseconds: delayMillis));

  final ZoozyHttpClient httpClient;
  final SabrBootstrap bootstrap;
  final SabrMediaType mediaType;
  final int maxRequestsWithoutProgress;
  final int Function()? playbackPositionMs;
  final void Function(SabrResponseDiagnostics diagnostics)? onResponse;
  final FutureOr<void> Function(int delayMillis) requestRetryDelay;
  final int initialPlayerTimeMs;
  final InnerTubeLogger logger;
  final Future<Uint8List?> Function()? tokenSupplier;

  late final SabrFormatId selectedFormat = mediaType == SabrMediaType.AUDIO
      ? bootstrap.audioFormat
      : (bootstrap.selectedVideoAsset ?? bootstrap.discardVideoFormat);
  late final String mediaLabel = mediaType.name.toLowerCase();
  late final String tag =
      mediaType == SabrMediaType.AUDIO ? 'SabrAudioStream' : 'SabrVideoStream';
  late final int? expectedContentLengthBytes = mediaType == SabrMediaType.AUDIO
      ? bootstrap.contentLengthBytes
      : bootstrap.selectedVideoContentLengthBytes;

  Stream<SabrChunk> chunks(bool partialSegments) {
    final session = _StreamSession(this, partialSegments);
    late StreamController<SabrChunk> controller;
    controller = StreamController<SabrChunk>(
      onListen: () {
        session.run(controller).then(
          (_) => controller.close(),
          onError: (Object error, StackTrace stackTrace) {
            // channelFlow.catch { error -> … }
            if (error is ZoozyCancellationException) {
              controller.addError(error, stackTrace);
              controller.close();
              return;
            }
            onResponse?.call(SabrResponseDiagnostics(
              requestNumber: session.requestNumber,
              requestPlayerTimeMs: session.lastRequestPlayerTimeMs,
              observedPlaybackPositionMs: session.lastObservedPlaybackPositionMs,
              bufferedRanges: const [],
              receivedSequences: const [],
              receivedStartRanges: const [],
              receivedContentLengths: const [],
              initializationReceived: false,
              playbackCookieSize: 0,
              contextTypes: const {},
              activeContextTypes: const {},
              targetAudioReadaheadMs: 0,
              minAudioReadaheadMs: 0,
              maxTimeSinceLastRequestMs: 0,
              backoffTimeMs: 0,
              responseBytes: session.lastResponseBytes,
              httpStatus: session.lastResponseStatus,
              contentType: session.lastResponseContentType,
              failureCategory: findSabrProtocolException(error)?.kind.name ??
                  error.runtimeType.toString(),
              failureMessage: 'SABR stream failed',
            ));
            final details = <String, String>{
              ..._bootstrapLogDetails(bootstrap, selectedFormat, mediaType),
            };
            details['failureType'] = error.runtimeType.toString();
            final failure = findSabrProtocolException(error);
            if (failure != null) {
              details['sabrKind'] = failure.kind.name;
              if (failure.httpStatusCode != null) {
                details['httpStatus'] = failure.httpStatusCode.toString();
              }
            }
            logE(
              logger,
              tag,
              'SABR $mediaLabel stream failed',
              mediaId: bootstrap.videoId,
              details: details,
            );
            // The type alone: transport messages can contain signed media
            // URLs.
            final wrapped = error is SabrProtocolException
                ? error
                : SabrProtocolException(
                    'SABR transport failed: ${error.runtimeType}');
            controller.addError(wrapped, stackTrace);
            controller.close();
          },
        );
      },
    );
    return controller.stream;
  }

  int heartbeatDeadline(
    int requestStartedMs,
    int maxTimeSinceLastRequestMs,
  ) {
    var intervalMs = maxTimeSinceLastRequestMs;
    if (intervalMs <= 0 || intervalMs > MAX_HEARTBEAT_INTERVAL_MS) {
      intervalMs = intervalMs > MAX_HEARTBEAT_INTERVAL_MS
          ? MAX_HEARTBEAT_INTERVAL_MS
          : DEFAULT_HEARTBEAT_INTERVAL_MS;
    }
    return requestStartedMs + intervalMs;
  }

  int remainingWaitMs(int deadlineMs) {
    final remaining = deadlineMs - monotonicMillis();
    return remaining > 0 ? remaining : 0;
  }

  Future<void> awaitPlaybackProgress(
    int previousPositionMs,
    int deadlineMs,
  ) async {
    while (true) {
      final poller = playbackPositionMs;
      int? currentPosition;
      if (poller != null) {
        final raw = poller();
        currentPosition = raw < 0 ? 0 : raw;
      }
      if (currentPosition != previousPositionMs) return;
      final remaining = remainingWaitMs(deadlineMs);
      if (remaining == 0) return;
      final wait = PLAYBACK_POLL_INTERVAL_MS < remaining
          ? PLAYBACK_POLL_INTERVAL_MS
          : remaining;
      await Future<void>.delayed(Duration(milliseconds: wait));
    }
  }

  Future<void> awaitReadaheadCapacity({
    required int downloadedPositionMs,
    required int targetAudioReadaheadMs,
    required int deadlineMs,
  }) async {
    while (true) {
      final poller = playbackPositionMs;
      if (poller == null) return;
      final raw = poller();
      final playbackPosition = raw < 0 ? 0 : raw;
      final excessMs =
          downloadedPositionMs - playbackPosition - targetAudioReadaheadMs;
      if (excessMs <= 0) return;
      final remaining = remainingWaitMs(deadlineMs);
      if (remaining == 0) return;
      var pollMs = excessMs < PLAYBACK_POLL_INTERVAL_MS
          ? PLAYBACK_POLL_INTERVAL_MS
          : excessMs;
      if (pollMs > MAX_READAHEAD_POLL_INTERVAL_MS) {
        pollMs = MAX_READAHEAD_POLL_INTERVAL_MS;
      }
      final wait = pollMs < remaining ? pollMs : remaining;
      await Future<void>.delayed(Duration(milliseconds: wait));
    }
  }

  void validateCompleteStream({
    required SabrFormatInitialization? initialization,
    required bool initSegmentEmitted,
    required int? lastSequenceNumber,
    required int downloadedDurationMs,
    required int emittedBytes,
  }) {
    if (!initSegmentEmitted) {
      throw SabrProtocolException(
          'SABR stream has no initialization segment');
    }
    final finalSequenceNumber = lastSequenceNumber ??
        (throw SabrProtocolException(
            'SABR stream has no media segments'));
    final expected = initialization?.endSegmentNumber;
    if (expected != null && finalSequenceNumber != expected) {
      throw SabrProtocolException(
          'Incomplete SABR stream: last segment is $finalSequenceNumber, '
          'expected $expected');
    }
    final expectedMs = expectedDurationMs(initialization);
    final toleranceMs = MIN_DURATION_TOLERANCE_MS > expectedMs ~/ 100
        ? MIN_DURATION_TOLERANCE_MS
        : expectedMs ~/ 100;
    final durationDifference = downloadedDurationMs >= expectedMs
        ? downloadedDurationMs - expectedMs
        : expectedMs - downloadedDurationMs;
    if (durationDifference > toleranceMs) {
      throw SabrProtocolException(
          'Incomplete SABR stream duration: downloaded '
          '${downloadedDurationMs}ms, expected ${expectedMs}ms');
    }
    if (initialPlayerTimeMs == 0) {
      final expectedBytes = expectedContentLengthBytes;
      if (expectedBytes != null && expectedBytes > 0 && emittedBytes != expectedBytes) {
        throw SabrProtocolException(
            'Incomplete SABR stream bytes: emitted $emittedBytes, '
            'expected $expectedBytes');
      }
    }
  }

  int expectedDurationMs(SabrFormatInitialization? initialization) =>
      (initialization?.durationMs != null && initialization!.durationMs! > 0)
          ? initialization.durationMs!
          : bootstrap.durationMs;

  String withRequestNumber(
    String url,
    int requestNumber,
  ) {
    final hashIndex = url.indexOf('#');
    final fragmentStart = hashIndex >= 0 ? hashIndex : url.length;
    final queryStart = url.indexOf('?');
    if (queryStart < 0 || queryStart >= fragmentStart) {
      return url.substring(0, fragmentStart) +
          '?rn=$requestNumber' +
          url.substring(fragmentStart);
    }
    var foundStart = -1;
    var foundEnd = -1;
    var cursor = queryStart + 1;
    while (cursor < fragmentStart) {
      final ampIndex = url.indexOf('&', cursor);
      final amp = (ampIndex < 0 || ampIndex > fragmentStart)
          ? fragmentStart
          : ampIndex;
      final isRn =
          (amp - cursor == 2 &&
              url[cursor] == 'r' &&
              url[cursor + 1] == 'n') ||
              (amp - cursor >= 3 &&
                  url[cursor] == 'r' &&
                  url[cursor + 1] == 'n' &&
                  url[cursor + 2] == '=');
      if (isRn) {
        if (foundStart >= 0) {
          return _replaceRnParameter(url, requestNumber);
        }
        foundStart = cursor;
        foundEnd = amp;
      }
      cursor = amp + 1;
    }
    if (foundStart >= 0) {
      return url.substring(0, foundStart) +
          'rn=$requestNumber' +
          url.substring(foundEnd);
    }
    final previous = fragmentStart > 0 ? url.codeUnitAt(fragmentStart - 1) : -1;
    final separator = (previous == 0x3F /* ? */ || previous == 0x26 /* & */)
        ? ''
        : '&';
    return url.substring(0, fragmentStart) +
        separator +
        'rn=$requestNumber' +
        url.substring(fragmentStart);
  }

  String _replaceRnParameter(String url, int requestNumber) {
    final uri = Uri.parse(url);
    final pairs =
        uri.query.isEmpty ? <String>[] : uri.query.split('&');
    final rebuilt = <String>[];
    var replaced = false;
    for (final pair in pairs) {
      if (pair == 'rn' || pair.startsWith('rn=')) {
        rebuilt.add('rn=$requestNumber');
        replaced = true;
      } else {
        rebuilt.add(pair);
      }
    }
    if (!replaced) rebuilt.add('rn=$requestNumber');
    return uri.replace(query: rebuilt.join('&')).toString();
  }

  void logResponse(SabrResponseDiagnostics diagnostics) {
    if (identical(logger, innerTubeLoggerNone)) return;
    final notable =
        (diagnostics.protectionStatus ?? 0) >= PROTECTION_ATTESTATION_PENDING ||
            diagnostics.selectedSegmentCount == 0 ||
            diagnostics.transientRetryCount > 0 ||
            diagnostics.noProgressRequestCount > 0 ||
            diagnostics.backoffTimeMs > 0;
    final buffer = StringBuffer()
      ..write('SABR UMP request #${diagnostics.requestNumber}')
      ..write(': playerTime=${diagnostics.requestPlayerTimeMs}ms')
      ..write(', segments=${diagnostics.selectedSegmentCount}')
      ..write(' (total ${diagnostics.cumulativeSegmentCount})')
      ..write(', mediaBytes=${diagnostics.selectedMediaBytes}')
      ..write(', responseBytes=${diagnostics.responseBytes}');
    if (diagnostics.receivedSequences.isNotEmpty) {
      buffer.write(', sequences=${diagnostics.receivedSequences.join(', ')}');
    }
    if (diagnostics.protectionStatus != null) {
      buffer.write(', protection=${diagnostics.protectionStatus}');
    }
    if (diagnostics.backoffTimeMs > 0) {
      buffer.write(', backoff=${diagnostics.backoffTimeMs}ms');
    }
    if (diagnostics.noProgressRequestCount > 0) {
      buffer.write(', noProgressRequests=${diagnostics.noProgressRequestCount}');
    }
    final message = buffer.toString();
    if (notable) {
      logW(logger, tag, message,
          details: _diagnosticsLogDetails(diagnostics));
    } else {
      logD(logger, tag, message,
          details: _diagnosticsLogDetails(diagnostics));
    }
  }

  static const String CONTENT_TYPE_PROTOBUF = 'application/x-protobuf';
  static const String CONTENT_TYPE_UMP = 'application/vnd.yt-ump';
  static const int KEEP_EXISTING = 2;
  static const int PROTECTION_ATTESTATION_ACCEPTED = 1;
  static const int PROTECTION_ATTESTATION_PENDING = 2;
  static const int PROTECTION_ATTESTATION_REQUIRED = 3;
  static const int MAX_OMITTED_PROTECTION_PENDING = 5;

  // Leave room before networks that enforce attestation around 90 to 100
  // seconds of media.
  static const int LATE_TOKEN_MEDIA_LIMIT_MS = 80000;
  static const int LATE_TOKEN_TIMEOUT_MS = 30000;
  static const int MAX_PO_TOKEN_BYTES = 16 * 1024;
  static const int MAX_REQUEST_COUNT = 10000;
  static const int MAX_BACKOFF_MS = 30000;
  static const int MAX_RESPONSE_MEDIA_BYTES = 64 * 1024 * 1024;
  static const int MAX_HEADER_DIAGNOSTICS = 128;
  static const int MAX_PENDING_SEGMENTS = 1024;
  static const int MAX_CONTEXT_COUNT = 64;
  static const int MAX_CONTEXT_VALUE_BYTES = 64 * 1024;
  static const int MAX_CONTEXT_BYTES = 256 * 1024;
  static const int MAX_PLAYBACK_COOKIE_BYTES = 64 * 1024;

  // Tick-to-millisecond rounding can shift the opening boundary by one
  // millisecond.
  static const int START_TIME_TOLERANCE_MS = 1;

  static const int TRACK_END_DRAIN_MS = 100;

  // Bounds startup reordering for an opening segment that does not start
  // right after initialization.
  static const int OPENING_REORDER_WAIT_MS = 250;
  static const int MIN_DURATION_TOLERANCE_MS = 2000;
  static const int STARVATION_TOLERANCE_MS = 2000;
  static const int PLAYBACK_POLL_INTERVAL_MS = 250;
  static const int MAX_READAHEAD_POLL_INTERVAL_MS = 1000;
  static const int DEFAULT_HEARTBEAT_INTERVAL_MS = 60000;
  static const int MAX_HEARTBEAT_INTERVAL_MS = 60000;
  static const int MAX_TRANSIENT_RETRIES = 5;
  static const int MAX_CONSECUTIVE_REDIRECTS = 5;
  static const int RETRY_BASE_DELAY_MS = 250;
  static const int RETRY_MAX_DELAY_MS = 5000;
  static const Set<int> TRANSIENT_HTTP_STATUSES = {
    408,
    425,
    429,
    500,
    502,
    503,
    504,
  };
}

extension on SabrBootstrap {
  SabrFormatId? get selectedVideoAsset => selectedVideoFormat;
}

class _StreamSession {
  _StreamSession(this._stream, this.partialSegments) {
    lastRequestPlayerTimeMs = _stream.initialPlayerTimeMs;
    poToken = _stream.bootstrap.poToken;
    final maxInitial = _stream.bootstrap.durationMs - 1 >= 0
        ? _stream.bootstrap.durationMs - 1
        : 0;
    clampedInitialPlayerTimeMs = _clamp(_stream.initialPlayerTimeMs, 0, maxInitial);
    playerTimeMs = clampedInitialPlayerTimeMs;
  }

  final SabrMediaStream _stream;
  final bool partialSegments;

  int requestNumber = 0;
  int? lastResponseStatus;
  String? lastResponseContentType;
  int lastResponseBytes = 0;
  int lastRequestPlayerTimeMs = 0;
  int? lastObservedPlaybackPositionMs;

  Uint8List? poToken;
  bool retryWithToken = false;
  late String streamingUrl;
  int clampedInitialPlayerTimeMs = 0;
  int playerTimeMs = 0;
  bool initialized = false;
  SabrFormatInitialization? initialization;
  bool initSegmentEmitted = false;
  int initializationEnd = 0;

  /// The segment whose first [partialBytesSent] bytes were delivered. It
  /// survives a retried request.
  SabrMediaHeader? partialHeader;
  int partialBytesSent = 0;
  Uint8List? playbackCookie;
  int targetAudioReadaheadMs = 0;
  int maxTimeSinceLastRequestMs = 0;
  int lastRequestStartedMs = monotonicMillis();
  int minAudioReadaheadMs = 0;
  List<SabrBufferedRange> bufferedRanges = const [];
  SabrMediaHeader? firstBufferedSegment;
  int backoffTimeMs = 0;
  int requestsWithoutProgress = 0;
  bool ended = false;
  int? firstSequenceNumber;
  int? lastSequenceNumber;
  bool seekStartEstablished = false;
  int consecutiveTransientFailures = 0;
  int transientRetryCount = 0;
  int consecutiveRedirects = 0;
  int cumulativeMediaBytes = 0;
  int cumulativeStreamBytes = 0;
  int cumulativeSegmentCount = 0;
  bool protectionPending = false;
  int protectionRetryCount = 0;
  int? protectionRetryLimit;
  bool omittedAllowancePending = false;
  int omittedProtectionPendingCount = 0;
  final Map<int, SabrContext> contexts = {};
  final Set<int> activeContextTypes = {};
  int retainedContextBytes = 0;
  final ProtoWriter requestWriter = ProtoWriter();
  final Uint8List readBuffer = Uint8List(64 * 1024);
  final Queue<SabrEvent> chunkEvents = Queue<SabrEvent>();

  late final SabrUmpProcessor processor = SabrUmpProcessor(
    shouldCollectMedia: (header) =>
        matchesSabrFormatId(header.formatId, _stream.selectedFormat) &&
        (header.videoId == null || header.videoId == _stream.bootstrap.videoId),
    shouldDiscardMedia: (header) =>
        !header.isInitSegment && isAlreadyEmitted(header.sequenceNumber),
    maxResponseMediaBytes: SabrMediaStream.MAX_RESPONSE_MEDIA_BYTES,
  );

  static int _clamp(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  bool hasReachedFinalSequence() {
    final end = initialization?.endSegmentNumber;
    if (end == null) return false;
    final last = lastSequenceNumber;
    return last != null && last >= end;
  }

  bool isAlreadyEmitted(int sequenceNumber) {
    if (seekStartEstablished) {
      final first = firstSequenceNumber;
      if (first != null && sequenceNumber < first) return true;
    }
    final last = lastSequenceNumber;
    if (last == null) return false;
    return sequenceNumber >= firstSequenceNumber! && sequenceNumber <= last;
  }

  Future<void> run(StreamController<SabrChunk> scope) async {
    streamingUrl = requireAllowedSabrUrl(_stream.bootstrap.serverAbrStreamingUrl);
    final supplier = _stream.tokenSupplier;
    Completer<Uint8List?>? pendingToken;
    if (supplier != null && _stream.bootstrap.poToken == null) {
      final completer = Completer<Uint8List?>();
      pendingToken = completer;
      unawaited(() async {
        try {
          final value = await withTimeoutOrNull<Uint8List?>(
            Duration(milliseconds: SabrMediaStream.LATE_TOKEN_TIMEOUT_MS),
            () async {
              final supplied = await supplier();
              if (supplied != null &&
                  supplied.isNotEmpty &&
                  supplied.length <= SabrMediaStream.MAX_PO_TOKEN_BYTES) {
                return supplied;
              }
              return null;
            },
          );
          if (!completer.isCompleted) completer.complete(value);
        } catch (_) {
          if (!completer.isCompleted) completer.complete(null);
        }
      }());
    }
    logI(
      _stream.logger,
      _stream.tag,
      'Opened SABR ${_stream.mediaLabel} stream '
          'itag=${_stream.selectedFormat.itag}'
          ', duration=${_stream.bootstrap.durationMs}ms'
          ', poToken=${_stream.bootstrap.poToken == null ? "missing" : "present"}'
          ', clientVersion=${_stream.bootstrap.clientVersion}.',
      mediaId: _stream.bootstrap.videoId,
      details:
          _bootstrapLogDetails(_stream.bootstrap, _stream.selectedFormat, _stream.mediaType),
    );
    // withRedirectsDisabled { … }: the Ktor version subscribes a redirect
    // monitor that throws for SABR-attributed requests; the foundation's
    // noRedirects() view gives the same guarantee without taking ownership.
    final client = _stream.httpClient.noRedirects();
    while (retryWithToken ||
        (!ended &&
            !hasReachedFinalSequence() &&
            (initialization?.endSegmentNumber != null ||
                playerTimeMs < _stream.expectedDurationMs(initialization)))) {
      retryWithToken = false;
      if (poToken == null &&
          pendingToken != null &&
          (pendingToken.isCompleted ||
              (requestNumber > 0 &&
                  playerTimeMs - clampedInitialPlayerTimeMs >=
                      SabrMediaStream.LATE_TOKEN_MEDIA_LIMIT_MS))) {
        poToken = await pendingToken.future;
      }
      if (requestNumber >= SabrMediaStream.MAX_REQUEST_COUNT) {
        throw SabrProtocolException(
            'SABR exceeded ${SabrMediaStream.MAX_REQUEST_COUNT} requests');
      }
      if (_stream.playbackPositionMs != null &&
          targetAudioReadaheadMs > 0 &&
          playerTimeMs > 0) {
        await _stream.awaitReadaheadCapacity(
          downloadedPositionMs: playerTimeMs,
          targetAudioReadaheadMs: targetAudioReadaheadMs,
          deadlineMs: _stream.heartbeatDeadline(
              lastRequestStartedMs, maxTimeSinceLastRequestMs),
        );
      }
      if (backoffTimeMs > 0) {
        final backoff = backoffTimeMs > SabrMediaStream.MAX_BACKOFF_MS
            ? SabrMediaStream.MAX_BACKOFF_MS
            : backoffTimeMs;
        backoffTimeMs = 0;
        final remaining = _stream.remainingWaitMs(_stream.heartbeatDeadline(
            lastRequestStartedMs, maxTimeSinceLastRequestMs));
        final wait = maxTimeSinceLastRequestMs > 0
            ? (backoff < remaining ? backoff : remaining)
            : backoff;
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      if (await executeNextRequest(client, scope, pendingToken)) continue;
    }

    if (protectionPending) {
      throw SabrProtocolException('SABR stream protection remains pending',
          kind: SabrFailureKind.ATTESTATION_REQUIRED);
    }
    // Without a declared last segment, a track can end while the next
    // segment is still arriving.
    final endedInsideSegment = partialHeader;
    if (endedInsideSegment != null) {
      throw SabrProtocolException(
          'SABR stream ended inside segment ${endedInsideSegment.sequenceNumber}');
    }
    _stream.validateCompleteStream(
      initialization: initialization,
      initSegmentEmitted: initSegmentEmitted,
      lastSequenceNumber: lastSequenceNumber,
      downloadedDurationMs: playerTimeMs,
      emittedBytes: cumulativeStreamBytes,
    );
    logI(
      _stream.logger,
      _stream.tag,
      'SABR ${_stream.mediaLabel} stream finished after $requestNumber UMP '
          'requests, $cumulativeSegmentCount segments, $cumulativeMediaBytes '
          'bytes.',
      mediaId: _stream.bootstrap.videoId,
      details: <String, String>{
        'requestCount': requestNumber.toString(),
        'segments': cumulativeSegmentCount.toString(),
        'mediaBytes': cumulativeMediaBytes.toString(),
        'transientRetries': transientRetryCount.toString(),
        'protectionRetries': protectionRetryCount.toString(),
      }..addAll(_bootstrapLogDetails(
          _stream.bootstrap, _stream.selectedFormat, _stream.mediaType)),
    );
    // pendingToken?.cancel(): Dart futures cannot be cancelled; the
    // supplier's timeout bounds it.
  }

  Future<bool> executeNextRequest(
    ZoozyHttpClient client,
    StreamController<SabrChunk> scope,
    Completer<Uint8List?>? pendingToken,
  ) async {
    final currentRequestNumber = requestNumber;
    final poller = _stream.playbackPositionMs;
    final int? observedPlaybackPositionMs;
    if (poller != null) {
      final raw = poller();
      observedPlaybackPositionMs = raw < 0 ? 0 : raw;
    } else {
      observedPlaybackPositionMs = null;
    }
    final requestPlayerTimeMs = playerTimeMs;
    lastRequestPlayerTimeMs = requestPlayerTimeMs;
    lastObservedPlaybackPositionMs = observedPlaybackPositionMs;
    if (poToken == null && pendingToken != null && pendingToken.isCompleted) {
      poToken = await pendingToken.future;
    }
    final request = SabrProtoCodec.encodeRequest(
      _stream.bootstrap,
      requestPlayerTimeMs,
      initialized,
      bufferedRanges,
      playbackCookie,
      contexts.values,
      activeContextTypes: activeContextTypes,
      mediaType: _stream.mediaType,
      writer: requestWriter,
      poToken: poToken,
    );
    lastRequestStartedMs = monotonicMillis();
    var retryableTransportFailure = true;
    try {
      final headers = <String, String>{
        'Content-Type': SabrMediaStream.CONTENT_TYPE_PROTOBUF,
        'Accept': SabrMediaStream.CONTENT_TYPE_UMP,
        'Accept-Encoding': 'identity',
      };
      final userAgent = _stream.bootstrap.requestUserAgent;
      if (userAgent != null) headers['User-Agent'] = userAgent;
      final origin = _stream.bootstrap.requestOrigin;
      if (origin != null) {
        headers['Origin'] = origin;
        headers['Referer'] = '$origin/';
      }
      final response = await client.openStream(ZoozyHttpRequest(
        method: 'POST',
        url: Uri.parse(_stream.withRequestNumber(streamingUrl, requestNumber++)),
        headers: headers,
        body: request,
      ));
      retryableTransportFailure = false;
      return await handleResponse(
        response,
        scope,
        currentRequestNumber,
        requestPlayerTimeMs,
        observedPlaybackPositionMs,
        pendingToken,
        () {
          retryableTransportFailure = true;
        },
      );
    } on ZoozyCancellationException {
      rethrow;
    } catch (error) {
      return handleTransportException(error, retryableTransportFailure);
    }
  }

  Future<bool> handleTransportException(
    Object error,
    bool retryableTransportFailure,
  ) async {
    if (!retryableTransportFailure ||
        error is! ZoozyIOException ||
        ended ||
        hasReachedFinalSequence() ||
        (initialization?.endSegmentNumber == null &&
            playerTimeMs >= _stream.expectedDurationMs(initialization)) ||
        consecutiveTransientFailures >= SabrMediaStream.MAX_TRANSIENT_RETRIES) {
      throw error;
    }
    consecutiveTransientFailures++;
    transientRetryCount++;
    logW(
      _stream.logger,
      _stream.tag,
      'SABR transport error (${error.runtimeType}) is transient; '
      'retry $consecutiveTransientFailures/${SabrMediaStream.MAX_TRANSIENT_RETRIES}.',
      mediaId: _stream.bootstrap.videoId,
      details: <String, String>{
        'exceptionType': error.runtimeType.toString(),
        'transientRetry':
            '$consecutiveTransientFailures/${SabrMediaStream.MAX_TRANSIENT_RETRIES}',
      }..addAll(_bootstrapLogDetails(
          _stream.bootstrap, _stream.selectedFormat, _stream.mediaType)),
    );
    final shift = SabrMediaStream.RETRY_BASE_DELAY_MS <<
        (consecutiveTransientFailures - 1);
    final delay = shift > SabrMediaStream.RETRY_MAX_DELAY_MS
        ? SabrMediaStream.RETRY_MAX_DELAY_MS
        : shift;
    await _stream.requestRetryDelay(delay);
    return true;
  }

  Future<bool> handleResponse(
    ZoozyStreamingResponse response,
    StreamController<SabrChunk> scope,
    int currentRequestNumber,
    int requestPlayerTimeMs,
    int? observedPlaybackPositionMs,
    Completer<Uint8List?>? pendingToken,
    void Function() markRetryableTransportFailure,
  ) async {
    lastResponseStatus = response.statusCode;
    lastResponseContentType = response.header('content-type');
    lastResponseBytes = 0;
    final channel = response.channel;
    final statusCode = response.statusCode;
    if (!(statusCode >= 200 && statusCode < 300)) {
      await channel.cancel(null);
      return handleHttpFailure(response);
    }
    final responseContentType = response.header('content-type') ?? '';
    if (!responseContentType.startsWith(SabrMediaStream.CONTENT_TYPE_UMP)) {
      await channel.cancel(null);
      throw SabrProtocolException('Unexpected SABR content type');
    }

    processor.resetForNextResponse();
    final state = _ResponseState(requestPlayerTimeMs);
    final bodyFailure = await readResponseBody(channel, scope, state);
    if (bodyFailure == null) {
      consecutiveTransientFailures = 0;
      if (!state.responseRedirected) consecutiveRedirects = 0;
    }
    recordEmittedSegments(state);
    updateProtectionState(state);
    emitResponseDiagnostics(
      statusCode,
      currentRequestNumber,
      requestPlayerTimeMs,
      observedPlaybackPositionMs,
      state,
    );

    if (poToken == null && pendingToken != null) {
      final protectionWouldStop = isProtectionStopping(state);
      final noProgressRetry =
          state.newSegmentCount == 0 && !ended && !state.responseRedirected;
      final shouldRetry = protectionWouldStop || noProgressRetry;
      if (pendingToken.isCompleted || shouldRetry) {
        final supplied = await pendingToken.future;
        if (supplied != null) {
          poToken = supplied;
          protectionRetryCount = 0;
          protectionRetryLimit = null;
          omittedProtectionPendingCount = 0;
          if (shouldRetry) {
            ended = false;
            retryWithToken = true;
            return true;
          }
        }
      }
    }

    validateProtectionAfterResponse(state);
    final failure = bodyFailure;
    if (failure != null) {
      markRetryableTransportFailure();
      throw failure;
    }
    if (state.newSegmentCount == 0 && !ended) {
      await handleNoProgressResponse(state);
    }
    return false;
  }

  Future<bool> handleHttpFailure(ZoozyStreamingResponse response) async {
    final contentType = response.header('content-type');
    final contentLength = response.header('content-length');
    final allow = response.header('allow');
    final server = response.header('server');
    final responseDetails = [
      if (contentType != null) 'type=$contentType',
      if (contentLength != null) 'length=$contentLength',
      if (allow != null) 'allow=$allow',
      if (server != null) 'server=$server',
    ].join(', ');
    final statusCode = response.statusCode;
    if (SabrMediaStream.TRANSIENT_HTTP_STATUSES.contains(statusCode) &&
        consecutiveTransientFailures < SabrMediaStream.MAX_TRANSIENT_RETRIES) {
      consecutiveTransientFailures++;
      transientRetryCount++;
      logW(
        _stream.logger,
        _stream.tag,
        'SABR HTTP $statusCode is transient; '
            'retry $consecutiveTransientFailures/${SabrMediaStream.MAX_TRANSIENT_RETRIES}.',
        mediaId: _stream.bootstrap.videoId,
        details: <String, String>{
          'http': statusCode.toString(),
          'transientRetry':
              '$consecutiveTransientFailures/${SabrMediaStream.MAX_TRANSIENT_RETRIES}',
          if (responseDetails.isNotEmpty) 'responseHeaders': responseDetails,
        }..addAll(_bootstrapLogDetails(
            _stream.bootstrap, _stream.selectedFormat, _stream.mediaType)),
      );
      final retryAfter = response.header('retry-after');
      final retryAfterMs = retryAfter != null &&
              int.tryParse(retryAfter) != null
          ? int.parse(retryAfter) * 1000
          : null;
      final int retryDelayMs;
      if (retryAfterMs != null) {
        if (retryAfterMs < SabrMediaStream.RETRY_BASE_DELAY_MS) {
          retryDelayMs = SabrMediaStream.RETRY_BASE_DELAY_MS;
        } else if (retryAfterMs > SabrMediaStream.RETRY_MAX_DELAY_MS) {
          retryDelayMs = SabrMediaStream.RETRY_MAX_DELAY_MS;
        } else {
          retryDelayMs = retryAfterMs;
        }
      } else {
        final shift = SabrMediaStream.RETRY_BASE_DELAY_MS <<
            (consecutiveTransientFailures - 1);
        retryDelayMs = shift > SabrMediaStream.RETRY_MAX_DELAY_MS
            ? SabrMediaStream.RETRY_MAX_DELAY_MS
            : shift;
      }
      await _stream.requestRetryDelay(retryDelayMs);
      return true;
    }
    throw SabrProtocolException(
        'SABR request failed with HTTP $statusCode'
        '${responseDetails.isNotEmpty ? ' ($responseDetails)' : ''}',
        httpStatusCode: statusCode);
  }

  Future<Object?> readResponseBody(
    ZoozyByteChannel channel,
    StreamController<SabrChunk> scope,
    _ResponseState state,
  ) async {
    var drainTimedOut = false;
    try {
      while (!state.terminalProtection) {
        // Only time spent waiting on the network counts; emitting can block
        // on player readahead.
        final readStart = monotonicMillis();
        int count;
        if (ended ||
            (state.newSegmentCount > 0 && hasReachedFinalSequence())) {
          state.trackEndDeadlineMs ??=
              readStart + SabrMediaStream.TRACK_END_DRAIN_MS;
          final timeLeft =
              state.trackEndDeadlineMs! - monotonicMillis();
          final timed = await withTimeoutOrNull<int>(
            Duration(milliseconds: timeLeft < 0 ? 0 : timeLeft),
            () => channel.readInto(readBuffer, 0, readBuffer.length),
          );
          if (timed == null) {
            drainTimedOut = true;
            break;
          }
          count = timed;
          state.networkReadMs += monotonicMillis() - readStart;
        } else if (hasPendingOpening(state)) {
          state.openingDeadlineMs ??=
              readStart + SabrMediaStream.OPENING_REORDER_WAIT_MS;
          final timeLeft = state.openingDeadlineMs! - monotonicMillis();
          final timed = await withTimeoutOrNull<int>(
            Duration(milliseconds: timeLeft < 0 ? 0 : timeLeft),
            () => channel.readInto(readBuffer, 0, readBuffer.length),
          );
          state.networkReadMs += monotonicMillis() - readStart;
          if (timed == null) {
            await emitReadyMediaSegments(scope, state,
                establishFromMinimum: true);
            continue;
          }
          count = timed;
        } else {
          count = await channel.readInto(readBuffer, 0, readBuffer.length);
          state.networkReadMs += monotonicMillis() - readStart;
        }
        if (count == 0) break;
        state.responseBytes += count;
        lastResponseBytes = state.responseBytes;
        try {
          processor.feedInto(readBuffer, count, chunkEvents.add);
          while (chunkEvents.isNotEmpty) {
            await processEvent(chunkEvents.removeFirst(), scope, state);
            if (state.terminalProtection) break;
          }
          if (partialSegments && !state.terminalProtection) {
            await emitPartialSegment(scope, state);
          }
        } finally {
          chunkEvents.clear();
        }
      }
      if (state.terminalProtection || ended || drainTimedOut) {
        await channel.cancel(null);
      }
      if (!state.terminalProtection) {
        if (!drainTimedOut) processor.finish();
        await emitReadyMediaSegments(scope, state, establishFromMinimum: true);
      }
      if (!state.terminalProtection && state.pendingMediaBySequence.isNotEmpty) {
        var minimum = state.pendingMediaBySequence.keys.first;
        for (final key in state.pendingMediaBySequence.keys) {
          if (key < minimum) minimum = key;
        }
        throw SabrProtocolException(
            'SABR segment sequence gap: expected ${lastSequenceNumber! + 1}, '
            'received $minimum');
      }
      return null;
    } on ZoozyCancellationException catch (cancelled) {
      await channel.cancel(cancelled);
      // Ktor can cancel only the response when its body reader fails; the
      // Dart port has no wrapped cancellation to unwrap here.
      rethrow;
    } catch (error) {
      await channel.cancel(error);
      if (error is! ZoozyIOException) rethrow;
      return error;
    }
  }

  Future<void> processEvent(
    SabrEvent event,
    StreamController<SabrChunk> scope,
    _ResponseState state,
  ) async {
    if (event is SabrEventMediaHeader) {
      if (!event.header.isInitSegment &&
          matchesSabrFormatId(event.header.formatId, _stream.selectedFormat) &&
          (event.header.videoId == null ||
              event.header.videoId == _stream.bootstrap.videoId)) {
        if (state.selectedHeaderSequences.length <
            SabrMediaStream.MAX_HEADER_DIAGNOSTICS) {
          state.selectedHeaderSequences.add(event.header.sequenceNumber);
          state.selectedHeaderStartRanges.add(event.header.startRange);
          state.selectedHeaderContentLengths.add(event.header.contentLength);
        }
      } else if (!event.header.isInitSegment) {
        state.unselectedHeaderCount++;
      }
    } else if (event is SabrEventSegment) {
      final segment = event.segment;
      if (segment.header.isInitSegment) {
        state.responseInitializationReceived = true;
        state.responseInitSegmentCount++;
        if (state.responseInitSegmentCount > 1) {
          throw SabrProtocolException(
              'SABR returned duplicate initialization segments');
        }
        if (!initSegmentEmitted) {
          scope.add(_segmentToChunk(segment));
          initSegmentEmitted = true;
          initializationEnd = segment.header.startRange + segment.data.length;
          cumulativeStreamBytes += segment.data.length;
          await emitAvailableMediaSegments(scope, state);
        }
      } else {
        final sequenceNumber = segment.header.sequenceNumber;
        if (!isAlreadyEmitted(sequenceNumber)) {
          if (state.pendingMediaBySequence.length >=
              SabrMediaStream.MAX_PENDING_SEGMENTS) {
            throw SabrProtocolException(
                'SABR pending segment count exceeded the memory limit');
          }
          if (state.pendingMediaBySequence
              .containsKey(sequenceNumber)) {
            throw SabrProtocolException(
                'SABR returned duplicate segment $sequenceNumber');
          }
          state.pendingMediaBySequence[sequenceNumber] = segment;
          if (initSegmentEmitted) {
            await emitAvailableMediaSegments(scope, state);
          }
        }
      }
    } else if (event is SabrEventFormatInitialized) {
      final value = event.initialization;
      if (value != null &&
          matchesSabrFormatId(value.formatId, _stream.selectedFormat)) {
        initialized = true;
        initialization = value;
      }
    } else if (event is SabrEventNextRequestPolicy) {
      targetAudioReadaheadMs = event.targetAudioReadaheadMs;
      maxTimeSinceLastRequestMs = event.maxTimeSinceLastRequestMs;
      backoffTimeMs = event.backoffTimeMs;
      minAudioReadaheadMs = event.minAudioReadaheadMs;
      if ((event.playbackCookie?.length ?? 0) >
          SabrMediaStream.MAX_PLAYBACK_COOKIE_BYTES) {
        throw SabrProtocolException(
            'SABR playback cookie exceeded the memory limit');
      }
      playbackCookie = event.playbackCookie;
    } else if (event is SabrEventRedirect) {
      final nextUrl = requireAllowedSabrUrl(event.url);
      if (nextUrl != streamingUrl) state.responseRedirected = true;
      streamingUrl = nextUrl;
    } else if (event is SabrEventContextUpdate) {
      final existing = contexts[event.context.type];
      if (event.context.writePolicy != SabrMediaStream.KEEP_EXISTING ||
          existing == null) {
        if (event.context.value.length >
            SabrMediaStream.MAX_CONTEXT_VALUE_BYTES) {
          throw SabrProtocolException(
              'SABR context value exceeded the memory limit');
        }
        if (existing == null &&
            contexts.length >= SabrMediaStream.MAX_CONTEXT_COUNT) {
          throw SabrProtocolException(
              'SABR context count exceeded the memory limit');
        }
        final updatedContextBytes = retainedContextBytes -
                (existing?.value.length ?? 0) +
                event.context.value.length;
        if (updatedContextBytes > SabrMediaStream.MAX_CONTEXT_BYTES) {
          throw SabrProtocolException(
              'SABR contexts exceeded the memory limit');
        }
        contexts[event.context.type] = event.context;
        retainedContextBytes = updatedContextBytes;
        if (event.context.sendByDefault) {
          activeContextTypes.add(event.context.type);
        }
      }
    } else if (event is SabrEventContextSendingPolicy) {
      if (event.start.length > SabrMediaStream.MAX_CONTEXT_COUNT ||
          event.stop.length > SabrMediaStream.MAX_CONTEXT_COUNT ||
          event.discard.length > SabrMediaStream.MAX_CONTEXT_COUNT) {
        throw SabrProtocolException(
            'SABR context policy exceeded the type limit');
      }
      activeContextTypes.addAll(event.start);
      activeContextTypes.removeAll(event.stop);
      for (final type in event.discard) {
        activeContextTypes.remove(type);
        final removed = contexts.remove(type);
        if (removed != null) {
          retainedContextBytes -= removed.value.length;
        }
      }
      if (activeContextTypes.length > SabrMediaStream.MAX_CONTEXT_COUNT) {
        throw SabrProtocolException(
            'SABR active context count exceeded the memory limit');
      }
    } else if (event is SabrEventStreamProtectionStatus) {
      state.responseProtectionStatus = event.status;
      state.responseProtectionMaxRetries =
          event.maxRetries >= 0 ? event.maxRetries : null;
      if (event.status >= SabrMediaStream.PROTECTION_ATTESTATION_REQUIRED) {
        state.terminalProtection = true;
      }
    } else if (event is SabrEventError) {
      throw SabrProtocolException(
          'SABR error ${event.type ?? ''} (${event.code})');
    } else if (event is SabrEventReloadPlayerResponse) {
      throw SabrProtocolException(
          'SABR requested a fresh player response',
          );
    } else if (event is SabrEventEndOfTrack) {
      ended = true;
    }
  }

  void recordEmittedSegments(_ResponseState state) {
    if (state.newSegmentCount <= 0) return;
    requestsWithoutProgress = 0;
    consecutiveRedirects = 0;
    if (firstBufferedSegment == null) {
      firstBufferedSegment = state.firstNewSegmentHeader;
    }
    final first = firstBufferedSegment!;
    final last = state.lastNewSegmentHeader!;
    final duration =
        (last.startMs + last.durationMs - first.startMs) > 0
            ? last.startMs + last.durationMs - first.startMs
            : 0;
    bufferedRanges = [
      SabrBufferedRange(
        formatId: _stream.selectedFormat,
        startTimeMs: first.startMs,
        durationMs: duration,
        startSegmentIndex: first.sequenceNumber,
        endSegmentIndex: last.sequenceNumber,
      ),
    ];
  }

  Future<void> emitPartialSegment(
    StreamController<SabrChunk> scope,
    _ResponseState state,
  ) async {
    if (!initSegmentEmitted) return;
    final finalSequence =
        initialization?.endSegmentNumber ?? 2147483647;
    final partial = processor.partialSegment((header) {
      // The stream ends after the final segment, so a later one would never
      // get its last piece.
      if (header.sequenceNumber <= finalSequence &&
          isNextSegment(header, state)) {
        return sentBytesOf(header);
      }
      return null;
    });
    if (partial == null) return;
    scope.add(_segmentToChunk(partial,
        offset: partialBytesSent, isSegmentEnd: false));
    partialHeader = partial.header;
    partialBytesSent += partial.data.length;
  }

  /// Whether the unfinished segment with this [header] is certain to be the
  /// one the stream emits next.
  bool isNextSegment(
    SabrMediaHeader header,
    _ResponseState state,
  ) {
    if (header.isInitSegment) return false;
    final partial = partialHeader;
    if (partial != null) return header.sequenceNumber == partial.sequenceNumber;
    final last = lastSequenceNumber;
    if (last != null) return header.sequenceNumber == last + 1;
    return state.requestPlayerTimeMs > 0
        ? coversSeek(header, state)
        : opensTrack(header);
  }

  /// Nothing can precede a segment that starts at the byte where
  /// initialization ends.
  bool opensTrack(SabrMediaHeader header) =>
      initializationEnd > 0 &&
      header.startRange == initializationEnd &&
      header.startMs <= SabrMediaStream.START_TIME_TOLERANCE_MS &&
      _checkedEndTimeMs(header) > 0;

  bool coversSeek(
    SabrMediaHeader header,
    _ResponseState state,
  ) =>
      header.startMs - state.requestPlayerTimeMs <=
          SabrMediaStream.START_TIME_TOLERANCE_MS &&
      state.requestPlayerTimeMs < _checkedEndTimeMs(header);

  /// Bytes of this segment the consumer already has. A retry must resend
  /// the same segment for them to line up.
  int sentBytesOf(SabrMediaHeader header) {
    final partial = partialHeader;
    if (partial == null) return 0;
    if (header.sequenceNumber != partial.sequenceNumber ||
        header.startRange != partial.startRange ||
        header.contentLength != partial.contentLength) {
      throw SabrProtocolException(
          'SABR replaced segment ${partial.sequenceNumber} after part of it '
          'was delivered');
    }
    return partialBytesSent;
  }

  Future<void> emitMediaSegment(
    StreamController<SabrChunk> scope,
    _ResponseState state,
    SabrSegment segment,
  ) async {
    if (firstSequenceNumber == null) {
      final startGapMs = segment.header.startMs - state.requestPlayerTimeMs;
      if (startGapMs > SabrMediaStream.START_TIME_TOLERANCE_MS ||
          _checkedEndTimeMs(segment.header) <= state.requestPlayerTimeMs) {
        throw SabrProtocolException(
            'SABR first media segment does not cover the requested start');
      }
    }
    scope.add(_segmentToChunk(
        _segmentWithoutFirst(segment, sentBytesOf(segment.header)),
        offset: partialBytesSent));
    partialHeader = null;
    partialBytesSent = 0;
    firstSequenceNumber ??= segment.header.sequenceNumber;
    lastSequenceNumber = segment.header.sequenceNumber;
    final endTimeMs = _checkedEndTimeMs(segment.header);
    playerTimeMs = playerTimeMs > endTimeMs ? playerTimeMs : endTimeMs;
    cumulativeMediaBytes += segment.data.length;
    cumulativeStreamBytes += segment.data.length;
    cumulativeSegmentCount++;
    state.firstNewSegmentHeader ??= segment.header;
    state.lastNewSegmentHeader = segment.header;
    state.newSegmentsBytes += segment.data.length;
    state.newSegmentCount++;
  }

  Future<void> emitReadyMediaSegments(
    StreamController<SabrChunk> scope,
    _ResponseState state, {
    int? initialSeekSequence,
    bool establishFromMinimum = false,
  }) async {
    if (!initSegmentEmitted && state.pendingMediaBySequence.isNotEmpty) {
      throw SabrProtocolException(
          'SABR media arrived without initialization');
    }
    if (lastSequenceNumber == null) {
      if (state.requestPlayerTimeMs > 0) {
        state.pendingMediaBySequence.removeWhere((_, pending) =>
            _checkedEndTimeMs(pending.header) <= state.requestPlayerTimeMs);
      }
      final seekSequence = initialSeekSequence;
      if (seekSequence != null) {
        final keysToRemove = state.pendingMediaBySequence.keys
            .where((it) => it < seekSequence)
            .toList();
        for (final key in keysToRemove) {
          state.pendingMediaBySequence.remove(key);
        }
      }
      SabrMediaHeader? openingHeader;
      for (final pending in state.pendingMediaBySequence.values) {
        if (state.requestPlayerTimeMs <= 0 && opensTrack(pending.header)) {
          openingHeader = pending.header;
          break;
        }
      }
      final opening = openingHeader?.sequenceNumber;
      int? firstSequence;
      if (initialSeekSequence != null) {
        firstSequence = initialSeekSequence;
      } else if (state.pendingMediaBySequence.containsKey(0) &&
          (state.requestPlayerTimeMs <= 0 || establishFromMinimum)) {
        firstSequence = 0;
      } else if (opening != null) {
        firstSequence = opening;
      } else if (establishFromMinimum) {
        int? minimum;
        for (final key in state.pendingMediaBySequence.keys) {
          if (minimum == null || key < minimum) minimum = key;
        }
        firstSequence = minimum;
      }
      if (firstSequence == null) return;
      await emitMediaSegment(
          scope, state, state.pendingMediaBySequence.remove(firstSequence)!);
    }

    while (true) {
      final expectedSequence = lastSequenceNumber! + 1;
      final segment = state.pendingMediaBySequence.remove(expectedSequence);
      if (segment == null) break;
      await emitMediaSegment(scope, state, segment);
    }
  }

  bool hasPendingOpening(_ResponseState state) {
    if (!initSegmentEmitted ||
        firstSequenceNumber != null ||
        state.requestPlayerTimeMs > 0) {
      return false;
    }
    int? sequence;
    for (final key in state.pendingMediaBySequence.keys) {
      if (sequence == null || key < sequence) sequence = key;
    }
    if (sequence == null) return false;
    final segment = state.pendingMediaBySequence[sequence]!;
    return segment.header.startMs <= SabrMediaStream.START_TIME_TOLERANCE_MS &&
        _checkedEndTimeMs(segment.header) > 0;
  }

  int? initialSeekSequence(_ResponseState state) {
    if (firstSequenceNumber != null || state.requestPlayerTimeMs <= 0) {
      return null;
    }
    for (final pending in state.pendingMediaBySequence.values) {
      if (isNextSegment(pending.header, state)) {
        return pending.header.sequenceNumber;
      }
    }
    return null;
  }

  Future<void> emitAvailableMediaSegments(
    StreamController<SabrChunk> scope,
    _ResponseState state,
  ) async {
    final establishSeekSequence = initialSeekSequence(state);
    if (establishSeekSequence != null) seekStartEstablished = true;
    await emitReadyMediaSegments(scope, state,
        initialSeekSequence: establishSeekSequence);
  }

  void updateProtectionState(_ResponseState state) {
    final status = state.responseProtectionStatus;
    if (status != null && status >= SabrMediaStream.PROTECTION_ATTESTATION_REQUIRED) {
      protectionPending = true;
    } else if (status == SabrMediaStream.PROTECTION_ATTESTATION_PENDING) {
      protectionPending = true;
      omittedAllowancePending = state.responseProtectionMaxRetries == null;
      final retries = state.responseProtectionMaxRetries;
      if (retries != null) protectionRetryLimit = retries;
    } else if (status == SabrMediaStream.PROTECTION_ATTESTATION_ACCEPTED) {
      protectionPending = false;
      protectionRetryCount = 0;
      protectionRetryLimit = null;
      omittedAllowancePending = false;
    }
    if (protectionPending &&
        !(status != null &&
            status >= SabrMediaStream.PROTECTION_ATTESTATION_REQUIRED)) {
      protectionRetryCount++;
      if (omittedAllowancePending) omittedProtectionPendingCount++;
    }
  }

  bool isProtectionStopping(_ResponseState state) {
    // Allow at most five responses while an omitted allowance is pending
    // per stream.
    final protectionRetriesExhausted =
        (protectionRetryLimit != null &&
                protectionRetryCount > protectionRetryLimit!) ||
            omittedProtectionPendingCount >
                SabrMediaStream.MAX_OMITTED_PROTECTION_PENDING;
    final status = state.responseProtectionStatus;
    final protectionRequired =
        status != null && status >= SabrMediaStream.PROTECTION_ATTESTATION_REQUIRED;
    return protectionPending &&
        (protectionRequired ||
            state.newSegmentCount == 0 ||
            protectionRetriesExhausted);
  }

  void validateProtectionAfterResponse(_ResponseState state) {
    if (isProtectionStopping(state)) {
      throw SabrProtocolException(
          'SABR stream protection requires attestation '
          '(status ${state.responseProtectionStatus ?? SabrMediaStream.PROTECTION_ATTESTATION_PENDING}, '
          'retry=$protectionRetryCount/${protectionRetryLimit ?? "unspecified"})',
          kind: SabrFailureKind.ATTESTATION_REQUIRED);
    }
  }

  void emitResponseDiagnostics(
    int statusCode,
    int currentRequestNumber,
    int requestPlayerTimeMs,
    int? observedPlaybackPositionMs,
    _ResponseState state,
  ) {
    if (_stream.onResponse == null &&
        identical(_stream.logger, innerTubeLoggerNone)) {
      return;
    }
    final diagnostics = SabrResponseDiagnostics(
      requestNumber: currentRequestNumber,
      requestPlayerTimeMs: requestPlayerTimeMs,
      observedPlaybackPositionMs: observedPlaybackPositionMs,
      bufferedRanges: bufferedRanges,
      receivedSequences: List.of(state.selectedHeaderSequences),
      receivedStartRanges: List.of(state.selectedHeaderStartRanges),
      receivedContentLengths: List.of(state.selectedHeaderContentLengths),
      initializationReceived: state.responseInitializationReceived,
      playbackCookieSize: playbackCookie?.length ?? 0,
      contextTypes: Set.of(contexts.keys),
      activeContextTypes: Set.of(activeContextTypes),
      targetAudioReadaheadMs: targetAudioReadaheadMs,
      minAudioReadaheadMs: minAudioReadaheadMs,
      maxTimeSinceLastRequestMs: maxTimeSinceLastRequestMs,
      backoffTimeMs: backoffTimeMs,
      responseBytes: state.responseBytes,
      networkReadMs: state.networkReadMs,
      httpStatus: statusCode,
      selectedMediaBytes: state.newSegmentsBytes,
      cumulativeMediaBytes: cumulativeMediaBytes,
      selectedSegmentCount: state.newSegmentCount,
      cumulativeSegmentCount: cumulativeSegmentCount,
      transientRetryCount: transientRetryCount,
      noProgressRequestCount: requestsWithoutProgress,
      protectionStatus: state.responseProtectionStatus,
      protectionMaxRetries: state.responseProtectionMaxRetries,
    );
    _stream.onResponse?.call(diagnostics);
    _stream.logResponse(diagnostics);
  }

  Future<void> handleNoProgressResponse(_ResponseState state) async {
    if (state.responseRedirected) {
      if (++consecutiveRedirects > SabrMediaStream.MAX_CONSECUTIVE_REDIRECTS) {
        throw SabrProtocolException(
            'SABR exceeded ${SabrMediaStream.MAX_CONSECUTIVE_REDIRECTS} '
            'consecutive redirects');
      }
      return;
    }
    final poller = _stream.playbackPositionMs;
    final int? playbackPosition;
    if (poller != null) {
      final raw = poller();
      playbackPosition = raw < 0 ? 0 : raw;
    } else {
      playbackPosition = null;
    }
    final hasSafeReadahead = playbackPosition != null &&
        playerTimeMs - playbackPosition > SabrMediaStream.STARVATION_TOLERANCE_MS;
    if (hasSafeReadahead) {
      requestsWithoutProgress = 0;
      await _stream.awaitPlaybackProgress(
        playbackPosition!,
        _stream.heartbeatDeadline(
            lastRequestStartedMs, maxTimeSinceLastRequestMs),
      );
    } else if (++requestsWithoutProgress >=
        _stream.maxRequestsWithoutProgress) {
      final lastSeg = lastSequenceNumber?.toString() ?? 'none';
      final endSeg = initialization?.endSegmentNumber?.toString() ?? 'unknown';
      final expectedMs = _stream.expectedDurationMs(initialization);
      throw SabrProtocolException(
          'SABR made no ${_stream.mediaLabel} progress for '
          '$requestsWithoutProgress requests '
          '(segment=$lastSeg/$endSeg, '
          'time=$playerTimeMs/${expectedMs}ms, initialized=$initialized, '
          'readahead=$minAudioReadaheadMs..$targetAudioReadaheadMs, '
          'maxRequestInterval=$maxTimeSinceLastRequestMs, '
          'backoff=$backoffTimeMs, '
          'headers=${state.selectedHeaderSequences.join(', ')}/${state.unselectedHeaderCount})');
    }
  }
}

class _ResponseState {
  final int requestPlayerTimeMs;

  _ResponseState(this.requestPlayerTimeMs);

  int responseBytes = 0;
  int networkReadMs = 0;
  bool responseInitializationReceived = false;
  int responseInitSegmentCount = 0;
  bool responseRedirected = false;
  final List<int> selectedHeaderSequences = [];
  final List<int> selectedHeaderStartRanges = [];
  final List<int> selectedHeaderContentLengths = [];
  int unselectedHeaderCount = 0;
  int? responseProtectionStatus;
  bool terminalProtection = false;
  int? responseProtectionMaxRetries;
  final Map<int, SabrSegment> pendingMediaBySequence = {};
  SabrMediaHeader? firstNewSegmentHeader;
  SabrMediaHeader? lastNewSegmentHeader;
  int newSegmentsBytes = 0;
  int newSegmentCount = 0;
  int? openingDeadlineMs;
  int? trackEndDeadlineMs;
}

SabrSegment _segmentWithoutFirst(SabrSegment segment, int bytes) => bytes == 0
    ? segment
    : SabrSegment(
        segment.header, segment.data.sublist(bytes, segment.data.length));

SabrChunk _segmentToChunk(
  SabrSegment segment, {
  int offset = 0,
  bool isSegmentEnd = true,
}) =>
    SabrChunk(
      data: segment.data,
      startRange: segment.header.startRange + offset,
      isInitialization: segment.header.isInitSegment,
      sequenceNumber: segment.header.isInitSegment
          ? null
          : segment.header.sequenceNumber,
      startMs: segment.header.isInitSegment ? null : segment.header.startMs,
      durationMs:
          segment.header.isInitSegment ? null : segment.header.durationMs,
      isSegmentEnd: isSegmentEnd,
    );

int _checkedEndTimeMs(SabrMediaHeader header) {
  if (header.startMs < 0 ||
      header.durationMs < 0 ||
      header.startMs > 9223372036854775807 - header.durationMs) {
    throw SabrProtocolException('SABR segment has an invalid time range');
  }
  return header.startMs + header.durationMs;
}

Map<String, String> _bootstrapLogDetails(
  SabrBootstrap bootstrap,
  SabrFormatId selectedFormat,
  SabrMediaType mediaType,
) {
  final details = <String, String>{
    'sabrMediaType': mediaType.name,
    'sabrItag': selectedFormat.itag.toString(),
    'sabrLastModified': selectedFormat.lastModified.toString(),
    'sabrDurationMs': bootstrap.durationMs.toString(),
    'sabrMime': bootstrap.mimeType,
    'sabrClientId': bootstrap.clientName.toString(),
    'sabrClientVersion': bootstrap.clientVersion,
    'sabrDrc': bootstrap.isDrc.toString(),
    'sabrPoToken': bootstrap.poToken == null ? 'missing' : 'present',
    'sabrUstreamerConfig':
        '${bootstrap.videoPlaybackUstreamerConfig.length}bytes',
    'sabrDiscardVideoItag': bootstrap.discardVideoFormat.itag.toString(),
    'sabrDiscardVideoHeight': bootstrap.discardVideoHeight.toString(),
  };
  final xtags = selectedFormat.xtags;
  if (xtags != null) details['sabrXtags'] = xtags;
  final contentLength = bootstrap.contentLengthBytes;
  if (contentLength != null) {
    details['sabrContentLength'] = contentLength.toString();
  }
  final audioTrackId = bootstrap.audioTrackId;
  if (audioTrackId != null && audioTrackId.trim().isNotEmpty) {
    details['sabrAudioTrackId'] = audioTrackId;
  }
  return details;
}

Map<String, String> _diagnosticsLogDetails(
    SabrResponseDiagnostics diagnostics) {
  final details = <String, String>{
    'requestNumber': diagnostics.requestNumber.toString(),
    'playerTimeMs': diagnostics.requestPlayerTimeMs.toString(),
    'segments': diagnostics.selectedSegmentCount.toString(),
    'cumulativeSegments': diagnostics.cumulativeSegmentCount.toString(),
    'responseBytes': diagnostics.responseBytes.toString(),
    'mediaBytes': diagnostics.selectedMediaBytes.toString(),
    'cumulativeMediaBytes': diagnostics.cumulativeMediaBytes.toString(),
    'initializationReceived': diagnostics.initializationReceived.toString(),
    'playbackCookieSize': diagnostics.playbackCookieSize.toString(),
    'targetAudioReadaheadMs': diagnostics.targetAudioReadaheadMs.toString(),
    'minAudioReadaheadMs': diagnostics.minAudioReadaheadMs.toString(),
    'maxTimeSinceLastRequestMs': diagnostics.maxTimeSinceLastRequestMs.toString(),
    'backoffTimeMs': diagnostics.backoffTimeMs.toString(),
    'transientRetryCount': diagnostics.transientRetryCount.toString(),
    'noProgressRequestCount': diagnostics.noProgressRequestCount.toString(),
  };
  final observed = diagnostics.observedPlaybackPositionMs;
  if (observed != null) details['playbackPositionMs'] = observed.toString();
  final httpStatus = diagnostics.httpStatus;
  if (httpStatus != null) details['httpStatus'] = httpStatus.toString();
  final contentType = diagnostics.contentType;
  if (contentType != null) details['contentType'] = contentType;
  final protectionStatus = diagnostics.protectionStatus;
  if (protectionStatus != null) {
    details['protectionStatus'] = protectionStatus.toString();
  }
  final protectionMaxRetries = diagnostics.protectionMaxRetries;
  if (protectionMaxRetries != null) {
    details['protectionMaxRetries'] = protectionMaxRetries.toString();
  }
  if (diagnostics.receivedSequences.isNotEmpty) {
    details['receivedSequences'] =
        diagnostics.receivedSequences.join(',');
  }
  return details;
}
