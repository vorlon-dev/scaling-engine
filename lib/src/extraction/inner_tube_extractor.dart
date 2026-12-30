/// Port of `extraction/InnerTubeExtractor.kt`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart' show ZoozyCancellationException;
import '../innertube.dart' show InnerTube;
import '../logger.dart';
import '../models/response/player_response.dart' as models;
import '../models/response/player_response.dart' show MAX_PRE_ROLL_WAIT_MS;
import '../models/youtube_locale.dart' show YouTubeLocale;
import '../sabr/sabr_bootstrap_factory.dart'
    show
        isSabrAudioCandidate,
        offersLiveOnlyAsPlaylist,
        requireAllowedSabrUrl,
        sabrRequestOrigin,
        toSabrBootstrap;
import '../sabr/sabr_models.dart' show SabrBootstrap;
import '../utils/concurrency.dart' show TaskScope, withTimeoutOrNull;
import '../utils/iterable.dart';
import '../utils/mutex.dart' show Mutex;
import '../utils/utils.dart'
    show encodeQueryComponent, epochMillis, monotonicMillis;
import 'audio_quality.dart';
import 'extraction_cipher_service.dart' show ExtractionCipherService;
import 'extraction_models.dart';
import 'format_selectors.dart'
    show selectBestAudioFormat, selectBestVideoFormat;
import 'playability_failure.dart'
    show
        PlayerResponseBatch,
        classifyPlayabilityFailures,
        terminalReason;
import 'playback_nonce.dart'
    show appendClientPlaybackNonce, appendHlsClientPlaybackNonce, generateClientPlaybackNonce, isAllowedHlsUrl;
import 'player_client_director.dart'
    show PlayerClientDirector, PlayerRequestBudget, PlayerRequestBudgetExhaustedException;
import 'stream_extractor.dart' show StreamExtractor;
import 'strategy/client_fallback_strategy.dart' show ClientFallbackStrategy;
import 'strategy/client_health_tracker.dart'
    show ClientHealthMonitor, InMemoryClientHealthMonitor;
import 'strategy/content_aware_fallback_strategy.dart'
    show ContentAwareFallbackStrategy;
import 'strategy/playback_client_catalog.dart' show PlaybackClientCatalog;
import 'strategy/playback_client_manifest.dart' show PoTokenProviderKind;
import 'token_provider.dart'
    show
        TV_BEARER_MINIMUM_LIFETIME,
        TokenProvider,
        TvBearerCredential,
        TvBearerCredentialProvider,
        UnavailableTokenProvider;
import 'player_bootstrap_snapshot.dart' show PlayerBootstrapSnapshot;
import 'yt_config_parser.dart' show YtConfigParser;

/// A stand-in for Kotlin's `Duration.INFINITE` when probing the budget clock.
const Duration _forever = Duration(days: 365000);

DateTime _defaultNow() => DateTime.now();

class InnerTubeExtractor implements StreamExtractor {
  final YtConfigParser configParser;
  final PlayerClientDirector clientDirector;
  final ExtractionCipherService cipherService;
  final InnerTube innerTube;
  final TokenProvider tokenProvider;
  final InnerTubeLogger logger;
  final int tvBearerProviderTimeoutMs;
  final DateTime Function() now;
  final int extractionTimeBudgetMs;
  final TaskScope bootstrapWriteScope;

  /// The Kotlin primary `internal constructor`.
  InnerTubeExtractor.director({
    required this.configParser,
    required this.clientDirector,
    required this.cipherService,
    required this.innerTube,
    TokenProvider? tokenProvider,
    InnerTubeLogger? logger,
    int? tvBearerProviderTimeoutMs,
    DateTime Function()? now,
    int? extractionTimeBudgetMs,
    TaskScope? bootstrapWriteScope,
  })  : tokenProvider = tokenProvider ?? UnavailableTokenProvider(),
        logger = logger ?? innerTubeLoggerNone,
        tvBearerProviderTimeoutMs =
            tvBearerProviderTimeoutMs ?? _tvBearerProviderTimeoutMsConst,
        now = now ?? _defaultNow,
        extractionTimeBudgetMs = extractionTimeBudgetMs ?? 30000,
        bootstrapWriteScope = bootstrapWriteScope ?? TaskScope();

  /// The Kotlin secondary public constructor.
  factory InnerTubeExtractor({
    required YtConfigParser configParser,
    required ExtractionCipherService cipherService,
    required InnerTube innerTube,
    ClientFallbackStrategy? fallbackStrategy,
    TokenProvider? tokenProvider,
    ClientHealthMonitor? clientHealthMonitor,
    InnerTubeLogger? logger,
  }) {
    final log = logger ?? innerTubeLoggerNone;
    final monitor = clientHealthMonitor ??
        InMemoryClientHealthMonitor(
          sessionGeneration: () => innerTube.sessionSnapshot().generation,
        );
    return InnerTubeExtractor.director(
      configParser: configParser,
      clientDirector: PlayerClientDirector(
        innerTube: innerTube,
        fallbackStrategy:
            fallbackStrategy ?? ContentAwareFallbackStrategy(monitor),
        tokenProvider: tokenProvider ?? UnavailableTokenProvider(),
        clientHealthMonitor: monitor,
        logger: log,
      ),
      cipherService: cipherService,
      innerTube: innerTube,
      tokenProvider: tokenProvider,
      logger: log,
    );
  }

  // -- cache identity --------------------------------------------------------

  String? _cachedCookieFingerprintCookie;
  String? _cachedCookieFingerprintHash;

  String _cookieFingerprint(String cookie) {
    if (_cachedCookieFingerprintCookie == cookie &&
        _cachedCookieFingerprintHash != null) {
      return _cachedCookieFingerprintHash!;
    }
    final hash = _sha256Hex(cookie);
    _cachedCookieFingerprintCookie = cookie;
    _cachedCookieFingerprintHash = hash;
    return hash;
  }

  _ConfigIdentity _configIdentity(bool useLoginCookies) {
    final snapshot = innerTube.sessionSnapshot();
    return _ConfigIdentity(
      snapshot.locale,
      useLoginCookies && snapshot.cookie != null
          ? _cookieFingerprint(snapshot.cookie!)
          : null,
    );
  }

  final Map<bool, _CachedPlayerConfig> _playerConfigCache = {};

  // -- terminal verdict cache ------------------------------------------------

  final Map<_TerminalCacheKey, _TerminalVerdict> _terminalCache = {};
  final Mutex _terminalCacheMutex = Mutex();

  Future<_TerminalVerdict?> _cachedTerminalVerdict(
      _TerminalCacheKey key) async {
    return _terminalCacheMutex.lock(() {
      final currentTime = now();
      _terminalCache.removeWhere((entryKey, verdict) =>
          entryKey.generation != key.generation ||
          verdict.expiresAt.compareTo(currentTime) <= 0);
      final verdict = _terminalCache.remove(key);
      if (verdict != null) _terminalCache[key] = verdict;
      return verdict;
    });
  }

  Future<void> _cacheTerminalVerdict(
    _TerminalCacheKey key,
    _ExtractionDiagnostics diagnostics,
    StreamResolveExceptionReason reason,
  ) async {
    if (innerTube.sessionSnapshot().generation != key.generation ||
        diagnostics.sawPlayableResponse ||
        (reason == StreamResolveExceptionReason.UNAVAILABLE &&
            !diagnostics.unavailable) ||
        diagnostics.requestFailures.isNotEmpty ||
        diagnostics.configFailure != null ||
        diagnostics.requestBudget.terminalFailureReason() != reason ||
        diagnostics.attempts.any((it) =>
            !it.outcome.startsWith('selection:') &&
            !it.outcome.startsWith('playability:'))) {
      return;
    }
    await _terminalCacheMutex.lock(() {
      _terminalCache.remove(key);
      _terminalCache[key] =
          _TerminalVerdict(reason, now().add(const Duration(seconds: 60)));
      if (_terminalCache.length > 256) {
        _terminalCache.remove(_terminalCache.keys.first);
      }
    });
  }

  // -- player bootstrap storage ----------------------------------------------

  // Guarded by playerConfigCacheMutex.
  Future<String?> Function()? _readPlayerBootstrap;
  Future<void> Function(String)? _writePlayerBootstrap;
  bool _playerBootstrapRestoreAttempted = false;
  final Mutex _bootstrapRestoreMutex = Mutex();
  int _bootstrapStoreGeneration = 0;
  bool _bootstrapWriterRunning = false;
  _PendingBootstrap? _pendingPlayerBootstrap;
  _PendingBootstrap? _writtenPlayerBootstrap;

  /// Installs optional host storage for the public player bootstrap: player
  /// URL, signature timestamp and client version of the signed-out watch
  /// config. After a restart the first cipher-dependent extraction can then
  /// skip the watch-page request. Nothing session- or account-bound is stored,
  /// and a stale or rejected value simply refetches.
  Future<void> setPlayerBootstrapCache(
    Future<String?> Function() read,
    Future<void> Function(String) write,
  ) =>
      _playerConfigCacheMutex.lock(() async {
        _readPlayerBootstrap = read;
        _writePlayerBootstrap = write;
        _playerBootstrapRestoreAttempted = false;
        _bootstrapStoreGeneration++;
        _pendingPlayerBootstrap = null;
        _writtenPlayerBootstrap = null;
      });

  Future<_CachedPlayerConfig?> _restorePlayerBootstrap(int nowMs) {
    return _bootstrapRestoreMutex.lock(() async {
      final decision = await _playerConfigCacheMutex.lock(() async {
        final cached = _getCachedPlayerConfigLocked(false, nowMs);
        if (cached != null) return _RestoreDecision.cached(cached);
        if (_playerBootstrapRestoreAttempted) {
          return _RestoreDecision.none();
        }
        final read = _readPlayerBootstrap;
        if (read == null) return _RestoreDecision.none();
        // The watch page must still supply visitor data when the session has
        // none.
        final visitorData = innerTube.sessionSnapshot().visitorData;
        if (visitorData == null || visitorData.trim().isEmpty) {
          return _RestoreDecision.none();
        }
        _playerBootstrapRestoreAttempted = true;
        return _RestoreDecision.proceed(
          read,
          _bootstrapStoreGeneration,
          _configIdentity(false),
        );
      });
      if (!decision.proceed) return decision.cached;
      String? stored;
      try {
        stored =
            await withTimeoutOrNull<String?>(const Duration(seconds: 1), decision.read!);
      } catch (error) {
        if (error is ZoozyCancellationException) rethrow;
        stored = null;
      }
      final snapshot = PlayerBootstrapSnapshot.decode(stored);
      if (snapshot == null) return null;
      final config = snapshot.toPlayerConfig(
          decision.identity!.locale, nowMs, _playerConfigCacheTtlMs);
      if (config == null) return null;
      return _playerConfigCacheMutex.lock(() {
        if (decision.generation != _bootstrapStoreGeneration ||
            decision.identity != _configIdentity(false)) {
          return null;
        }
        return _getCachedPlayerConfigLocked(false, nowMs) ??
            () {
              final value = _CachedPlayerConfig(
                config,
                snapshot.savedAtMs,
                decision.identity,
                false,
              );
              _playerConfigCache[false] = value;
              return value;
            }();
      });
    });
  }

  void _persistPlayerBootstrapLocked(
    PlayerConfig config,
    _ConfigIdentity identity,
  ) {
    final write = _writePlayerBootstrap;
    if (write == null) return;
    final snapshot =
        PlayerBootstrapSnapshot.of(config, identity.locale, epochMillis());
    if (snapshot == null) return;
    final encoded = snapshot.encode();
    _pendingPlayerBootstrap = _PendingBootstrap(write, encoded);
    if (_bootstrapWriterRunning) return;
    _bootstrapWriterRunning = true;
    // One writer drains only the latest pending value, even when host storage
    // stalls.
    unawaited(_drainBootstrapWrites());
  }

  Future<void> _drainBootstrapWrites() async {
    while (true) {
      final _PendingBootstrap? pending = await _playerConfigCacheMutex.lock(() {
        final pending = _pendingPlayerBootstrap != null &&
                _pendingPlayerBootstrap != _writtenPlayerBootstrap
            ? _pendingPlayerBootstrap
            : null;
        _pendingPlayerBootstrap = null;
        if (pending == null) _bootstrapWriterRunning = false;
        return pending;
      });
      if (pending == null) return;
      try {
        await pending.write(pending.encoded);
        await _playerConfigCacheMutex
            .lock(() => _writtenPlayerBootstrap = pending);
      } catch (_) {
        // Best effort: the next successful fetch writes again.
      }
    }
  }

  final Mutex _playerConfigCacheMutex = Mutex();
  final Map<bool, Mutex> _playerConfigFetchMutexes = {
    false: Mutex(),
    true: Mutex(),
  };

  // -- authenticated TV discovery -------------------------------------------

