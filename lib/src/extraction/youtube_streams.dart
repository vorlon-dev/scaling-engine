/// Port of `extraction/YouTubeStreams.kt`.
library;

import 'dart:async';
import 'dart:typed_data';

import '../cipher/player_config_repository.dart'
    show PlayerConfigRepository;
import '../cipher/remote_player_config_store.dart'
    show RemotePlayerConfigStore;
import '../cipher/youtube_cipher_service.dart' show YouTubeCipherService;
import '../innertube.dart' show InnerTube;
import '../logger.dart';
import '../sabr/sabr_audio_stream.dart' show SabrAudioStream;
import '../sabr/sabr_models.dart'
    show SabrBootstrap, SabrChunk, SabrResponseDiagnostics, SabrVideoVariant;
import '../sabr/sabr_video_stream.dart' show SabrVideoStream;
import '../utils/iterable.dart' show substringBefore;
import 'audio_quality.dart';
import 'extraction_models.dart';
import 'inner_tube_extractor.dart' show InnerTubeExtractor;
import 'stream_extractor.dart';
import 'streaming_token_supplier.dart' show streamingTokenSupplier;
import 'token_provider.dart' show TokenProvider;
import 'yt_config_parser_impl.dart' show YtConfigParserImpl;

const String _youtubeStreamsTag = 'YouTubeStreams';
const String _lastResortClient = 'MWEB_SABR';
const List<String> _hlsTypes = [
  'application/x-mpegURL',
  'application/vnd.apple.mpegurl',
];

/// Something a player can open. [PlayableStream.stream] has the formats,
/// loudness, expiry and tracking addresses behind it.
///
/// The Kotlin nested classes `PlayableStream.Direct/Hls/Sabr` are flattened to
/// [Direct], [Hls] and [Sabr] (Dart has no class nesting).
sealed class PlayableStream {
  const PlayableStream();

  ExtractedStream get stream;
}

/// Plain files. Send [ExtractedStream.headers] with every request.
/// [Direct.videoUrl] is null for audio and muxed files.
class Direct extends PlayableStream {
  @override
  final ExtractedStream stream;

  const Direct(this.stream);

  String get audioUrl => stream.audioUrl;

  String? get videoUrl => stream.videoUrl;
}

/// An HLS playlist, which is how live videos arrive.
class Hls extends PlayableStream {
  @override
  final ExtractedStream stream;

  const Hls(this.stream);

  String get url => stream.audioUrl;
}

/// YouTube's segmented protocol. Each flow is one track from the given
/// position; seek by collecting a new one. PO tokens are attached on their own
/// when the provider has them.
class Sabr extends PlayableStream {
  @override
  final ExtractedStream stream;
  final SabrBootstrap bootstrap;
  final InnerTube innerTube;
  final InnerTubeLogger logger;
  final Future<Uint8List?> Function()? tokenSupplier;

  const Sabr({
    required this.stream,
    required this.bootstrap,
    required this.innerTube,
    required this.logger,
    required this.tokenSupplier,
  });

  /// Video renditions, lowest first. Empty for audio. A player can switch
  /// between them at any segment.
  List<SabrVideoVariant> get videoVariants => bootstrap.videoVariants;

  /// [playbackPositionMs] lets the stream pace itself to the player instead of
  /// downloading ahead without limit. [onResponse] reports sizes and timings,
  /// which a bandwidth estimate can use. [partialSegments] delivers each
  /// segment in pieces while it downloads, so playback can start on its first
  /// frames. See [SabrChunk.isSegmentEnd].
  Stream<SabrChunk> audio({
    int startMs = 0,
    int Function()? playbackPositionMs,
    bool partialSegments = false,
    void Function(SabrResponseDiagnostics)? onResponse,
  }) =>
      SabrAudioStream(
        httpClient: innerTube.httpClient,
        bootstrap: bootstrap,
        playbackPositionMs: playbackPositionMs,
        onResponse: onResponse,
        initialPlayerTimeMs: startMs,
        logger: logger,
        tokenSupplier: tokenSupplier,
      ).chunks(partialSegments);

  /// Without a [variant] this plays the rendition the extraction selected.
  Stream<SabrChunk> video({
    SabrVideoVariant? variant,
    int startMs = 0,
    int Function()? playbackPositionMs,
    bool partialSegments = false,
    void Function(SabrResponseDiagnostics)? onResponse,
  }) =>
      SabrVideoStream(
        httpClient: innerTube.httpClient,
        bootstrap:
            variant == null ? bootstrap : bootstrap.withVideoVariant(variant),
        playbackPositionMs: playbackPositionMs,
        onResponse: onResponse,
        initialPlayerTimeMs: startMs,
        logger: logger,
        tokenSupplier: tokenSupplier,
      ).chunks(partialSegments);
}

/// Playable streams for YouTube and YouTube Music videos from one call. This
/// wires up client selection, the player cipher, PO tokens and transport
/// selection. Build an [InnerTubeExtractor] yourself to replace any of those
/// parts.
///
/// Without a [tokenProvider] most videos still play, but some clients and long
/// SABR sessions need one: use `WebViewTokenProvider` on Android and
/// `PageBoundTokenProvider` elsewhere. Create one instance per [innerTube] and
/// keep it, because player scripts and client health are cached in it.
class YouTubeStreams {
  final InnerTube innerTube;
  final StreamExtractor extractor;
  final TokenProvider? tokenProvider;
  final InnerTubeLogger logger;
  final Future<void> Function() dispose;