  /// Optionally compares a fresh, host-authorized TV player response with
  /// ordinary playback discovery. The provider is called once per request; the
  /// host owns consent, secure storage, refresh, and revocation. This is
  /// experimental, audio-only, and does not promise that Premium exposes a
  /// higher-quality stream.
  Future<ExtractedStream?> extractWithAuthenticatedTvDiscovery(
    String videoId,
    bool confirmedPremium,
    TvBearerCredentialProvider credentialProvider, {
    ContentHints? hints,
    Set<String> excludedClients = const {},
    AudioQuality audioQuality = AudioQuality.HIGH,
    String? clientPlaybackNonce,
  }) async {
    hints ??= ContentHints();
    final cpn = clientPlaybackNonce ?? generateClientPlaybackNonce();
    if (!confirmedPremium ||
        audioQuality != AudioQuality.HIGH ||
        hints.playbackClientOverrideId != null ||
        hints.wantVideo ||
        hints.isUploaded == true ||
        hints.isLive == true) {
      return extract(videoId, hints,
          excludedClients: excludedClients,
          audioQuality: audioQuality,
          clientPlaybackNonce: cpn);
    }
    final baselineHints = hints.withPremium();
    final baselineSession = innerTube.sessionSnapshot();
    ExtractedStream? baseline;
    Object? baselineFailure;
    try {
      baseline = await extract(videoId, baselineHints,
          excludedClients: excludedClients,
          audioQuality: audioQuality,
          clientPlaybackNonce: cpn);
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      baselineFailure = error;
    }
    final baselineGeneration =
        _currentExtractionSession(baselineSession).generation;

    final credential = await _withTvBearerProviderTimeout(
        () => credentialProvider.getCredential(videoId, baselineGeneration));
    final usable = credential != null &&
        credential.isUsableFor(baselineGeneration,
            minimumLifetime: TV_BEARER_MINIMUM_LIFETIME, now: now);
    _ensureSessionGeneration(baselineGeneration);
    if (!usable) return _baselineOrThrow(baseline, baselineFailure);
    if (!await _isCredentialCurrent(credentialProvider, credential)) {
      _ensureSessionGeneration(baselineGeneration);
      return _baselineOrThrow(baseline, baselineFailure);
    }
    _ensureSessionGeneration(baselineGeneration);

    final candidateDiagnostics = _ExtractionDiagnostics(this, maxPlayerRequests: 1);
    ExtractedStream? candidate;
    try {
      candidate = await candidateDiagnostics.requestBudget.withinTime(() {
        return _extractWithCachedConfig(
          videoId: videoId,
          hints: baselineHints,
          excludedClients: excludedClients,
          clientPlaybackNonce: cpn,
          useLoginCookies: false,
          totalStartMs: epochMillis(),
          audioQuality: audioQuality,
          diagnostics: candidateDiagnostics,
          tvBearerCredential: credential,
        );
      });
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      logW(logger, _tag, 'TV bearer discovery unavailable',
          details: {
            'exceptionType': error.runtimeType.toString(),
          });
      candidate = null;
    }
    _ensureSessionGeneration(baselineGeneration);
    if (candidate != null) {
      if (!await _isCredentialCurrent(credentialProvider, credential)) {
        _ensureSessionGeneration(baselineGeneration);
        return _baselineOrThrow(baseline, baselineFailure);
      }
      _ensureSessionGeneration(baselineGeneration);
      if (!credential.isUsableFor(baselineGeneration,
          minimumLifetime: TV_BEARER_MINIMUM_LIFETIME, now: now)) {
        return _baselineOrThrow(baseline, baselineFailure);
      }
      final liveBaseline =
          baseline != null && !_isExpired(baseline.expiresAt) ? baseline : null;
      if (!_isExpired(candidate.expiresAt) &&
          _isStrictlyHigherQualityThan(candidate, liveBaseline)) {
        return candidate;
      }
    }
    return _baselineOrThrow(baseline, baselineFailure);
  }

  ExtractedStream? _baselineOrThrow(
    ExtractedStream? baseline,
    Object? failure,
  ) {
    if (baseline != null && !_isExpired(baseline.expiresAt)) return baseline;
    if (failure != null) {
      throw failure; // Kotlin: `throw failure` of a stored Throwable.
    }
    if (baseline != null) {
      throw StreamResolveException(
        StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
        'The resolved stream has expired.',
      );
    }
    return null;
  }

  Future<bool> _isCredentialCurrent(
    TvBearerCredentialProvider provider,
    TvBearerCredential credential,
  ) async =>
      await _withTvBearerProviderTimeout(
          () => provider.isCredentialCurrent(credential)) ==
      true;

  Future<T?> _withTvBearerProviderTimeout<T>(Future<T> Function() block) async {
    try {
      return await withTimeoutOrNull(
        Duration(milliseconds: tvBearerProviderTimeoutMs),
        block,
      );
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      return null;
    }
  }

  void _ensureSessionGeneration(int generation) {
    if (innerTube.sessionSnapshot().generation != generation) {
      throw ZoozyCancellationException('InnerTube session changed during TV discovery');
    }
  }

  InnerTube.SessionSnapshot _currentExtractionSession(
      InnerTube.SessionSnapshot expected) {
    final current = innerTube.sessionSnapshot();
    if (current.generation == expected.generation) return expected;
    final visitorData = current.visitorData;
    if (visitorData != null && visitorData.trim().isNotEmpty) {
      final withVisitor =
          innerTube.sessionSnapshotWithVisitorData(expected, visitorData);
      if (withVisitor != null) return withVisitor;
    }
    throw ZoozyCancellationException('InnerTube session changed');
  }

  bool _isStrictlyHigherQualityThan(
    ExtractedStream candidate,
    ExtractedStream? baseline,
  ) {
    if (baseline == null) return true;
    final audioBitrate = candidate.bitrate ?? 0;
    if (audioBitrate <= 0) return false;
    final baselineBitrate = baseline.bitrate ?? 0;
    if (baselineBitrate <= 0) return false;
    return audioBitrate > baselineBitrate;
  }

  // -- prewarm ---------------------------------------------------------------

  @override
  Future<void> prewarm() => prewarmMintPoToken(true);

  @override
  Future<void> prewarmMintPoToken(bool mintPoToken) async {
    final startMs = epochMillis();
    try {
      final initialSession = innerTube.sessionSnapshot();
      final session = initialSession;
      final visitorFetch = () async {
        try {
          return initialSession.visitorData ??
              await innerTube.fetchFreshVisitorData(initialSession);
        } catch (error) {
          if (error is ZoozyCancellationException) rethrow;
          return null;
        }
      };

      // Only a provider that is ready now: a failed mint would make it refuse
      // the first real request for a while.
      bool canWarmToken() => mintPoToken && tokenProvider.capabilities.providers
          .any((it) => _prewarmTokenKinds.contains(it));

      Future<Object?>? warmToken(String? visitorData) {
        final data = visitorData;
        if (data == null || data.trim().isEmpty || !canWarmToken()) {
          return null;
        }
        return () async {
          _currentExtractionSession(session);
          try {
            final token = await withTimeoutOrNull(
              _poTokenPrefetchTimeout,
              () async {
                try {
                  return await tokenProvider.getPoTokenForKinds(
                    _prewarmVideoId,
                    data,
                    session.cookie,
                    _prewarmTokenKinds,
                  );
                } catch (error) {
                  if (error is ZoozyCancellationException) rethrow;
                  return null;
                }
              },
            );
            _currentExtractionSession(session);
            return token;
          } catch (error) {
            if (error is ZoozyCancellationException) rethrow;
            _currentExtractionSession(session);
            return null;
          }
        }();
      }

      final earlyTokenWarmup = warmToken(initialSession.visitorData);
      final awaited = <Future<void>>[];
      // Most first streams come from a client that needs neither the watch
      // page nor a token.
      if (clientDirector.usesAutomaticCatalog) {
        awaited.add(Future(() async {
          await visitorFetch();
          await prewarmWithHints(ContentHints());
        }));
      }
      final cipherInitialization = () async {
        try {
          await cipherService.initialize();
          return true;
        } catch (error) {
          if (error is ZoozyCancellationException) rethrow;
          logW(logger, _tag, 'cipher initialization failed',
              details: {'exceptionType': error.runtimeType.toString()});
          await cipherService.prewarmEjs();
          return false;
        }
      }();
      final defaultConfigFetch = () async {
        final cached =
            await _getCachedPlayerConfig(false, epochMillis());
        return (cached ??
                await _fetchPlayerConfig(
                    _prewarmVideoId, false, null, session))
            .config;
      }();
      final Future<PlayerConfig>? authenticatedConfigFetch;
      final sapisid = session.sapisid;
      if (sapisid != null && sapisid.trim().isNotEmpty) {
        authenticatedConfigFetch = () async {
          try {
            return (await _fetchPlayerConfig(_prewarmVideoId, true, null, session))
                .config;
          } catch (error) {
            if (error is ZoozyCancellationException) rethrow;
            logW(logger, _tag, 'authenticated player config prewarm failed',
                details: {'exceptionType': error.runtimeType.toString()});
            return null;
          }
        }();
      } else {
        authenticatedConfigFetch = null;
      }
      final playerWarmups = <Future<void>>[];
      for (final configFetch in [
        defaultConfigFetch,
        if (authenticatedConfigFetch != null) authenticatedConfigFetch,
      ]) {
        playerWarmups.add(() async {
          final config = await configFetch;
          _currentExtractionSession(session);
          if (config != null && config.playerUrl.trim().isNotEmpty) {
            try {
              if (await cipherInitialization) {
                await cipherService.preloadPlayerCode(config.playerUrl);
              }
            } catch (error) {
              if (error is ZoozyCancellationException) rethrow;
              logW(logger, _tag, 'player code prewarm failed',
                  details: {'exceptionType': error.runtimeType.toString()});
            }
          }
          _currentExtractionSession(session);
        }());
      }
      final configs = [
        await defaultConfigFetch,
        if (authenticatedConfigFetch != null) await authenticatedConfigFetch,
      ];
      _currentExtractionSession(session);
      final visitorFromFetch = await visitorFetch();
      final tokenWarmup = earlyTokenWarmup ??
          warmToken(visitorFromFetch ??
              configs
                  .map((config) => config.visitorData)
                  .whereType<String>()
                  .firstOrNull() ??
              null);
      if (tokenWarmup != null) await tokenWarmup;
      for (final warmup in playerWarmups) {
        await warmup;
      }
      _currentExtractionSession(session);
      awaited; // launched prewarm(hints) tasks keep running, as in Kotlin.
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      logW(logger, _tag, 'player config prewarm failed',
          details: {'exceptionType': error.runtimeType.toString()});
      await cipherService.prewarmEjs();
    }
    logD(logger, _tag, 'prewarm completed',
        details: {'elapsedMs': (epochMillis() - startMs).toString()});
  }

  @override
  Future<void> prewarmWithHints(ContentHints hints) async {
    final diagnostics = _ExtractionDiagnostics(
      this,
      maxPlayerRequests: 1,
      requestBudget: PlayerRequestBudget(
        1,
        Duration(milliseconds: _visitorCheckTimeBudgetMs),
        mayMintTokens: false,
      ),
    );
    try {
      await diagnostics.requestBudget.withinTime(() async {
        await _ensureVisitorData(diagnostics);
        final visitorData = diagnostics.session.visitorData;
        if (visitorData == null || visitorData.trim().isEmpty) return;
        await _extractWithConfig(
          videoId: _visitorCheckVideoId,
          hints: hints,
          excludedClients: const {},
          clientPlaybackNonce: generateClientPlaybackNonce(),
          playerConfig: PlayerConfig('', null, visitorData, null),
          totalStartMs: epochMillis(),
          allowCipherProcessing: false,
          diagnostics: diagnostics,
        );
      });
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      logD(logger, _tag, 'visitor check failed',
          details: {'exceptionType': error.runtimeType.toString()});
    }
  }

  // -- extract ---------------------------------------------------------------

  @override
  Future<ExtractedStream?> extract(
    String videoId,
    ContentHints hints, {
    Set<String> excludedClients = const {},
    AudioQuality audioQuality = AudioQuality.AUTO,
    String? clientPlaybackNonce,
  }) async {
    final cpn = clientPlaybackNonce ?? generateClientPlaybackNonce();
    var diagnostics = _ExtractionDiagnostics(
      this,
      maxPlayerRequests:
          hints.playbackClientOverrideId != null ? 1 : _maxPlayerRequestsPerExtraction,
      timeBudgetMs: extractionTimeBudgetMs +
          (hints.playbackClientOverrideId == 'TVHTML5_SAMSUNG'
              ? MAX_PRE_ROLL_WAIT_MS
              : 0),
    );
    try {
      final stream = await diagnostics.requestBudget.withinTime(() async {
        return diagnostics.requestBudget.withTokenScope(() async {
          try {
            return await _extractVideo(
                videoId, hints, excludedClients, audioQuality, cpn, diagnostics);
          } on StreamResolveException catch (error) {
            if (error.reason != StreamResolveExceptionReason.UNAVAILABLE ||
                hints.playbackClientOverrideId != null) {
              rethrow;
            }
            diagnostics.ensureSessionCurrent();
            String? currentId;
            try {
              currentId = await innerTube.currentMusicVideoId(videoId);
            } catch (error) {
              if (error is ZoozyCancellationException) rethrow;
              currentId = null;
            }
            if (currentId == null) rethrow;
            diagnostics.ensureSessionCurrent();
            logI(logger, _tag,
                'unavailable video replaced by its current YouTube Music ID');
            diagnostics.requestBudget.limitRemainingTo(1);
            diagnostics = _ExtractionDiagnostics(
              this,
              maxPlayerRequests: 1,
              requestBudget: diagnostics.requestBudget,
              initialSession: diagnostics.session,
            );
            return _extractVideo(
                currentId, hints, excludedClients, audioQuality, cpn, diagnostics);
          }
        });
      });
      if (_isExpired(stream?.expiresAt)) {
        throw StreamResolveException(
          StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
          'The resolved stream has expired.',
          diagnostics: diagnostics.snapshot(),
        );
      }
      return stream;
    } on PlayerRequestBudgetExhaustedException catch (error) {
      throw StreamResolveException(
        StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
        'Extraction time budget exhausted.',
        cause: error,
        diagnostics: diagnostics.snapshot(),
      );
    }
  }

  Future<ExtractedStream?> _extractVideo(
    String videoId,
    ContentHints hints,
    Set<String> excludedClients,
    AudioQuality audioQuality,
    String clientPlaybackNonce,
    _ExtractionDiagnostics diagnostics,
  ) async {
    final _TerminalCacheKey? terminalKey =
        hints.playbackClientOverrideId == null
            ? _TerminalCacheKey(
                videoId,
                innerTube.sessionSnapshot().generation,
                hints,
                audioQuality,
                excludedClients.toSet(),
              )
            : null;
    if (terminalKey != null) {
      final verdict = await _cachedTerminalVerdict(terminalKey);
      if (verdict != null) {
        _ensureSessionGeneration(terminalKey.generation);
        throw StreamResolveException(
          verdict.reason,
          verdict.reason == StreamResolveExceptionReason.AGE_RESTRICTED
              ? 'This track is age-restricted.'
              : 'This track is unavailable.',
        );
      }
    }
    final totalStart = epochMillis();
    try {
      final result = await _extractWithDiagnostics(
        videoId,
        hints,
        excludedClients,
        audioQuality,
        clientPlaybackNonce,
        totalStart,
        diagnostics,
      );
      diagnostics.ensureSessionCurrent();
      return result;
    } on PlayerRequestBudgetExhaustedException catch (error) {
      throw StreamResolveException(
        StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
        'Extraction time budget exhausted.',
        cause: error,
        diagnostics: diagnostics.snapshot(),
      );
    } on StreamResolveException catch (error) {
      if (terminalKey != null) {
        await _cacheTerminalVerdict(terminalKey, diagnostics, error.reason);
      }
      if (error.diagnostics != null) rethrow;
      throw StreamResolveException(
        error.reason,
        'Unable to resolve stream data.',
        cause: error,
        diagnostics: diagnostics.snapshot(),
      );
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      throw StreamResolveException(
        StreamResolveExceptionReason.NETWORK,
        'Unable to fetch stream data from YouTube.',
        cause: error,
        diagnostics: diagnostics.snapshot(),
      );
    }
  }

  Future<ExtractedStream?> _extractWithDiagnostics(
    String videoId,
    ContentHints hints,
    Set<String> excludedClients,
    AudioQuality audioQuality,
    String clientPlaybackNonce,
    int totalStart,
    _ExtractionDiagnostics diagnostics,
  ) async {
    logD(logger, _tag, 'stream extraction started',
        details: {'wantVideo': hints.wantVideo.toString()});

    final embeddedOverrideId = hints.playbackClientOverrideId;
    final embeddedOverride = embeddedOverrideId != null &&
        PlaybackClientCatalog.findManifest(embeddedOverrideId)
                ?.request
                .embedded ==
            true;
    if (embeddedOverride) {
      final embeddedStream = await _extractWithEmbeddedConfig(
        videoId: videoId,
        hints: hints,
        excludedClients: excludedClients,
        clientPlaybackNonce: clientPlaybackNonce,
        totalStartMs: totalStart,
        audioQuality: audioQuality,
        diagnostics: diagnostics,
      );
      if (embeddedStream != null) return embeddedStream;
      _throwExtractionFailure(diagnostics);
    }

    final authenticatedPremiumHighQuality = hints.premium &&
        audioQuality == AudioQuality.HIGH &&
        innerTube.hasSapCookieAuth();
    final overrideId = hints.playbackClientOverrideId;
    final configFreeOverride = overrideId != null &&
        PlaybackClientCatalog.findManifest(overrideId)?.isConfigFree() == true;
    final configFreeContent = hints.playbackClientOverrideId == null &&
        hints.isAgeRestricted != true &&
        hints.isUploaded != true &&
        hints.isLive != true &&
        !authenticatedPremiumHighQuality;
    // The visitor request answers in a fraction of the time the watch page
    // needs, and these clients need nothing else.
    if (configFreeOverride ||
        (configFreeContent &&
            hints.isKidsContent != true &&
            clientDirector.usesAutomaticCatalog)) {
      await _ensureVisitorData(diagnostics);
    }
    final sessionVisitorData = innerTube.sessionSnapshot().visitorData;
    final hasVisitorData = !(sessionVisitorData == null || sessionVisitorData.trim().isEmpty);
    final configFreeEligible =
        configFreeContent && (!hints.wantVideo || hasVisitorData);
    final deferConfigFree = configFreeEligible &&
        hints.isKidsContent != true &&
        !hints.sabrFirst &&
        !hasVisitorData &&
        clientDirector.includesVisitorBackedLegacy(excludedClients);

    Future<ExtractedStream?> extractConfigFree() => _extractWithConfig(
          videoId: videoId,
          hints: hints,
          excludedClients: excludedClients,
          clientPlaybackNonce: clientPlaybackNonce,
          playerConfig:
              PlayerConfig('', null, innerTube.sessionSnapshot().visitorData, null),
          totalStartMs: totalStart,
          allowCipherProcessing: false,
          audioQuality: audioQuality,
          diagnostics: diagnostics,
        );
    if (configFreeOverride && hasVisitorData) {
      final configFreeStream = await extractConfigFree();
      if (configFreeStream != null) return configFreeStream;
      // A refusal stays one with the watch page. Only an answer that still
      // needs the player script gains from it.
      final refused =
          diagnostics.failures.any((it) => it.status != 'OK') ||
              diagnostics.requestFailures.isNotEmpty;
      if (refused) _throwExtractionFailure(diagnostics);
      // The next pass reuses the answer but does not start without a request
      // left.
      diagnostics.requestBudget.allowExtraRequest();
    }
    if (configFreeEligible && !deferConfigFree) {
      final configFreeStream = await extractConfigFree();
      if (configFreeStream != null) return configFreeStream;
    }
    if (diagnostics.unavailable) _throwExtractionFailure(diagnostics);

    Future<ExtractedStream?> extractWithWatchConfig(bool useLoginCookies) async {
      try {
        return await _extractWithCachedConfig(
          videoId: videoId,
          hints: hints,
          excludedClients: excludedClients,
          clientPlaybackNonce: clientPlaybackNonce,
          useLoginCookies: useLoginCookies,
          totalStartMs: totalStart,
          audioQuality: audioQuality,
          diagnostics: diagnostics,
        );
      } catch (error) {
        if (error is ZoozyCancellationException) rethrow;
        if (error is PlayerRequestBudgetExhaustedException) rethrow;
        diagnostics.configFailure = error;
        diagnostics.recordStageFailure(
          useLoginCookies ? 'WATCH_PAGE_AUTH' : 'WATCH_PAGE',
          'config',
          error,
        );
        if (useLoginCookies) {
          logW(logger, _tag, 'authenticated watch config unavailable',
              details: {'exceptionType': error.runtimeType.toString()});
        }
        return null;
      }
    }

    final cookieFirst = hints.playbackClientOverrideId == null &&
        innerTube.hasSapCookieAuth() &&
        (authenticatedPremiumHighQuality ||
            hints.isExplicit == true ||
            hints.isAgeRestricted == true ||
            hints.isUploaded == true ||
            hints.wantVideo);
    final stream = await extractWithWatchConfig(cookieFirst);
    if (stream != null) return stream;
    if (diagnostics.unavailable) _throwExtractionFailure(diagnostics);
    if (deferConfigFree) {
      final deferred = await extractConfigFree();
      if (deferred != null) return deferred;
    }
    if (diagnostics.unavailable) _throwExtractionFailure(diagnostics);

    if (cookieFirst && !diagnostics.triedPublicConfigBeforeLogin) {
      logW(logger, _tag, 'signed-out watch config fallback');
      final signedOutConfigStream = await extractWithWatchConfig(false);
      if (signedOutConfigStream != null) return signedOutConfigStream;
    } else if (!cookieFirst && innerTube.hasSapCookieAuth()) {
      logW(logger, _tag, 'authenticated watch page retry',
          details: {'authenticated': 'true'});
      final authenticatedStream = await extractWithWatchConfig(true);
      if (authenticatedStream != null) return authenticatedStream;
    }

    if (diagnostics.unavailable) _throwExtractionFailure(diagnostics);

    // Embedded player context fallback when the regular watch-page clients
    // fail. Uploaded songs intentionally do not use this path because embedded
    // playback does not expose the user's private upload library.
    if (hints.playbackClientOverrideId == null && hints.isUploaded != true) {
      final embeddedStream = await _extractWithEmbeddedConfig(
        videoId: videoId,
        hints: hints,
        excludedClients: excludedClients,
        clientPlaybackNonce: clientPlaybackNonce,
        totalStartMs: totalStart,
        audioQuality: audioQuality,
        diagnostics: diagnostics,
      );
      if (embeddedStream != null) return embeddedStream;
    }

    if (diagnostics.unavailable) _throwExtractionFailure(diagnostics);
    final classifiedFailure =
        classifyPlayabilityFailures(diagnostics.failures);
    if (_shouldTryUnknownKidsFallback(
        diagnostics.requestBudget.withKnownAge(hints), classifiedFailure)) {
      final kidsStream = await _extractWithKidsFallback(
        videoId: videoId,
        hints: hints,
        excludedClients: excludedClients,
        clientPlaybackNonce: clientPlaybackNonce,
        totalStartMs: totalStart,
        audioQuality: audioQuality,
        diagnostics: diagnostics,
      );
      if (kidsStream != null) return kidsStream;
    }

    _throwExtractionFailure(diagnostics);
  }

  /// Best effort: without visitor data the watch page supplies it.
  Future<void> _ensureVisitorData(
      _ExtractionDiagnostics diagnostics) async {
    final sessionVisitor = diagnostics.session.visitorData;
    if (!(sessionVisitor == null || sessionVisitor.trim().isEmpty)) return;
    if (diagnostics.requestBudget.visitorUnavailable) return;
    final timeout =
        diagnostics.requestBudget.timeLeftOrNull(_visitorDataTimeout);
    if (timeout == null) return;
    String? visitorData;
    try {
      visitorData = await withTimeoutOrNull(
        timeout,
        () => innerTube.fetchFreshVisitorData(diagnostics.session),
      );
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      visitorData = null;
    }
    if (visitorData == null || visitorData.trim().isEmpty) {
      await innerTube.abandonVisitorDataFetch(diagnostics.session);
    }
    diagnostics.ensureSessionCurrent();
    if (visitorData == null || visitorData.trim().isEmpty) {
      logD(logger, _tag, 'visitor data unavailable before extraction');
    }
  }

  bool _shouldTryUnknownKidsFallback(
    ContentHints hints,
    StreamResolveExceptionReason? classifiedFailure,
  ) =>
      hints.playbackClientOverrideId == null &&
      hints.isKidsContent == null &&
      hints.isExplicit != true &&
      hints.isAgeRestricted != true &&
      hints.isLive != true &&
      hints.isUploaded != true &&
      !hints.wantVideo &&
      classifiedFailure != StreamResolveExceptionReason.AGE_RESTRICTED;

  Future<ExtractedStream?> _extractWithKidsFallback({
    required String videoId,
    required ContentHints hints,
    required Set<String> excludedClients,
    required String clientPlaybackNonce,
    required int totalStartMs,
    required AudioQuality audioQuality,
    required _ExtractionDiagnostics diagnostics,
  }) async {
    final cached = await _getCachedPlayerConfig(false, epochMillis());
    final config = cached?.config;
    if (config == null) return null;
    logD(logger, _tag, 'kids fallback attempted', details: {'fallback': 'kids'});
    final fallbackHints = hints.copy(isKidsContent: true);
    return _extractWithConfig(
      videoId: videoId,
      hints: fallbackHints,
      excludedClients: excludedClients,
      clientPlaybackNonce: clientPlaybackNonce,
      playerConfig: config,
      totalStartMs: totalStartMs,
      audioQuality: audioQuality,
      diagnostics: diagnostics,
    );
  }