  YouTubeStreams._(
    this.innerTube,
    this.extractor,
    this.tokenProvider,
    this.logger,
    this.dispose,
  );

  YouTubeStreams._withCipher(
    InnerTube innerTube,
    TokenProvider? tokenProvider,
    InnerTubeLogger logger,
    RemotePlayerConfigStore configs,
    YouTubeCipherService cipher,
  ) : this._(
          innerTube,
          InnerTubeExtractor(
            configParser: YtConfigParserImpl(
              innerTube.httpClient,
              innerTube,
              configs,
              logger,
              cipherService: cipher,
            ),
            cipherService: cipher,
            innerTube: innerTube,
            tokenProvider: tokenProvider,
            logger: logger,
          ),
          tokenProvider,
          logger,
          () async => cipher.dispose(),
        );

  YouTubeStreams._withStore(
    InnerTube innerTube,
    TokenProvider? tokenProvider,
    InnerTubeLogger logger,
    RemotePlayerConfigStore configs,
  ) : this._withCipher(
          innerTube,
          tokenProvider,
          logger,
          configs,
          YouTubeCipherService(innerTube.httpClient, configs, logger),
        );

  factory YouTubeStreams(
    InnerTube innerTube, {
    TokenProvider? tokenProvider,
    InnerTubeLogger? logger,
    PlayerConfigRepository? playerConfigs,
  }) {
    final log = logger ?? innerTubeLoggerNone;
    return YouTubeStreams._withStore(
      innerTube,
      tokenProvider,
      log,
      RemotePlayerConfigStore(
        innerTube.httpClient,
        playerConfigs ?? PlayerConfigRepository.disabled(),
        log,
      ),
    );
  }

  /// Fetches what the first [resolve] would otherwise wait for.
  Future<void> prewarm() => extractor.prewarm();

  /// Fetches what the first [resolve] with these [hints] waits for when no
  /// client needs a player script or PO token. That is a few kilobytes, where
  /// the full [prewarm] loads a watch page and a script of more than a
  /// megabyte.
  Future<void> prewarmWithHints(ContentHints hints) =>
      extractor.prewarmWithHints(hints);

  /// Finds a stream for [videoId], or throws [StreamResolveException] with the
  /// reason there is none.
  ///
  /// After a stream fails during playback, call this again with its
  /// [ExtractedStream.profileId] in [excludedClients].
  Future<PlayableStream> resolve(
    String videoId, {
    ContentHints? hints,
    AudioQuality audioQuality = AudioQuality.AUTO,
    Set<String> excludedClients = const {},
  }) async {
    final theHints = hints ?? ContentHints();
    ExtractedStream? stream;
    try {
      stream = await extractor.extract(
        videoId,
        theHints,
        excludedClients: excludedClients,
        audioQuality: audioQuality,
      );
    } on StreamResolveException catch (error) {
      stream = await _extractWithLastResort(
        videoId,
        theHints,
        audioQuality,
        excludedClients,
        error,
      );
      if (stream == null) rethrow;
    }
    return playable(stream ??
        (throw StreamResolveException(
          StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
          'No playable stream',
        )));
  }

  /// YouTube's bot check comes and goes per address, and while it is up the
  /// usual clients all report a video as unavailable. The mobile web client
  /// still streams then. It is slower to start, so it only goes last.
  Future<ExtractedStream?> _extractWithLastResort(
    String videoId,
    ContentHints hints,
    AudioQuality audioQuality,
    Set<String> excludedClients,
    StreamResolveException failure,
  ) async {
    final worthRetrying = failure.reason == StreamResolveExceptionReason.UNAVAILABLE ||
        failure.reason == StreamResolveExceptionReason.NO_PLAYABLE_STREAM;
    final excluded =
        excludedClients.any((it) => it.substringBefore('__') == _lastResortClient);
    if (!worthRetrying ||
        excluded ||
        !hints.allowSabr ||
        hints.playbackClientOverrideId != null) {
      return null;
    }
    logI(logger, _youtubeStreamsTag, 'Usual clients failed, trying $_lastResortClient');
    try {
      return await extractor.extract(
        videoId,
        hints.copy(playbackClientOverrideId: _lastResortClient),
        excludedClients: excludedClients,
        audioQuality: audioQuality,
      );
    } on StreamResolveException {
      // The first failure describes the video better than the one of a forced
      // client.
      return null;
    }
  }

  /// Wraps a stream from your own [StreamExtractor] call.
  PlayableStream playable(ExtractedStream stream) {
    final bootstrap = stream.sabrVideoBootstrap ?? stream.sabrBootstrap;
    if (bootstrap != null) {
      return Sabr(
        stream: stream,
        bootstrap: bootstrap,
        innerTube: innerTube,
        logger: logger,
        tokenSupplier:
            streamingTokenSupplier(bootstrap, stream.profileId, innerTube, tokenProvider),
      );
    }
    if (_isHls(stream.mimeType)) {
      return Hls(stream);
    }
    return Direct(stream);
  }

  /// Frees the cached player scripts and closes the token provider. The caller
  /// keeps the [InnerTube].
  Future<void> close() async {
    await dispose();
    await tokenProvider?.close();
  }
}

bool _isHls(String? mimeType) =>
    mimeType != null &&
    _hlsTypes.any(
      (type) => mimeType.toLowerCase().startsWith(type.toLowerCase()),
    );