  Future<ExtractedStream?> _extractWithEmbeddedConfig({
    required String videoId,
    required ContentHints hints,
    required Set<String> excludedClients,
    required String clientPlaybackNonce,
    required int totalStartMs,
    required AudioQuality audioQuality,
    required _ExtractionDiagnostics diagnostics,
  }) async {
    diagnostics.ensureSessionCurrent();
    if (diagnostics.requestBudget.remaining <= 0) return null;
    if (hints.playbackClientOverrideId == null &&
        (hints.isAgeRestricted == true ||
            diagnostics.requestBudget.ageRestricted)) {
      return null;
    }
    final configStart = epochMillis();
    final PlayerConfig? config;
    try {
      config = await configParser.fetchEmbeddedConfig(
        videoId,
        useLoginCookies: false,
      );
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      diagnostics.configFailure = error;
      diagnostics.recordStageFailure('EMBED_PAGE', 'config', error);
      logW(logger, _tag, 'embedded config unavailable',
          details: {'exceptionType': error.runtimeType.toString()});
      return null;
    }
    diagnostics.ensureSessionCurrent();
    final flags = config.encryptedHostFlags;
    if (flags == null || flags.trim().isEmpty) {
      logW(logger, _tag, 'embedded config missing encrypted host flags');
      return null;
    }
    if (config.signatureTimestamp == null) {
      logW(logger, _tag, 'embedded config missing signature timestamp');
      return null;
    }
    logD(logger, _tag, 'embedded config ready',
        details: {'elapsedMs': (epochMillis() - configStart).toString()});
    final overrideId = hints.playbackClientOverrideId;
    final embeddedOverrideId = overrideId != null &&
            PlaybackClientCatalog.findManifest(overrideId)?.request.embedded == true
        ? overrideId
        : _webEmbeddedPlayerId;
    final fallbackHints =
        hints.copy(playbackClientOverrideId: embeddedOverrideId);
    return _extractWithConfig(
      videoId: videoId,
      hints: fallbackHints,
      excludedClients: excludedClients,
      clientPlaybackNonce: clientPlaybackNonce,
      playerConfig: config,
      totalStartMs: totalStartMs,
      audioQuality: audioQuality,
      diagnostics: diagnostics,
    );
  }

  Never _throwExtractionFailure(_ExtractionDiagnostics diagnostics) {
    diagnostics.requestBudget.timeLeft(_forever);
    if (!diagnostics.sawPlayableResponse) {
      final reason = classifyPlayabilityFailures(diagnostics.failures);
      if (reason != null) {
        throw StreamResolveException(
          reason,
          reason == StreamResolveExceptionReason.AGE_RESTRICTED
              ? 'This track is age-restricted.'
              : 'This track is unavailable.',
          diagnostics: diagnostics.snapshot(),
        );
      }
    }
    final requestFailure = diagnostics.requestFailures.isNotEmpty
        ? diagnostics.requestFailures.last
        : (diagnostics.configFailure != null && !diagnostics.sawPlayableResponse
            ? diagnostics.configFailure
            : null);
    if (requestFailure != null) {
      throw StreamResolveException(
        StreamResolveExceptionReason.NETWORK,
        'Unable to fetch stream data from YouTube.',
        cause: requestFailure,
        diagnostics: diagnostics.snapshot(),
      );
    }
    throw StreamResolveException(
      StreamResolveExceptionReason.NO_PLAYABLE_STREAM,
      'No playable stream found for this track.',
      diagnostics: diagnostics.snapshot(),
    );
  }

  Future<ExtractedStream?> _extractWithCachedConfig({
    required String videoId,
    required ContentHints hints,
    required Set<String> excludedClients,
    required String clientPlaybackNonce,
    required bool useLoginCookies,
    required int totalStartMs,
    AudioQuality audioQuality = AudioQuality.AUTO,
    required _ExtractionDiagnostics diagnostics,
    TvBearerCredential? tvBearerCredential,
  }) async {
    diagnostics.ensureSessionCurrent();
    final nowMs = epochMillis();
    _CachedPlayerConfig? cachedConfig =
        await _getCachedPlayerConfig(useLoginCookies, nowMs);
    cachedConfig ??= useLoginCookies &&
            !(diagnostics.session.visitorData == null ||
                diagnostics.session.visitorData!.trim().isEmpty)
        ? await _getCachedPlayerConfig(false, nowMs)
        : null;
    if (cachedConfig != null &&
        useLoginCookies &&
        cachedConfig.usedLoginCookies == false &&
        !(diagnostics.session.visitorData == null ||
            diagnostics.session.visitorData!.trim().isEmpty)) {
      diagnostics.triedPublicConfigBeforeLogin = true;
    }
    if (cachedConfig != null) {
      diagnostics.usedAuthenticatedWatchPage =
          diagnostics.usedAuthenticatedWatchPage ||
              cachedConfig.usedLoginCookies;
      final cacheAgeMs = nowMs - cachedConfig.cachedAtMs;
      logD(logger, _tag, 'watch page cache hit', details: {
        'authenticated': cachedConfig.usedLoginCookies.toString(),
        'ageMs': cacheAgeMs.toString(),
      });
      final nonGatePassesBefore = diagnostics.nonGatePasses;
      final failuresBefore = diagnostics.failures.length;
      ExtractedStream? cachedStream;
      try {
        cachedStream = await _extractWithConfig(
          videoId: videoId,
          hints: hints,
          excludedClients: excludedClients,
          clientPlaybackNonce: clientPlaybackNonce,
          playerConfig: cachedConfig.config,
          totalStartMs: totalStartMs,
          audioQuality: audioQuality,
          diagnostics: diagnostics,
          tvBearerCredential: tvBearerCredential,
        );
      } catch (error) {
        if (error is ZoozyCancellationException) rethrow;
        if (error is PlayerRequestBudgetExhaustedException) rethrow;
        if (!useLoginCookies ||
            cachedConfig.usedLoginCookies ||
            error is PlayerRequestBudgetExhaustedException) {
          rethrow;
        }
        diagnostics.requestFailures.add(error);
        cachedStream = null;
      }
      if (cachedStream != null) return cachedStream;
      if (diagnostics.failures.length > failuresBefore &&
          diagnostics.nonGatePasses == nonGatePassesBefore) {
        return null;
      }
      logW(logger, _tag, 'watch page cache unusable',
          details: {'authenticated': useLoginCookies.toString()});
    }

    final configStart = epochMillis();
    if (diagnostics.requestBudget.remaining <= 0) return null;
    diagnostics.ensureSessionCurrent();
    final freshCachedConfig = await _fetchPlayerConfig(
        videoId, useLoginCookies, cachedConfig, diagnostics.session);
    diagnostics.ensureSessionCurrent();
    diagnostics.usedAuthenticatedWatchPage =
        diagnostics.usedAuthenticatedWatchPage ||
            freshCachedConfig.usedLoginCookies;
    logD(logger, _tag, 'watch page config ready', details: {
      'fetched': (!identical(freshCachedConfig, cachedConfig)).toString(),
      'authenticated': freshCachedConfig.usedLoginCookies.toString(),
      'elapsedMs': (epochMillis() - configStart).toString(),
    });
    return _extractWithConfig(
      videoId: videoId,
      hints: hints,
      excludedClients: excludedClients,
      clientPlaybackNonce: clientPlaybackNonce,
      playerConfig: freshCachedConfig.config,
      totalStartMs: totalStartMs,
      audioQuality: audioQuality,
      diagnostics: diagnostics,
      tvBearerCredential: tvBearerCredential,
    );
  }

  Future<_CachedPlayerConfig> _fetchPlayerConfig(
    String videoId,
    bool useLoginCookies,
    _CachedPlayerConfig? unusableConfig,
    InnerTube.SessionSnapshot requestSession,
  ) =>
      _playerConfigFetchMutexes[useLoginCookies]!.lock(() async {
        _currentExtractionSession(requestSession);
        _CachedPlayerConfig? early;
        await _playerConfigCacheMutex.lock(() async {
          if (unusableConfig != null &&
              identical(_playerConfigCache[useLoginCookies], unusableConfig)) {
            _playerConfigCache.remove(useLoginCookies);
          }
          early = _getCachedPlayerConfigLocked(useLoginCookies, epochMillis());
        });
        if (early != null) return early!;
        final expectedIdentity = _configIdentity(useLoginCookies);
        final config = await configParser.fetchConfig(
          videoId,
          useLoginCookies: useLoginCookies,
        );
        _currentExtractionSession(requestSession);
        await _playerConfigCacheMutex.lock(() async {
          if (_configIdentity(useLoginCookies) != expectedIdentity) {
            throw ZoozyCancellationException('InnerTube session changed');
          }
          if (!useLoginCookies) {
            _persistPlayerBootstrapLocked(config, expectedIdentity);
          }
          _cachePlayerConfig(useLoginCookies, config, expectedIdentity);
        });
        return _playerConfigCache[useLoginCookies]!;
      });

  Future<_CachedPlayerConfig?> _getCachedPlayerConfig(
    bool useLoginCookies,
    int nowMs,
  ) async {
    final cached = await _playerConfigCacheMutex
        .lock(() => _getCachedPlayerConfigLocked(useLoginCookies, nowMs));
    if (cached != null) return cached;
    if (!useLoginCookies) return _restorePlayerBootstrap(nowMs);
    return null;
  }

  _CachedPlayerConfig? _getCachedPlayerConfigLocked(
    bool useLoginCookies,
    int nowMs,
  ) {
    final cached = _playerConfigCache[useLoginCookies];
    if (cached == null) return null;
    if (cached.identity != _configIdentity(useLoginCookies)) {
      _playerConfigCache.remove(useLoginCookies);
      return null;
    }
    if (nowMs - cached.cachedAtMs <= _playerConfigCacheTtlMs) return cached;

    _playerConfigCache.remove(useLoginCookies);
    return null;
  }

  _CachedPlayerConfig _cachePlayerConfig(
    bool useLoginCookies,
    PlayerConfig config,
    _ConfigIdentity identity,
  ) {
    final value = _CachedPlayerConfig(
      config,
      epochMillis(),
      identity,
      useLoginCookies,
    );
    _playerConfigCache[useLoginCookies] = value;
    return value;
  }

  Future<ExtractedStream?> _extractWithConfig({
    required String videoId,
    required ContentHints hints,
    required Set<String> excludedClients,
    required String clientPlaybackNonce,
    required PlayerConfig playerConfig,
    required int totalStartMs,
    bool allowCipherProcessing = true,
    AudioQuality audioQuality = AudioQuality.AUTO,
    required _ExtractionDiagnostics diagnostics,
    TvBearerCredential? tvBearerCredential,
  }) async {
    Future<void>? preparation;
    try {
      return await _extractWithPreparedCipher(
        videoId: videoId,
        hints: hints,
        excludedClients: excludedClients,
        clientPlaybackNonce: clientPlaybackNonce,
        playerConfig: playerConfig,
        totalStartMs: totalStartMs,
        allowCipherProcessing: allowCipherProcessing,
        audioQuality: audioQuality,
        diagnostics: diagnostics,
        tvBearerCredential: tvBearerCredential,
        prepareCipher: () {
          // A video that another client reported as gone rarely gets as far as
          // needing the megabyte-sized script.
          final likelyGone =
              diagnostics.failures.any((it) => it.status == 'ERROR');
          if (allowCipherProcessing &&
              playerConfig.playerUrl.trim().isNotEmpty &&
              preparation == null &&
              !likelyGone) {
            preparation = Future(() async {
              try {
                await cipherService.preloadPlayerCode(playerConfig.playerUrl);
              } catch (_) {
                // Speculative preparation must not prevent a direct response or
                // fallback. Dart futures cannot be cancelled the way Kotlin
                // cancels the preparation Job; failures are swallowed.
              }
            });
          }
        },
      );
    } finally {
      // Kotlin cancels the speculative preparation Job; a started Dart future
      // runs to completion but ignores failures.
      preparation = null;
    }
  }

  Future<ExtractedStream?> _extractWithPreparedCipher({
    required String videoId,
    required ContentHints hints,
    required Set<String> excludedClients,
    required String clientPlaybackNonce,
    required PlayerConfig playerConfig,
    required int totalStartMs,
    required bool allowCipherProcessing,
    required AudioQuality audioQuality,
    required _ExtractionDiagnostics diagnostics,
    required TvBearerCredential? tvBearerCredential,
    required void Function() prepareCipher,
  }) async {
    diagnostics.ensureSessionCurrent();
    if (diagnostics.requestBudget.remaining <= 0) return null;
    logD(logger, _tag, 'player extraction pass', details: {
      'signatureTimestamp': (playerConfig.signatureTimestamp != null).toString(),
      'visitorDataPresent':
          (!(playerConfig.visitorData == null || playerConfig.visitorData!.trim().isEmpty))
              .toString(),
    });

    final playerStart = epochMillis();
    final PlayerResponseBatch batch = await clientDirector.fetchPlayerResponses(
      videoId: videoId,
      playerConfig: playerConfig,
      hints: hints,
      excludedClients: excludedClients,
      acceptCipherOnlyResponse: allowCipherProcessing,
      directAudioOnlyClients: !allowCipherProcessing,
      wantVideo: hints.wantVideo,
      premiumHighQuality: hints.premium && audioQuality == AudioQuality.HIGH,
      requestBudget: diagnostics.requestBudget,
      tvBearerCredential: tvBearerCredential,
      prepareCipher: prepareCipher,
    );
    diagnostics.ensureSessionCurrent();
    if (!batch.onlyBootstrapIndependentFailures) diagnostics.nonGatePasses++;
    if (batch.onlyUnavailableFailures) diagnostics.unavailable = true;
    diagnostics.failures.addAll(batch.failures);
    diagnostics.requestFailures.addAll(batch.requestFailures);
    diagnostics.attempts.addAll(batch.attempts);
    final results = batch.playableResponses;
    if (results.isNotEmpty) diagnostics.sawPlayableResponse = true;
    logD(logger, _tag, 'player responses received', details: {
      'count': results.length.toString(),
      'elapsedMs': (epochMillis() - playerStart).toString(),
    });
    if (results.isEmpty) {
      logW(logger, _tag, 'no playable clients');
      return null;
    }

    final pendingResults = List<ClientResult>.from(results);
    final preRollWaitedProfiles = <String>{};
    while (pendingResults.isNotEmpty) {
      final result = pendingResults.removeAt(0);
      final response = result.response;
      final requireBoundedRange = requiresBoundedMediaRange(result.clientName);
      final streamingData = response.streamingData;
      if (streamingData == null) {
        logW(logger, _tag, 'response missing streaming data',
            details: {'client': result.clientName});
        continue;
      }
      final playbackTracking = result.bearerAuthenticated
          ? null
          : _toPlaybackTrackingData(response.playbackTracking, clientPlaybackNonce);

      final allFormats = [
        ...(streamingData.formats ?? const []),
        ...streamingData.adaptiveFormats,
      ];
      final availableVideoHeights = allFormats
          .where((format) => hints.allowWebmVideo || !_isWebm(format))
          .map((format) =>
              format.width != null && (format.height ?? 0) > 0
                  ? format.height
                  : null)
          .whereType<int>()
          .toSet()
          .toList()
        ..sort();

      final isLive = response.videoDetails?.isLiveContent == true;

      if (result.useSabr &&
          !(hints.allowHls && offersLiveOnlyAsPlaylist(response))) {
        if (!hints.allowSabr) {
          logD(logger, _tag, 'SABR client skipped by request',
              details: {'client': result.clientName});
          continue;
        }
        final audioFormat = selectBestAudioFormat(
          allFormats.where((it) => isSabrAudioCandidate(response, it)).toList(),
          audioQuality: audioQuality,
          requireUrl: false,
        );
        if (audioFormat == null) {
          logD(logger, _tag, 'SABR response missing audio format',
              details: {'client': result.clientName});
          continue;
        }
        final videoFormat = hints.wantVideo
            ? selectBestVideoFormat(
                _preferredVideoFormats(result, hints, requireUrl: false, validateUrls: false)
                    .where((it) =>
                        it.itag > 0 &&
                        (int.tryParse(it.lastModified ?? '') ?? 0) > 0)
                    .toList(),
                requireUrl: false,
                maxHeight: hints.maxVideoHeight ?? 2160,
              )
            : null;
        if (hints.wantVideo && videoFormat == null) {
          logD(logger, _tag, 'SABR response missing video format',
              details: {'client': result.clientName});
          continue;
        }
        final rawSabrUrl = streamingData.serverAbrStreamingUrl;
        // Validate the bootstrap (duration, format identities, bounded config)
        // before paying for any n transform.
        SabrBootstrap? untransformedBootstrap;
        Object? bootstrapError;
        try {
          untransformedBootstrap = toSabrBootstrap(
            response,
            clientId: result.clientId,
            clientVersion: result.clientVersion,
            audioFormat: audioFormat,
            poToken: result.streamingDataPoToken,
            requestUserAgent: result.userAgent,
            requestOrigin: sabrRequestOrigin(result.clientName),
            videoFormat: videoFormat,
            allowWebmVideo: hints.allowWebmVideo,
          ).copy(tokenVisitorData: result.visitorData);
          bootstrapError = null as Object?;
        } catch (error) {
          untransformedBootstrap = null;
          bootstrapError = error;
        }
        if (untransformedBootstrap == null) {
          logW(logger, _tag, 'SABR bootstrap rejected', details: {
            'client': result.clientName,
            'exceptionType':
                bootstrapError?.runtimeType.toString() ?? 'unknown',
          });
          continue;
        }
        final rawHasN = rawSabrUrl != null && _hasNParameter(rawSabrUrl);
        if (rawHasN && !allowCipherProcessing) {
          logD(logger, _tag, 'SABR transform deferred',
              details: {'client': result.clientName});
          continue;
        }
        final String? processedSabrUrl;
        if (rawHasN) {
          final processed = await _processFormats(
            playerUrl: playerConfig.playerUrl,
            formats: [
              audioFormat.copy(
                url: rawSabrUrl,
                signatureCipher: null,
                cipher: null,
              ),
            ],
            diagnostics: diagnostics,
            result: result,
          );
          processedSabrUrl = processed.isEmpty ? null : processed.first.url;
        } else {
          processedSabrUrl = rawSabrUrl;
        }
        if (rawHasN && processedSabrUrl == null) {
          logW(logger, _tag, 'SABR endpoint rejected',
              details: {'client': result.clientName});
          continue;
        }
        // The transformed URL is validated again: checking only the original
        // would not cover the rewrite.
        final String trackedSabrUrl;
        try {
          trackedSabrUrl =
              requireAllowedSabrUrl(appendClientPlaybackNonce(processedSabrUrl!, clientPlaybackNonce));
        } catch (_) {
          continue;
        }
        final bootstrap =
            untransformedBootstrap.copy(serverAbrStreamingUrl: trackedSabrUrl);
        final expiresAt = _streamExpiry(result, [trackedSabrUrl]);
        if (_isExpired(expiresAt)) continue;
        logI(logger, _tag, 'SABR stream selected',
            details: {'client': result.clientName, 'profile': result.profileId});
        final sabrStream = _withResponseMetadata(
          ExtractedStream(
            videoId: videoId,
            audioUrl: 'sabr://$videoId',
            headers: const {},
            loudnessDb: response.playerConfig?.audioConfig?.loudnessDb ??
                audioFormat.loudnessDb,
            expiresAt: expiresAt,
            contentLengthBytes: audioFormat.contentLength,
            itag: audioFormat.itag,
            mimeType: audioFormat.mimeType.substringBefore(';').trim(),
            codecs: _extractCodecs(audioFormat.mimeType),
            bitrate: audioFormat.bitrate,
            sampleRate: audioFormat.audioSampleRate,
            clientName: result.clientName,
            profileId: result.profileId,
            requireBoundedRange: false,
            rangeChunkSizeBytes: _defaultBoundedRangeChunkBytes,
            playbackTracking: playbackTracking,
            streamDiagnostics: diagnostics.snapshot(),
            videoUrl: videoFormat != null ? 'sabr-video://$videoId' : null,
            videoWidth: videoFormat?.width,
            videoHeight: videoFormat?.height,
            videoMimeType:
                videoFormat?.mimeType.substringBefore(';').trim(),
            videoCodecs:
                videoFormat == null ? null : _extractCodecs(videoFormat.mimeType),
            videoBitrate: videoFormat?.bitrate,
            videoItag: videoFormat?.itag,
            videoContentLengthBytes: videoFormat?.contentLength,
            sabrBootstrap: bootstrap,
            sabrVideoBootstrap: videoFormat != null ? bootstrap : null,
            availableVideoHeights: availableVideoHeights,
          ),
          response,
        );
        diagnostics.ensureSessionCurrent();
        return sabrStream;
      }

      final hlsManifestUrl = _withPoToken(
        streamingData.hlsManifestUrl,
        result.streamingDataPoToken,
      );
      final hlsUrl = hlsManifestUrl == null
          ? null
          : appendHlsClientPlaybackNonce(hlsManifestUrl, clientPlaybackNonce);
      final hasAnyVideoFormat = allFormats.any((it) => it.width != null);
      final needsVideoButNoVideoFormats = hints.wantVideo && !hasAnyVideoFormat;

      if (hlsUrl != null &&
          hlsUrl.trim().isNotEmpty &&
          hints.allowHls &&
          isAllowedHlsUrl(hlsUrl) &&
          !_isExpired(_streamExpiry(result, [hlsUrl])) &&
          (isLive ||
              allFormats.isEmpty ||
              needsVideoButNoVideoFormats ||
              result.clientName == 'TVHTML5_SIMPLY' ||
              (requireBoundedRange && !hints.allowBoundedRange))) {
        logI(logger, _tag, 'HLS stream selected',
            details: {'client': result.clientName, 'profile': result.profileId});
        return _withResponseMetadata(
          ExtractedStream(
            videoId: videoId,
            audioUrl: hlsUrl,
            headers: _buildHeaders(
              diagnostics,
              result.clientName,
              result.userAgent,
              hlsUrl,
              hints.isUploaded == true && !result.bearerAuthenticated,
            ),
            loudnessDb: response.playerConfig?.audioConfig?.loudnessDb,
            expiresAt: _streamExpiry(result, [hlsUrl]),
            contentLengthBytes: null,
            itag: 96,
            mimeType: 'application/x-mpegURL',
            codecs: null,
            bitrate: null,
            sampleRate: null,
            clientName: result.clientName,
            profileId: result.profileId,
            requireBoundedRange: false,
            useRangeChunks: false,
            rangeChunkSizeBytes: mediaRangeChunkSize(result.clientName),
            playbackTracking: playbackTracking,
            streamDiagnostics: diagnostics.snapshot(),
          ),
          response,
        );
      }

      if (requireBoundedRange && !hints.allowBoundedRange) {
        logD(logger, _tag, 'bounded-range client skipped by request',
            details: {'client': result.clientName});
        continue;
      }

      final profileManifestId =
          PlaybackClientCatalog.manifestIdFromProfileId(result.profileId);
      final progressiveOnly = profileManifestId != null &&
          PlaybackClientCatalog.findManifest(profileManifestId)
                  ?.isProgressiveOnly() ==
              true;
      if (progressiveOnly) {
        final progressive = (streamingData.formats ?? const [])
            .where((format) =>
                carriesProgressiveAudio(format) &&
                _hasUsableMediaUrl(format, result) &&
                !(format.url != null && _hasNParameter(format.url!)))
            .toList()
            .maxByOrNull((format) => format.bitrate);
        if (!hints.allowProgressive || hints.wantVideo || progressive == null) {
          logD(logger, _tag, 'progressive client skipped',
              details: {'client': result.clientName});
          continue;
        }
        final progressiveUrl =
            appendClientPlaybackNonce(progressive.url!, clientPlaybackNonce);
        final expiresAt = _streamExpiry(result, [progressiveUrl]);
        if (_isExpired(expiresAt)) continue;
        logI(logger, _tag, 'progressive stream selected',
            details: {'client': result.clientName, 'profile': result.profileId});
        return _withResponseMetadata(
          ExtractedStream(
            videoId: videoId,
            audioUrl: progressiveUrl,
            headers: _buildHeaders(
              diagnostics,
              result.clientName,
              result.userAgent,
              progressiveUrl,
              hints.isUploaded == true && !result.bearerAuthenticated,
            ),
            loudnessDb: response.playerConfig?.audioConfig?.loudnessDb ??
                progressive.loudnessDb,
            expiresAt: expiresAt,
            contentLengthBytes: progressive.contentLength,
            itag: progressive.itag,
            mimeType: progressive.mimeType.substringBefore(';').trim(),
            codecs: _extractCodecs(progressive.mimeType),
            bitrate: progressive.bitrate,
            sampleRate: progressive.audioSampleRate,
            clientName: result.clientName,
            profileId: result.profileId,
            requireBoundedRange: false,
            useRangeChunks: false,
            rangeChunkSizeBytes: mediaRangeChunkSize(result.clientName),
            playbackTracking: playbackTracking,
            streamDiagnostics: diagnostics.snapshot(),
            availableVideoHeights: availableVideoHeights,
          ),
          response,
        );
      }

      final selectableFormats = allFormats
          .where((it) =>
              it.url == null ||
              it.url!.trim().isEmpty ||
              _hasUsableMediaUrl(it, result))
          .toList();
      final directAudioItags = selectableFormats
          .where((it) => it.width == null && !(it.url == null || it.url!.trim().isEmpty))
          .map((it) => it.itag)
          .toSet();

      logD(logger, _tag, 'format inventory',
          details: {'client': result.clientName, 'formatCount': allFormats.length.toString()});

      final directAudioFormats = selectableFormats
          .where((it) =>
              it.width == null &&
              !(it.url == null || it.url!.trim().isEmpty) &&
              directAudioItags.contains(it.itag))
          .toList();
      final directFastPathCandidate =
          selectBestAudioFormat(directAudioFormats, audioQuality: audioQuality);
      final bestAvailableAudioFormat = selectBestAudioFormat(
        selectableFormats
            .where((format) => format.isAudio &&
                (!(format.url == null || format.url!.trim().isEmpty) ||
                    !(format.signatureCipher == null ||
                        format.signatureCipher!.trim().isEmpty) ||
                    !(format.cipher == null || format.cipher!.trim().isEmpty)))
            .toList(),
        audioQuality: audioQuality,
        requireUrl: false,
      );
      final directAudioIsBest =
          identical(directFastPathCandidate, bestAvailableAudioFormat);
      final wantVideo = hints.wantVideo;
      final directVideoFormats = wantVideo
          ? _preferredVideoFormats(result, hints, requireUrl: true)
          : const <models.PlayerResponse.StreamingData.Format>[];
      final preferredDirectVideo = selectBestVideoFormat(directVideoFormats,
          maxHeight: hints.maxVideoHeight ?? 2160);
      final directFastPathVideo = (preferredDirectVideo != null &&
                  _hasReadyVideoUrl(preferredDirectVideo))
              ? preferredDirectVideo
              : selectBestVideoFormat(
                  directVideoFormats
                      .where((it) =>
                          it.height == preferredDirectVideo?.height &&
                          _hasReadyVideoUrl(it))
                      .toList(),
                  maxHeight: hints.maxVideoHeight ?? 2160,
                ) ??
              preferredDirectVideo;
      final preferredAvailableVideo = wantVideo
          ? selectBestVideoFormat(
              _preferredVideoFormats(result, hints, requireUrl: false),
              requireUrl: false,
              maxHeight: hints.maxVideoHeight ?? 2160,
            )
          : null;
      final directVideoIsBest =
          directFastPathVideo?.height == preferredAvailableVideo?.height;
      if (directFastPathCandidate != null &&
          directAudioIsBest &&
          (!wantVideo || (directFastPathVideo != null && directVideoIsBest))) {
        final directUrl = appendClientPlaybackNonce(
          _withPoToken(
              directFastPathCandidate.url ?? '', result.streamingDataPoToken),
          clientPlaybackNonce,
        );
        if (!_isAllowedMediaUrl(directUrl)) continue;
        final directVideoUrl = directFastPathVideo?.url == null
            ? null
            : _withPoToken(directFastPathVideo!.url!, result.streamingDataPoToken);
        final directVideoUrlWithNonce = directVideoUrl == null
            ? null
            : appendClientPlaybackNonce(directVideoUrl, clientPlaybackNonce);
        if (wantVideo &&
            (directVideoUrlWithNonce == null ||
                directVideoUrlWithNonce.trim().isEmpty ||
                !_isAllowedMediaUrl(directVideoUrlWithNonce))) {
          continue;
        }
        // Fast path: if the selected URLs are already playback-ready, skip
        // cipher/ejs work.
        if (!_hasNParameter(directUrl) &&
            !(directVideoUrlWithNonce != null &&
                _hasNParameter(directVideoUrlWithNonce))) {
          final expiresAt =
              _streamExpiry(result, [directUrl, directVideoUrlWithNonce]);
          if (_isExpired(expiresAt)) continue;
          final directHeaders = _buildHeaders(
            diagnostics,
            result.clientName,
            result.userAgent,
            directUrl,
            hints.isUploaded == true && !result.bearerAuthenticated,
          );
          final (contentLength, videoContentLength) =
              await _resolveAudioAndVideoContentLengths(
            audioContentLength: directFastPathCandidate.contentLength,
            audioUrl: directUrl,
            videoContentLength:
                wantVideo ? directFastPathVideo?.contentLength : null,
            videoUrl: wantVideo ? directVideoUrlWithNonce : null,
            headers: directHeaders,
            requireBoundedRange: requireBoundedRange,
            requestBudget: diagnostics.requestBudget,
          );
          if (requireBoundedRange && contentLength == null) {
            logD(logger, _tag, 'bounded media skipped',
                details: {'client': result.clientName});
            continue;
          }
          if (requireBoundedRange && wantVideo && videoContentLength == null) {
            logD(logger, _tag, 'bounded video skipped',
                details: {'client': result.clientName});
            continue;
          }
          final totalElapsed = epochMillis() - totalStartMs;
          logI(logger, _tag, 'direct stream selected', details: {
            'client': result.clientName,
            'profile': result.profileId,
            'elapsedMs': totalElapsed.toString(),
            'boundedRange': requireBoundedRange.toString(),
          });

          if (result.profileId.substringBefore('__') == 'TVHTML5_SAMSUNG' &&
              preRollWaitedProfiles.add(result.profileId)) {
            await Future<void>.delayed(
                Duration(milliseconds: response.preRollWaitMs()));
          }
          if (_isExpired(expiresAt)) {
            pendingResults.insert(0, result);
            continue;
          }

          return _withResponseMetadata(
            ExtractedStream(
              videoId: videoId,
              audioUrl: directUrl,
              headers: directHeaders,
              loudnessDb: response.playerConfig?.audioConfig?.loudnessDb ??
                  directFastPathCandidate.loudnessDb,
              expiresAt: expiresAt,
              contentLengthBytes: contentLength,
              itag: directFastPathCandidate.itag,
              mimeType: directFastPathCandidate.mimeType.substringBefore(';').trim(),
              codecs: _extractCodecs(directFastPathCandidate.mimeType),
              bitrate: directFastPathCandidate.bitrate,
              sampleRate: directFastPathCandidate.audioSampleRate,
              clientName: result.clientName,
              profileId: result.profileId,
              requireBoundedRange: requireBoundedRange,
              useRangeChunks: usesChunkedMediaRanges(result.clientName),
              rangeChunkSizeBytes: mediaRangeChunkSize(result.clientName),
              playbackTracking: playbackTracking,
              streamDiagnostics: diagnostics.snapshot(),
              videoUrl: directVideoUrlWithNonce,
              videoWidth: directFastPathVideo?.width,
              videoHeight: directFastPathVideo?.height,
              videoMimeType:
                  directFastPathVideo?.mimeType.substringBefore(';').trim(),
              videoCodecs: directFastPathVideo == null
                  ? null
                  : _extractCodecs(directFastPathVideo.mimeType),
              videoBitrate: directFastPathVideo?.bitrate,
              videoItag: directFastPathVideo?.itag,
              videoContentLengthBytes: videoContentLength,
              availableVideoHeights: availableVideoHeights,
            ),
            response,
          );
        }
      }

      if (!allowCipherProcessing) {
        logD(logger, _tag, 'cipher pass deferred',
            details: {'client': result.clientName});
        continue;
      }

      final cipherStart = epochMillis();
      final rawAudioFormats =
          selectableFormats.where((it) => it.width == null).toList();
      final preferredRawAudioFormat = selectBestAudioFormat(rawAudioFormats,
          audioQuality: audioQuality, requireUrl: false);
      final audioFormatsForCipher = preferredRawAudioFormat != null
          ? [preferredRawAudioFormat]
          : rawAudioFormats;
      final rawVideoFormats = hints.wantVideo
          ? _preferredVideoFormats(result, hints, requireUrl: false)
          : const <models.PlayerResponse.StreamingData.Format>[];
      final preferredRawVideoFormat = selectBestVideoFormat(rawVideoFormats,
          requireUrl: false, maxHeight: hints.maxVideoHeight ?? 2160);
      final rawVideoFallback = preferredRawVideoFormat != null &&
              _hasReadyVideoUrl(preferredRawVideoFormat)
          ? null
          : selectBestVideoFormat(
              rawVideoFormats
                  .where((it) =>
                      it.itag != preferredRawVideoFormat?.itag &&
                      (it.height ?? 0) <= (hints.maxVideoHeight ?? 2160) &&
                      _hasReadyVideoUrl(it))
                  .toList(),
              maxHeight: hints.maxVideoHeight ?? 2160,
            );
      final rawVideoCandidates = [
        if (preferredRawVideoFormat != null) preferredRawVideoFormat,
        if (rawVideoFallback != null) rawVideoFallback,
      ];
      final formatsForCipher = [...audioFormatsForCipher, ...rawVideoCandidates];
      var processedFormats = await _processFormats(
        playerUrl: playerConfig.playerUrl,
        formats: formatsForCipher,
        diagnostics: diagnostics,
        result: result,
      );
      var processedVideoFormats =
          processedFormats.where((it) => it.width != null).toList();
      models.PlayerResponse.StreamingData.Format? processedVideoFormat;
      for (final candidate in rawVideoCandidates) {
        final found = processedVideoFormats.firstWhereOrNull((it) =>
            it.itag == candidate.itag && _hasUsableMediaUrl(it, result));
        if (found != null) {
          processedVideoFormat = found;
          break;
        }
      }
      if (hints.wantVideo &&
          processedVideoFormat == null &&
          rawVideoCandidates.length != rawVideoFormats.length) {
        processedVideoFormats = (await _processFormats(playerConfig.playerUrl,
                rawVideoFormats, diagnostics, result))
            .where((it) => it.width != null && _hasUsableMediaUrl(it, result))
            .toList();
        processedVideoFormat = selectBestVideoFormat(processedVideoFormats,
            maxHeight: hints.maxVideoHeight ?? 2160);
      }
      logD(logger, _tag, 'cipher processing completed', details: {
        'client': result.clientName,
        'requestedCount': formatsForCipher.length.toString(),
        'processedCount': processedFormats.length.toString(),
        'elapsedMs': (epochMillis() - cipherStart).toString(),
      });

      var audioFormats =
          processedFormats.where((it) => it.isAudio).toList();
      var usableAudioFormats =
          audioFormats.where((it) => _hasUsableMediaUrl(it, result)).toList();
      var audioFormat =
          selectBestAudioFormat(usableAudioFormats, audioQuality: audioQuality);

      if (audioFormat == null &&
          audioFormatsForCipher.length != rawAudioFormats.length) {
        final fallbackCipherStart = epochMillis();
        processedFormats = await _processFormats(
          playerUrl: playerConfig.playerUrl,
          formats: rawAudioFormats,
          diagnostics: diagnostics,
          result: result,
        );
        logD(logger, _tag, 'cipher fallback completed', details: {
          'client': result.clientName,
          'processedCount': processedFormats.length.toString(),
          'elapsedMs': (epochMillis() - fallbackCipherStart).toString(),
        });
        audioFormats = processedFormats;
        usableAudioFormats =
            audioFormats.where((it) => _hasUsableMediaUrl(it, result)).toList();
        audioFormat =
            selectBestAudioFormat(usableAudioFormats, audioQuality: audioQuality);
      }

      if (processedVideoFormat != null &&
          !_hasUsableMediaUrl(processedVideoFormat, result)) {
        processedVideoFormat = selectBestVideoFormat(
          processedVideoFormats
              .where((it) => _hasUsableMediaUrl(it, result))
              .toList(),
          maxHeight: hints.maxVideoHeight ?? 2160,
        );
      }

      if (audioFormat == null) {
        final totalAudio = audioFormats.length;
        final audioWithUrl = usableAudioFormats.length;
        final directAudioWithUrl =
            usableAudioFormats.where((it) => directAudioItags.contains(it.itag)).length;
        logD(logger, _tag, 'audio candidate unavailable', details: {
          'client': result.clientName,
          'totalCount': totalAudio.toString(),
          'urlCount': audioWithUrl.toString(),
          'directCount': directAudioWithUrl.toString(),
        });
        continue;
      }

      final url = appendClientPlaybackNonce(
        _withPoToken(audioFormat.url ?? '', result.streamingDataPoToken),
        clientPlaybackNonce,
      );
      if (url.trim().isEmpty) {
        logD(logger, _tag, 'selected audio candidate unavailable',
            details: {'client': result.clientName});
        continue;
      }
      if (!_isAllowedMediaUrl(url)) continue;
      final videoUrl = processedVideoFormat?.url == null
          ? null
          : appendClientPlaybackNonce(
              _withPoToken(processedVideoFormat!.url!, result.streamingDataPoToken),
              clientPlaybackNonce,
            );
      if (hints.wantVideo &&
          (videoUrl == null ||
              videoUrl.trim().isEmpty ||
              !_isAllowedMediaUrl(videoUrl))) {
        logD(logger, _tag, 'video candidate unavailable',
            details: {'client': result.clientName});
        continue;
      }
      final expiresAt = _streamExpiry(result, [url, videoUrl]);
      if (_isExpired(expiresAt)) continue;
      final directHeaders = _buildHeaders(
        diagnostics,
        result.clientName,
        result.userAgent,
        url,
        hints.isUploaded == true && !result.bearerAuthenticated,
      );
      final (contentLength, videoContentLength) =
          await _resolveAudioAndVideoContentLengths(
        audioContentLength: audioFormat.contentLength,
        audioUrl: url,
        videoContentLength: hints.wantVideo ? processedVideoFormat?.contentLength : null,
        videoUrl: hints.wantVideo ? videoUrl : null,
        headers: directHeaders,
        requireBoundedRange: requireBoundedRange,
        requestBudget: diagnostics.requestBudget,
      );
      if (requireBoundedRange && contentLength == null) {
        logD(logger, _tag, 'bounded media skipped',
            details: {'client': result.clientName});
        continue;
      }
      if (requireBoundedRange && hints.wantVideo && videoContentLength == null) {
        logD(logger, _tag, 'bounded video skipped',
            details: {'client': result.clientName});
        continue;
      }
      final totalElapsed = epochMillis() - totalStartMs;
      final selectedDirectUrl = directAudioItags.contains(audioFormat.itag);
      logI(logger, _tag, 'stream selected', details: {
        'client': result.clientName,
        'profile': result.profileId,
        'elapsedMs': totalElapsed.toString(),
        'direct': selectedDirectUrl.toString(),
        'boundedRange': requireBoundedRange.toString(),
      });

      if (result.profileId.substringBefore('__') == 'TVHTML5_SAMSUNG' &&
          preRollWaitedProfiles.add(result.profileId)) {
        await Future<void>.delayed(
            Duration(milliseconds: response.preRollWaitMs()));
      }
      if (_isExpired(expiresAt)) {
        pendingResults.insert(0, result);
        continue;
      }

      return _withResponseMetadata(
        ExtractedStream(
          videoId: videoId,
          audioUrl: url,
          headers: directHeaders,
          loudnessDb:
              response.playerConfig?.audioConfig?.loudnessDb ?? audioFormat.loudnessDb,
          expiresAt: expiresAt,
          contentLengthBytes: contentLength,
          itag: audioFormat.itag,
          mimeType: audioFormat.mimeType.substringBefore(';').trim(),
          codecs: _extractCodecs(audioFormat.mimeType),
          bitrate: audioFormat.bitrate,
          sampleRate: audioFormat.audioSampleRate,
          clientName: result.clientName,
          profileId: result.profileId,
          requireBoundedRange: requireBoundedRange,
          useRangeChunks: usesChunkedMediaRanges(result.clientName),
          rangeChunkSizeBytes: mediaRangeChunkSize(result.clientName),
          playbackTracking: playbackTracking,
          streamDiagnostics: diagnostics.snapshot(),
          videoUrl: videoUrl,
          videoWidth: processedVideoFormat?.width,
          videoHeight: processedVideoFormat?.height,
          videoMimeType: processedVideoFormat?.mimeType.substringBefore(';').trim(),
          videoCodecs: processedVideoFormat == null
              ? null
              : _extractCodecs(processedVideoFormat.mimeType),
          videoBitrate: processedVideoFormat?.bitrate,
          videoItag: processedVideoFormat?.itag,
          videoContentLengthBytes: videoContentLength,
          availableVideoHeights: availableVideoHeights,
        ),
        response,
      );
    }

    // Fallback to HLS if no playable direct URLs were found across all
    // clients.
    for (final fallbackResult in results.where((it) =>
        hints.allowHls &&
        it.response.streamingData?.hlsManifestUrl != null)) {
      final hlsManifestUrl = _withPoToken(
        fallbackResult.response.streamingData?.hlsManifestUrl,
        fallbackResult.streamingDataPoToken,
      );
      final hlsUrl = hlsManifestUrl == null
          ? null
          : appendHlsClientPlaybackNonce(hlsManifestUrl, clientPlaybackNonce);
      if (hlsUrl != null &&
          hlsUrl.trim().isNotEmpty &&
          isAllowedHlsUrl(hlsUrl)) {
        final expiresAt = _streamExpiry(fallbackResult, [hlsUrl]);
        if (_isExpired(expiresAt)) continue;
        logI(logger, _tag, 'HLS fallback selected', details: {
          'client': fallbackResult.clientName,
          'profile': fallbackResult.profileId,
        });
        return _withResponseMetadata(
          ExtractedStream(
            videoId: videoId,
            audioUrl: hlsUrl,
            headers: _buildHeaders(
              diagnostics,
              fallbackResult.clientName,
              fallbackResult.userAgent,
            ),
            loudnessDb: null,
            expiresAt: expiresAt,
            contentLengthBytes: null,
            itag: 96,
            mimeType: 'application/x-mpegURL',
            codecs: null,
            bitrate: null,
            sampleRate: null,
            clientName: fallbackResult.clientName,
            profileId: fallbackResult.profileId,
            requireBoundedRange: false,
            useRangeChunks: false,
            rangeChunkSizeBytes: mediaRangeChunkSize(fallbackResult.clientName),
            playbackTracking: fallbackResult.bearerAuthenticated
                ? null
                : _toPlaybackTrackingData(
                    fallbackResult.response.playbackTracking, clientPlaybackNonce),
            streamDiagnostics: diagnostics.snapshot(),
          ),
          fallbackResult.response,
        );
      }
    }

    logD(logger, _tag, 'playable clients produced no usable audio');
    final failedProfiles = results
        .map((result) => result.profileId)
        .where((profileId) => profileId.trim().isNotEmpty)
        .toSet();
    final nextExcludedClients = {...excludedClients, ...failedProfiles};
    if (nextExcludedClients.length == excludedClients.length) return null;
    logD(logger, _tag, 'retrying after unusable response',
        details: {'excludedCount': failedProfiles.length.toString()});
    return _extractWithConfig(
      videoId: videoId,
      hints: hints,
      excludedClients: nextExcludedClients,
      clientPlaybackNonce: clientPlaybackNonce,
      playerConfig: playerConfig,
      totalStartMs: totalStartMs,
      allowCipherProcessing: allowCipherProcessing,
      audioQuality: audioQuality,
      diagnostics: diagnostics,
      tvBearerCredential: tvBearerCredential,
    );
  }

  Future<List<models.PlayerResponse.StreamingData.Format>> _processFormats({
    required String playerUrl,
    required List<models.PlayerResponse.StreamingData.Format> formats,
    required _ExtractionDiagnostics diagnostics,
    required ClientResult result,
  }) async {
    List<models.PlayerResponse.StreamingData.Format> processed;
    try {
      processed = await cipherService.processFormats(playerUrl, formats);
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      diagnostics.requestFailures.add(error);
      diagnostics.recordStageFailure(result.clientName, 'cipher', error,
          profileId: result.profileId, userAgent: result.userAgent);
      processed = formats
          .where((format) =>
              format.url != null &&
              _isAllowedMediaUrl(format.url!) &&
              !_hasNParameter(format.url!))
          .toList();
    }
    diagnostics.ensureSessionCurrent();
    return processed;
  }

  /// The earliest known deadline on this device's clock, which is what every
  /// caller compares it with.
  DateTime? _streamExpiry(ClientResult result, List<String?> urls) {
    final urlDeadlines = <DateTime>[];
    for (final url in urls) {
      if (url == null) continue;
      final Uri parsed;
      try {
        parsed = Uri.parse(url);
      } catch (_) {
        continue;
      }
      final pathExpiry = <String>[];
      final segments = parsed.path.split('/');
      for (var i = 0; i + 1 < segments.length; i++) {
        if (segments[i] == 'expire') pathExpiry.add(segments[i + 1]);
      }
      final values = [
        ...(parsed.queryParametersAll['expire'] ?? const <String>[]),
        ...pathExpiry,
      ];
      for (final value in values) {
        final epochSeconds = int.tryParse(value);
        if (epochSeconds == null || epochSeconds <= 0) continue;
        // URLs carry server time, so a device clock hours ahead would make every
        // fresh stream look expired.
        urlDeadlines.add(DateTime.fromMillisecondsSinceEpoch(
            (epochSeconds + result.clockAheadSeconds) * 1000,
            isUtc: true));
      }
    }
    final lifetimeSeconds = result.response.streamingData?.expiresInSeconds;
    if (lifetimeSeconds != null && lifetimeSeconds > 0) {
      final receivedAt = result.responseReceivedAtEpochSeconds != null
          ? DateTime.fromMillisecondsSinceEpoch(
              result.responseReceivedAtEpochSeconds! * 1000,
              isUtc: true)
          : now();
      urlDeadlines.add(receivedAt.add(Duration(seconds: lifetimeSeconds)));
    }
    DateTime? min;
    for (final deadline in urlDeadlines) {
      if (min == null || deadline.isBefore(min)) min = deadline;
    }
    return min;
  }

  bool _isExpired(DateTime? expiresAt) =>
      expiresAt != null && !expiresAt.isAfter(now());

  Future<(int?, int?)> _resolveAudioAndVideoContentLengths({
    required int? audioContentLength,
    required String audioUrl,
    required int? videoContentLength,
    required String? videoUrl,
    required Map<String, String> headers,
    required bool requireBoundedRange,
    required PlayerRequestBudget requestBudget,
  }) async {
    final knownAudio = audioContentLength != null && audioContentLength > 0
        ? audioContentLength
        : null;
    final knownVideo = videoContentLength != null && videoContentLength > 0
        ? videoContentLength
        : null;
    if (!requireBoundedRange) return (knownAudio, knownVideo);
    final needAudioProbe = knownAudio == null;
    final needVideoProbe = videoUrl != null && knownVideo == null;
    if (needAudioProbe && needVideoProbe) {
      // Kotlin races both probes with `select`; the Dart port awaits the audio
      // probe first — a null on either side still yields (null, null).
      final audioFuture = _resolveBoundedContentLength(
        null,
        audioUrl,
        headers,
        true,
        requestBudget,
      );
      final videoFuture = _resolveBoundedContentLength(
        null,
        videoUrl!,
        headers,
        true,
        requestBudget,
      );
      final audio = await audioFuture;
      if (audio == null) return (null, null);
      final video = await videoFuture;
      if (video == null) return (null, null);
      return (audio, video);
    }
    final resolvedAudio = needAudioProbe
        ? await _resolveBoundedContentLength(
            null, audioUrl, headers, true, requestBudget)
        : knownAudio;
    if (resolvedAudio == null) return (null, knownVideo);
    final resolvedVideo = needVideoProbe
        ? await _resolveBoundedContentLength(
            null, videoUrl!, headers, true, requestBudget)
        : knownVideo;
    return (resolvedAudio, resolvedVideo);
  }

  Future<int?> _resolveBoundedContentLength(
    int? contentLength,
    String url,
    Map<String, String> headers,
    bool requireBoundedRange,
    PlayerRequestBudget requestBudget,
  ) async {
    if (contentLength != null && contentLength > 0) return contentLength;
    if (!requireBoundedRange) return null;
    final timeout = requestBudget.timeLeftOrNull(const Duration(seconds: 8));
    if (timeout == null) return null;
    return withTimeoutOrNull(
      timeout,
      () => innerTube.mediaContentLength(url, headers),
    );
  }

  Map<String, String> _buildHeaders(
    _ExtractionDiagnostics diagnostics,
    String clientName,
    String userAgent, [
    String? mediaUrl,
    bool includeLoginCookies = false,
  ]) {
    diagnostics.ensureSessionCurrent();
    final session = diagnostics.session;
    final headers = <String, String>{};
    if (clientName != 'ANDROID_VR' &&
        clientName != 'VISIONOS' &&
        clientName != 'TVHTML5_SIMPLY') {
      headers['User-Agent'] = userAgent;
      headers['Accept'] = '*/*';
      headers['Accept-Language'] = session.locale.acceptLanguageHeader();

      switch (clientName) {
        case 'WEB_REMIX':
          headers['Referer'] = 'https://music.youtube.com/';
          headers['Origin'] = 'https://music.youtube.com';
        case 'MWEB':
          headers['Referer'] = 'https://m.youtube.com/';
          headers['Origin'] = 'https://m.youtube.com';
        case 'WEB_CREATOR':
          headers['Referer'] = 'https://studio.youtube.com/';
          headers['Origin'] = 'https://studio.youtube.com';
        case 'WEB':
        case 'WEB_EMBEDDED_PLAYER':
          headers['Referer'] = 'https://www.youtube.com/';
          headers['Origin'] = 'https://www.youtube.com';
      }
    }
    if (includeLoginCookies &&
        mediaUrl != null &&
        _isAllowedMediaUrl(mediaUrl)) {
      final cookie = session.cookie;
      if (cookie != null && cookie.trim().isNotEmpty) {
        headers['Cookie'] = cookie;
      }
    }
    return headers;
  }

  String _withPoToken(String url, String? poToken) {
    if (poToken == null || poToken.trim().isEmpty) return url;
    final base = url.substringBefore('#');
    final queryIndex = base.indexOf('?');
    final query = queryIndex < 0 ? '' : base.substring(queryIndex + 1);
    if (query.split('&').any((part) => part.substringBefore('=') == 'pot')) {
      return url;
    }
    final fragmentIndex = url.indexOf('#');
    final fragmentStart = fragmentIndex >= 0 ? fragmentIndex : url.length;
    final questionIndex = url.indexOf('?');
    final separator =
        questionIndex >= 0 && questionIndex < fragmentStart ? '&' : '?';
    return '${url.substring(0, fragmentStart)}'
        '$separator'
        'pot=${encodeQueryComponent(poToken)}'
        '${url.substring(fragmentStart)}';
  }

  static const String _tag = 'InnerTubeExtractor';
  static const int _defaultBoundedRangeChunkBytes = 1048576;

  // An unusable cached config is refetched immediately, so the TTL only bounds
  // idle staleness.
  static const int _playerConfigCacheTtlMs = 3 * 60 * 60 * 1000;
  static const String _prewarmVideoId = 'dQw4w9WgXcQ';

  // YouTube serves the usual prewarm video even to visitors it refuses
  // everywhere else.
  static const String _visitorCheckVideoId = 'kJQP7kiw5Fk';
  static const int _visitorCheckTimeBudgetMs = 10000;

  // Media servers refuse WEB_BOTGUARD tokens, so warming that minter speeds up
  // no playback.
  static final Set<PoTokenProviderKind> _prewarmTokenKinds =
      Set<PoTokenProviderKind>.of(PoTokenProviderKind.values)
        ..remove(PoTokenProviderKind.WEB_BOTGUARD);
  static const String _webEmbeddedPlayerId = 'WEB_EMBEDDED_PLAYER';
  static const Duration _poTokenPrefetchTimeout = Duration(seconds: 18);
  static const Duration _visitorDataTimeout = Duration(seconds: 5);
  static const int _tvBearerProviderTimeoutMsConst = 8000;
  static final RegExp _nParameterRegex =
      RegExp(r'(?:[?&]|%26)n(?:=|%3[dD])', caseSensitive: false);
  static final RegExp _codecsRegex = RegExp(r'codecs="([^"]+)"');

  // Allow a cached-config pass and a fresh-config pass, plus native probes.
  static final int _maxPlayerRequestsPerExtraction =
      PlaybackClientCatalog.automaticManifests.length * 4 + 2;
}

// -----------------------------------------------------------------------------
// Private helper types.
// -----------------------------------------------------------------------------

class _CachedPlayerConfig {
  final PlayerConfig config;
  final int cachedAtMs;
  final _ConfigIdentity identity;
  final bool usedLoginCookies;

  const _CachedPlayerConfig(
    this.config,
    this.cachedAtMs,
    this.identity,
    this.usedLoginCookies,
  );
}

/// The only session fields a watch or embed page request depends on.
class _ConfigIdentity {
  final YouTubeLocale locale;
  final String? cookieFingerprint;

  const _ConfigIdentity(this.locale, this.cookieFingerprint);

  @override
  bool operator ==(Object other) =>
      other is _ConfigIdentity &&
      locale == other.locale &&
      cookieFingerprint == other.cookieFingerprint;

  @override
  int get hashCode => Object.hash(locale, cookieFingerprint);
}

class _TerminalCacheKey {
  final String videoId;
  final int generation;
  final ContentHints hints;
  final AudioQuality audioQuality;
  final Set<String> excludedClients;

  const _TerminalCacheKey(
    this.videoId,
    this.generation,
    this.hints,
    this.audioQuality,
    this.excludedClients,
  );

  @override
  bool operator ==(Object other) =>
      other is _TerminalCacheKey &&
      videoId == other.videoId &&
      generation == other.generation &&
      hints == other.hints &&
      audioQuality == other.audioQuality &&
      excludedClients == other.excludedClients;

  @override
  int get hashCode =>
      Object.hash(videoId, generation, hints, audioQuality, excludedClients);

  @override
  String toString() => 'TerminalCacheKey(redacted)';
}

class _TerminalVerdict {
  final StreamResolveExceptionReason reason;
  final DateTime expiresAt;

  const _TerminalVerdict(this.reason, this.expiresAt);
}

class _PendingBootstrap {
  final Future<void> Function(String) write;
  final String encoded;

  const _PendingBootstrap(this.write, this.encoded);
}

class _RestoreDecision {
  final bool proceed;
  final _CachedPlayerConfig? cached;
  final Future<String?> Function()? read;
  final int generation;
  final _ConfigIdentity? identity;

  const _RestoreDecision._(
    this.proceed,
    this.cached,
    this.read,
    this.generation,
    this.identity,
  );

  const _RestoreDecision.cached(_CachedPlayerConfig value)
      : this._(false, value, null, 0, null);

  const _RestoreDecision.none() : this._(false, null, null, 0, null);

  const _RestoreDecision.proceed(
    Future<String?> Function() read,
    int generation,
    _ConfigIdentity identity,
  ) : this._(true, null, read, generation, identity);
}

class _ConfigIdentityLegacy implements _ConfigIdentity {
  const _ConfigIdentityLegacy();
}

/// Port of the private inner `ExtractionDiagnostics` class.
class _ExtractionDiagnostics {
  final InnerTubeExtractor _owner;
  InnerTube.SessionSnapshot session;
  final PlayerRequestBudget requestBudget;
  final List<PlayabilityFailure> failures = [];
  final List<Object> requestFailures = [];
  Object? configFailure;
  final List<StreamAttemptDiagnostic> attempts = [];
  int nonGatePasses = 0;
  bool unavailable = false;
  bool sawPlayableResponse = false;
  bool usedAuthenticatedWatchPage = false;
  bool triedPublicConfigBeforeLogin = false;

  _ExtractionDiagnostics(
    this._owner, {
    required int maxPlayerRequests,
    int? timeBudgetMs,
    PlayerRequestBudget? requestBudget,
    InnerTube.SessionSnapshot? initialSession,
  })  : requestBudget = requestBudget ??
            PlayerRequestBudget(
              maxPlayerRequests,
              Duration(milliseconds: timeBudgetMs ?? _owner.extractionTimeBudgetMs),
            ),
        session = initialSession ?? _owner.innerTube.sessionSnapshot();

  void ensureSessionCurrent() {
    session = _owner._currentExtractionSession(session);
  }

  // Page and player-script failures happen outside any client request, so the
  // batch never reports them.
  void recordStageFailure(
    String clientName,
    String stage,
    Object error, {
    String? profileId,
    String userAgent = '',
  }) {
    final type = error.runtimeType.toString();
    attempts.add(StreamAttemptDiagnostic(
        clientName, profileId, userAgent, '$stage:$type'));
  }

  StreamDiagnostics snapshot() => StreamDiagnostics(
        attempts: attempts.length > 32
            ? List<StreamAttemptDiagnostic>.of(attempts.sublist(attempts.length - 32))
            : List<StreamAttemptDiagnostic>.of(attempts),
        usedAuthenticatedWatchPage: usedAuthenticatedWatchPage,
      );
}

// -----------------------------------------------------------------------------
// Top-level ports of the Kotlin private extension functions.
// -----------------------------------------------------------------------------

/// Kotlin `PlayerResponse.PlaybackTracking?.toPlaybackTrackingData()`.
PlaybackTrackingData _toPlaybackTrackingData(
  models.PlaybackTracking? tracking,
  String clientPlaybackNonce,
) =>
    PlaybackTrackingData(
      clientPlaybackNonce: clientPlaybackNonce,
      playbackUrl: tracking?.videostatsPlaybackUrl?.baseUrl,
      watchtimeUrl: tracking?.videostatsWatchtimeUrl?.baseUrl,
      scheduledFlushWalltimeSeconds:
          tracking?.videostatsScheduledFlushWalltimeSeconds,
      defaultFlushIntervalSeconds:
          tracking?.videostatsDefaultFlushIntervalSeconds,
      resolvedAtEpochMs: epochMillis(),
    );

ExtractedStream _withResponseMetadata(
  ExtractedStream stream,
  models.PlayerResponse response,
) {
  stream.perceptualLoudnessDb =
      response.playerConfig?.audioConfig?.perceptualLoudnessDb;
  stream.mediaMetadata = _toExtractedMediaMetadata(response);
  return stream;
}

ExtractedMediaMetadata? _toExtractedMediaMetadata(
    models.PlayerResponse response) {
  final details = response.videoDetails;
  if (details == null) return null;
  return ExtractedMediaMetadata(
    title: details.title,
    author: details.author,
    channelId: details.channelId,
    durationSeconds: int.tryParse(details.lengthSeconds ?? ''),
    musicVideoType: details.musicVideoType,
    viewCount: details.viewCount,
    thumbnails: details.thumbnail?.thumbnails ?? const [],
    isLive: details.isLiveContent == true,
  );
}

List<models.PlayerResponse.StreamingData.Format> _preferredVideoFormats(
  ClientResult result,
  ContentHints hints, {
  required bool requireUrl,
  bool validateUrls = true,
}) {
  final streamingData = result.response.streamingData;
  if (streamingData == null) return const [];
  bool isCandidate(models.PlayerResponse.StreamingData.Format format) =>
      format.width != null &&
      (hints.allowWebmVideo || !_isWebm(format)) &&
      (!validateUrls ||
          format.url == null ||
          format.url!.trim().isEmpty ||
          _hasUsableMediaUrl(format, result)) &&
      (!requireUrl || !(format.url == null || format.url!.trim().isEmpty));
  final adaptive =
      streamingData.adaptiveFormats.where(isCandidate).toList();
  final adaptiveHeights = adaptive
      .where(_hasReadyVideoUrl)
      .map((it) => it.height)
      .whereType<int>()
      .toSet();
  return [
    ...adaptive,
    ...(streamingData.formats ?? const []).where((it) =>
        isCandidate(it) && !adaptiveHeights.contains(it.height)),
  ];
}

bool _isWebm(models.PlayerResponse.StreamingData.Format format) =>
    format.mimeType.toLowerCase().contains('webm');

String? _extractCodecs(String mimeType) =>
    _codecsRegexGlobal.firstMatch(mimeType)?.group(1);

bool _hasReadyVideoUrl(models.PlayerResponse.StreamingData.Format format) =>
    format.url != null &&
    !_hasNParameter(format.url!) &&
    _isAllowedMediaUrl(format.url!);

bool _hasUsableMediaUrl(
        models.PlayerResponse.StreamingData.Format format, ClientResult result) =>
    format.url != null &&
    _isAllowedMediaUrl(format.url!) &&
    !_isExpiredGlobal(
        _defaultNow(), _streamExpiryGlobal(result, [format.url!]));

bool _isAllowedMediaUrl(String value) {
  final Uri parsed;
  try {
    parsed = Uri.parse(value);
  } catch (_) {
    return false;
  }
  final host = parsed.host;
  return parsed.scheme == 'https' &&
      parsed.port == 443 &&
      (host == 'googlevideo.com' ||
          host.endsWith('.googlevideo.com') ||
          host == 'youtube.com' ||
          host.endsWith('.youtube.com')) &&
      parsed.path == '/videoplayback' &&
      parsed.userInfo.isEmpty;
}

bool _hasNParameter(String value) => _nParameterRegexGlobal.hasMatch(value);

final RegExp _codecsRegexGlobal = RegExp(r'codecs="([^"]+)"');
final RegExp _nParameterRegexGlobal =
    RegExp(r'(?:[?&]|%26)n(?:=|%3[dD])', caseSensitive: false);

DateTime? _streamExpiryGlobal(ClientResult result, List<String?> urls) =>
    extractorStreamExpiry(result, urls);

bool _isExpiredGlobal(DateTime Function() now, DateTime? expiresAt) =>
    expiresAt != null && !expiresAt.isAfter(now());

// -----------------------------------------------------------------------------
// Kotlin top-level declarations from InnerTubeExtractor.kt.
// -----------------------------------------------------------------------------

/// True for muxed progressive formats, whose audio track arrives alongside
/// video.
bool carriesProgressiveAudio(models.PlayerResponse.StreamingData.Format format) =>
    format.width != null && format.audioSampleRate != null;

bool requiresBoundedMediaRange(String clientName) =>
    clientName == 'ANDROID_VR' ||
    clientName == 'IOS' ||
    clientName == 'TVHTML5_SIMPLY';

bool usesChunkedMediaRanges(String clientName) =>
    clientName == 'ANDROID_VR' || clientName == 'TVHTML5_SIMPLY';

int mediaRangeChunkSize(String clientName) =>
    usesChunkedMediaRanges(clientName) ? 512 * 1024 : 1024 * 1024;

// The private top-level helpers above need the extractor instance for its
// `now` clock; these bridges keep them callable without threading it through
// every signature (the Kotlin extensions are members of the extractor).
DateTime? extractorStreamExpiry(ClientResult result, List<String?> urls) {
  final urlDeadlines = <DateTime>[];
  for (final url in urls) {
    if (url == null) continue;
    final Uri parsed;
    try {
      parsed = Uri.parse(url);
    } catch (_) {
      continue;
    }
    final pathExpiry = <String>[];
    final segments = parsed.path.split('/');
    for (var i = 0; i + 1 < segments.length; i++) {
      if (segments[i] == 'expire') pathExpiry.add(segments[i + 1]);
    }
    final values = [
      ...(parsed.queryParametersAll['expire'] ?? const <String>[]),
      ...pathExpiry,
    ];
    for (final value in values) {
      final epochSeconds = int.tryParse(value);
      if (epochSeconds == null || epochSeconds <= 0) continue;
      urlDeadlines.add(DateTime.fromMillisecondsSinceEpoch(
          (epochSeconds + result.clockAheadSeconds) * 1000,
          isUtc: true));
    }
  }
  final lifetimeSeconds = result.response.streamingData?.expiresInSeconds;
  if (lifetimeSeconds != null && lifetimeSeconds > 0) {
    final receivedAt = result.responseReceivedAtEpochSeconds != null
        ? DateTime.fromMillisecondsSinceEpoch(
            result.responseReceivedAtEpochSeconds! * 1000,
            isUtc: true)
        : DateTime.now();
    urlDeadlines.add(receivedAt.add(Duration(seconds: lifetimeSeconds)));
  }
  DateTime? min;
  for (final deadline in urlDeadlines) {
    if (min == null || deadline.isBefore(min)) min = deadline;
  }
  return min;
}

// -----------------------------------------------------------------------------
// Pure-Dart SHA-256 (the foundation exposes SHA-1 only; the Kotlin original
// hashes the cookie with io.ktor.util.sha256).
// -----------------------------------------------------------------------------

const List<int> _sha256K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

String _sha256Hex(String input) {
  final message = utf8.encode(input);
  final bitLength = message.length * 8;
  final padded = BytesBuilder()..add(message);
  padded.addByte(0x80);
  while (padded.length % 64 != 56) {
    padded.addByte(0);
  }
  final lengthBytes = Uint8List(8);
  for (var i = 0; i < 8; i++) {
    lengthBytes[7 - i] = (bitLength >> (8 * i)) & 0xff;
  }
  padded.add(lengthBytes);
  final data = padded.takeBytes();

  var h0 = 0x6a09e667,
      h1 = 0xbb67ae85,
      h2 = 0x3c6ef372,
      h3 = 0xa54ff53a,
      h4 = 0x510e527f,
      h5 = 0x9b05688c,
      h6 = 0x1f83d9ab,
      h7 = 0x5be0cd19;
  final w = Uint32List(64);
  for (var block = 0; block < data.length; block += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = (data[block + i * 4] << 24) |
          (data[block + i * 4 + 1] << 16) |
          (data[block + i * 4 + 2] << 8) |
          data[block + i * 4 + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xFFFFFFFF;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }
    h0 = (h0 + a) & 0xFFFFFFFF;
    h1 = (h1 + b) & 0xFFFFFFFF;
    h2 = (h2 + c) & 0xFFFFFFFF;
    h3 = (h3 + d) & 0xFFFFFFFF;
    h4 = (h4 + e) & 0xFFFFFFFF;
    h5 = (h5 + f) & 0xFFFFFFFF;
    h6 = (h6 + g) & 0xFFFFFFFF;
    h7 = (h7 + h) & 0xFFFFFFFF;
  }
  return [h0, h1, h2, h3, h4, h5, h6, h7]
      .map((word) => word.toRadixString(16).padLeft(8, '0'))
      .join();
}

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF;
