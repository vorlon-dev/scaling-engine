/// Port of `cipher/YouTubeCipherService.kt`.
///
/// Bounded Kotlin player signature/n deobfuscation. Faraday supplies
/// optional landmarks; unknown players use PlayerProgram discovery.
/// Unsupported players fail closed, without a JS fallback.
library;

import 'dart:async';

import '../errors.dart';
import '../http.dart';
import '../logger.dart';
import '../utils/concurrency.dart';
import '../utils/mutex.dart';
import '../utils/utils.dart';
import '../extraction/extraction_cipher_service.dart';
import '../models/response/player_response.dart';
import 'cipher_dispatcher.dart';
import 'quackjs.dart';
import 'remote_player_config_parser.dart';
import 'remote_player_config_store.dart';
import 'restricted_http_fetch.dart';

class YouTubeCipherService implements ExtractionCipherService {
  YouTubeCipherService(
    this.httpClient, {
    this.remotePlayerConfigStore,
    InnerTubeLogger? logger,
    FutureOr<void> Function(int delayMillis)? retryDelay,
  })  : logger = logger ?? innerTubeLoggerNone,
        retryDelay = retryDelay ?? _defaultRetryDelay;

  static Future<void> _defaultRetryDelay(int delayMillis) =>
      Future<void>.delayed(Duration(milliseconds: delayMillis));

  final ZoozyHttpClient httpClient;
  final RemotePlayerConfigStore? remotePlayerConfigStore;
  final InnerTubeLogger logger;
  final FutureOr<void> Function(int delayMillis) retryDelay;

  static const String TAG = 'YouTubeCipherService';
  static const String OKHTTP_USER_AGENT = 'okhttp/5.4.0';
  static const int MAX_PLAYER_CACHE_ENTRIES = 4;
  static const Duration COMPILE_FAILURE_COOLDOWN = Duration(seconds: 60);
  static const Duration PLAYER_CODE_FAILURE_COOLDOWN = Duration(seconds: 15);
  static const int PLAYER_STALL_TIMEOUT_MS = 5000;
  static const int MAX_PLAYER_SCRIPT_BYTES = 8 * 1024 * 1024;
  static const int MAX_MEDIA_URL_LENGTH = 16 * 1024;
  static const int MAX_CHALLENGE_LENGTH = 16 * 1024;
  static const int MAX_SOLVER_OUTPUT_LENGTH = 65536;
  static const Set<int> RETRYABLE_HTTP_STATUSES = {408, 425, 429, 500, 502, 503, 504};
  static final RegExp N_PARAMETER_REGEX = RegExp(r'[&?](?:n|%6[eE])=([^&#]+)');
  static final RegExp QUERY_PARAMETER_NAME_REGEX = RegExp(r'[A-Za-z][A-Za-z0-9._~-]*');
  static final RegExp LOG_URL_REGEX = RegExp(r'https?://\S+', caseSensitive: false);

  final Map<ProgramKey, PlayerProgram> programs = {};
  final Map<ProgramKey, FailedProgram> compileFailures = {};
  final Map<String, String> playerCodeCache = {};
  final Map<String, Completer<String>> playerCodeDownloads = {};
  final Map<String, int> playerCodeFailures = {};
  ZoozyHttpClient? directClient;
  final Mutex cacheMutex = Mutex();
  final Mutex operationMutex = Mutex();

  // Guarded by cacheMutex. In-flight preloads cannot repopulate caches
  // after dispose().
  int disposeGeneration = 0;

  @override
  Future<void> initialize() async {}

  /// Binary-compatible no-op: Kotlin programs do not use preprocessed EJS
  /// scripts or this storage.
  Future<void> setPreprocessedPlayerCache(
    FutureOr<String?> Function(String key) read,
    FutureOr<void> Function(String key, String? value) write,
  ) async {}

  /// Binary-compatible no-op. Use [preloadPlayerCode] to compile a
  /// particular player.
  @override
  Future<void> prewarmEjs() async {}

  /// Refreshes the remote landmarks after a deciphered stream is rejected
  /// by the CDN.
  Future<bool> refreshAfterStreamRejection() async =>
      await remotePlayerConfigStore?.refreshAfterStreamRejection() ?? false;

  Future<bool> refreshForUnknownPlayer(String playerUrl) async {
    final hash = RemotePlayerConfigParser.extractPlayerHash(playerUrl);
    if (hash == null) return false;
    return await remotePlayerConfigStore?.forceRefresh(missingHash: hash) ??
        false;
  }

  /// Shares the bounded, single-flight player download with timestamp
  /// extraction.
  Future<String> playerCode(String playerUrl) async {
    validatedPlayerScriptUrl(playerUrl);
    final generation = await cacheMutex.lock(() => disposeGeneration);
    final preferredUrl = canonicalPlayerUrl(playerUrl);
    try {
      return await _getOrDownloadPlayerCode(preferredUrl, generation);
    } on ZoozyCancellationException {
      rethrow;
    } catch (e) {
      if (preferredUrl == playerUrl || e is ResponseTooLargeException) {
        rethrow;
      }
      return await _getOrDownloadPlayerCode(playerUrl, generation);
    }
  }

  @override
  Future<void> preloadPlayerCode(String playerUrl) async {
    await _availableProgram(playerUrl);
  }

  @override
  Future<List<PlayerResponse.StreamingData.Format>> processFormats(
    String playerUrl,
    List<PlayerResponse.StreamingData.Format> formats,
  ) async {
    final approvedUrls = <String, bool>{};

    bool approved(String url) =>
        approvedUrls.putIfAbsent(url, () => _isApprovedMediaUrl(url));

    RegExpMatch? nMatch(String url) =>
        approved(url) ? _findNParameterInQuery(url) : null;

    final anyWork = formats.any((format) =>
        (format.signatureCipher ?? '').trim().isNotEmpty ||
        (format.cipher ?? '').trim().isNotEmpty ||
        (format.url != null && nMatch(format.url!) != null));
    if (!anyWork) return formats;
    final program = await _availableProgram(playerUrl);
    return await cipherDispatcher<List<PlayerResponse.StreamingData.Format>>(
        () async {
      final signatures = <String, String?>{};
      final nValues = <String, String?>{};
      final result = <PlayerResponse.StreamingData.Format>[];
      for (var format in formats) {
        final signatureField =
            (format.signatureCipher ?? '').trim().isNotEmpty;
        final cipher = signatureField ? format.signatureCipher : format.cipher;
        var current = format;
        if ((cipher ?? '').trim().isNotEmpty) {
          final params = _parseCipherParams(cipher!);
          final url = params?['url'];
          final signature = params?['s'];
          if (url == null ||
              !approved(url) ||
              signature == null ||
              !_hasValidSignatureParameter(params!)) {
            result.add(_copyFormat(format, url: null));
            continue;
          }
          // Presence, rather than getOrPut, also memoizes blank,
          // unchanged and thrown failures.
          if (!signatures.containsKey(signature)) {
            signatures[signature] =
                await _transform(playerUrl, program, signature, false);
          }
          final solved = signatures[signature];
          final newUrl = solved == null
              ? null
              : _appendQueryParameterToApprovedUrl(
                  url, params['sp'] ?? 'signature', solved);
          if (newUrl == null) {
            result.add(_copyFormat(format, url: null));
            continue;
          }
          current = signatureField
              ? _copyFormat(format, url: newUrl, signatureCipher: null)
              : _copyFormat(format, url: newUrl, cipher: null);
        }
        final url = current.url;
        if (url == null) {
          result.add(current);
          continue;
        }
        final match = nMatch(url);
        if (match == null) {
          result.add(current);
          continue;
        }
        final challenge = _decodeChallenge(match.group(1)!);
        if (challenge == null) {
          result.add(_copyFormat(current, url: null));
          continue;
        }
        if (!nValues.containsKey(challenge)) {
          nValues[challenge] =
              await _transform(playerUrl, program, challenge, true);
        }
        final solved = nValues[challenge];
        result.add(_copyFormat(
          current,
          url: solved == null
              ? null
              : _replaceQueryParameterInApprovedUrl(url, match, solved),
        ));
      }
      return result;
    });
  }

  /// Returns null on an unsupported player, invalid media URL, or unsolved
  /// signature.
  Future<String?> deobfuscateSignatureCipher(
    String playerUrl,
    String cipher,
  ) async {
    final params = _parseCipherParams(cipher);
    if (params == null) return null;
    final url = params['url'];
    if (url == null || !_isApprovedMediaUrl(url)) return null;
    final signature = params['s'];
    if (signature == null) return null;
    if (!_hasValidSignatureParameter(params)) return null;
    final program = await _availableProgram(playerUrl);
    return await cipherDispatcher<String?>(() async {
      final solved = await _transform(playerUrl, program, signature, false);
      if (solved == null) return null;
      return _appendQueryParameterToApprovedUrl(
          url, params['sp'] ?? 'signature', solved);
    });
  }

  /// Returns null on an unsupported player, invalid media URL, or
  /// unchanged/unsolved n.
  Future<String?> processNParameter(
    String playerUrl,
    String url,
  ) async {
    final match = _findNParameterIfApproved(url);
    if (match == null) return null;
    final challenge = _decodeChallenge(match.group(1)!);
    if (challenge == null) return null;
    final program = await _availableProgram(playerUrl);
    return await cipherDispatcher<String?>(() async {
      final solved = await _transform(playerUrl, program, challenge, true);
      if (solved == null) return null;
      return _replaceQueryParameterInApprovedUrl(url, match, solved);
    });
  }

  Future<String?> _transform(
    String playerUrl,
    PlayerProgram? program,
    String input,
    bool n,
  ) async {
    if (program == null || input.length > MAX_CHALLENGE_LENGTH) return null;
    try {
      final output =
          n ? program.transformN(input) : program.decipherSignature(input);
      if (output.trim().isEmpty ||
          output.length > MAX_SOLVER_OUTPUT_LENGTH ||
          (n && (output == input || output.startsWith('enhanced_except_')))) {
        return null;
      }
      return output;
    } on ZoozyCancellationException {
      rethrow;
    } catch (e) {
      final category = e is UnsupportedPlayerException
          ? 'UnsupportedPlayerException'
          : 'ExecutionException';
      final hash =
          RemotePlayerConfigParser.extractPlayerHash(playerUrl) ?? 'unknown';
      logW(
        logger,
        TAG,
        'Kotlin player transform failed player=$hash '
        'transform=${n ? 'n' : 'signature'} type=$category',
      );
      return null;
    }
  }

  String? _decodeChallenge(String value) {
    try {
      return decodeQueryComponent(value);
    } on FormatException {
      return null;
    }
  }

  Future<PlayerProgram?> _availableProgram(String playerUrl) async {
    try {
      return await _programFor(playerUrl);
    } on ZoozyCancellationException {
      rethrow;
    } catch (e) {
      _logFailure(playerUrl, e);
      return null;
    }
  }

  void _logFailure(
    String playerUrl,
    Object error,
  ) {
    String? reason;
    if (error is UnsupportedPlayerException) {
      reason = error.message
          ?.replaceAll(LOG_URL_REGEX, '<redacted>')
          ?.replaceAll('\n', ' ')
          ?.replaceAll('\r', ' ');
      if (reason != null && reason.length > 240) {
        reason = reason.substring(0, 240);
      }
    }
    final hash =
        RemotePlayerConfigParser.extractPlayerHash(playerUrl) ?? 'unknown';
    logW(
      logger,
      TAG,
      'Kotlin player unavailable player=$hash '
      'type=${error.runtimeType}${reason != null ? ' reason=$reason' : ''}',
    );
  }

  Future<PlayerProgram?> _programFor(String playerUrl) async {
    validatedPlayerScriptUrl(playerUrl);
    final generation = await cacheMutex.lock(() => disposeGeneration);
    final store = remotePlayerConfigStore;
    final cachedConfig = await store?.cachedConfigSnapshot(playerUrl);
    final cachedKey = _programKey(playerUrl, cachedConfig?.config);
    final earlyProgram = await cacheMutex.lock(() {
      if (generation != disposeGeneration) return null;
      final reusableKey = programs.containsKey(cachedKey)
          ? cachedKey
          : ((cachedConfig?.config == null &&
                  programs.containsKey(ProgramKey(playerUrl, null)))
              ? ProgramKey(playerUrl, null)
              : null);
      if (reusableKey != null) {
        final program = programs.remove(reusableKey)!;
        programs[reusableKey] = program;
        return program;
      }
      return null;
    });
    if (earlyProgram != null) {
      store?.refreshInBackground(
        missingHash: cachedConfig?.config == null
            ? RemotePlayerConfigParser.extractPlayerHash(playerUrl)
            : null,
      );
      return earlyProgram;
    }
    final canonicalUrl = canonicalPlayerUrl(playerUrl);
    final shouldOverlapScriptFetch = store != null &&
        cachedConfig?.config == null &&
        faradayCipherPlayerUrl(playerUrl) == canonicalUrl &&
        await cacheMutex.lock(() =>
            generation == disposeGeneration &&
            !playerCodeCache.containsKey(canonicalUrl) &&
            !compileFailures.entries.any((entry) =>
                entry.key.playerUrl == canonicalUrl &&
                monotonicMillis() - entry.value.failedAtMs <
                    COMPILE_FAILURE_COOLDOWN.inMilliseconds));
    if (shouldOverlapScriptFetch) {
      // coroutineScope { launch { prefetch }; try { … } finally { cancel } }:
      // the prefetch shares the bounded, single-flight download and
      // swallows its own errors; Dart futures cannot be cancelled, so it
      // simply completes on its own.
      unawaited(Future<void>(() async {
        try {
          await _getOrDownloadPlayerCode(canonicalUrl, generation);
        } catch (_) {
          // programAt reports and falls back on script download errors.
        }
      }));
      if (store != null) await _refreshStoreConfig(store, playerUrl);
      return _resolveProgramAfterStoreRefresh(playerUrl, store, generation);
    } else {
      if (store != null) await _refreshStoreConfig(store, playerUrl);
      return _resolveProgramAfterStoreRefresh(playerUrl, store, generation);
    }
  }

  Future<void> _refreshStoreConfig(
    RemotePlayerConfigStore store,
    String playerUrl,
  ) async {
    if (await store.getConfig(playerUrl) == null) {
      await store.forceRefresh(
          missingHash: RemotePlayerConfigParser.extractPlayerHash(playerUrl));
    }
  }

  Future<PlayerProgram?> _resolveProgramAfterStoreRefresh(
    String playerUrl,
    RemotePlayerConfigStore? store,
    int generation,
  ) async {
    final snapshot = await store?.cachedConfigSnapshot(playerUrl);
    final key = _programKey(playerUrl, snapshot?.config);
    final epoch = snapshot?.epoch ?? 0;
    try {
      final program = await _programAt(key, epoch, generation);
      if (program != null) return program;
    } on ZoozyCancellationException {
      rethrow;
    } catch (e) {
      if (key.playerUrl == playerUrl) rethrow;
      _logFailure(key.playerUrl, e);
    }
    // Keep the exact supplied variant for discovery when the preferred
    // source disappears or is unsupported.
    return key.playerUrl == playerUrl
        ? null
        : _programAt(ProgramKey(playerUrl, null), epoch, generation);
  }

  ProgramKey _programKey(
    String playerUrl,
    HardcodedPlayerConfig? config,
  ) {
    final hints = config != null
        ? PlayerHints(
            config.signatureExpression, config.nClass, config.signatureTimestamp)
        : null;
    final preferredUrl =
        (hints != null ? faradayCipherPlayerUrl(playerUrl) : null) ??
            canonicalPlayerUrl(playerUrl);
    return ProgramKey(preferredUrl, hints);
  }

  Future<PlayerProgram?> _programAt(
    ProgramKey key,
    int epoch,
    int generation,
  ) async {
    final earlyProgram = await cacheMutex.lock(() {
      if (generation != disposeGeneration) return null;
      final existing = programs.remove(key);
      if (existing != null) {
        programs[key] = existing;
        return existing;
      }
      final failure = _cachedCompilationFailureLocked(key, epoch);
      if (failure != null) throw failure;
      return null;
    });
    if (earlyProgram != null) return earlyProgram;
    // Never hold the CPU-operation lock during network IO: speculative
    // preload must not block playback.
    final code = await _getOrDownloadPlayerCode(key.playerUrl, generation);
    return await cipherDispatcher<PlayerProgram?>(() async {
      return await operationMutex.lock(() async {
        final innerProgram = await cacheMutex.lock(() {
          if (generation != disposeGeneration) return null;
          final existing = programs.remove(key);
          if (existing != null) {
            programs[key] = existing;
            return existing;
          }
          final failure = _cachedCompilationFailureLocked(key, epoch);
          if (failure != null) throw failure;
          return null;
        });
        if (innerProgram != null) return innerProgram;
        PlayerProgram program;
        try {
          try {
            program = PlayerProgram.compile(code, key.hints);
          } on UnsupportedPlayerException {
            if (key.hints == null) rethrow;
            program = PlayerProgram.compile(code);
          }
        } on UnsupportedPlayerException catch (e) {
          await cacheMutex.lock(() {
            compileFailures.remove(key);
            compileFailures[key] = FailedProgram(epoch, monotonicMillis(), e);
            while (compileFailures.length > MAX_PLAYER_CACHE_ENTRIES) {
              compileFailures.remove(compileFailures.keys.first);
            }
          });
          rethrow;
        }
        await cacheMutex.lock(() {
          programs.remove(key);
          programs[key] = program;
          while (programs.length > MAX_PLAYER_CACHE_ENTRIES) {
            programs.remove(programs.keys.first);
          }
          compileFailures.remove(key);
        });
        return program;
      });
    });
  }

  UnsupportedPlayerException? _cachedCompilationFailureLocked(
    ProgramKey key,
    int epoch,
  ) {
    final failed = compileFailures[key];
    return (failed != null &&
            failed.configEpoch == epoch &&
            monotonicMillis() - failed.failedAtMs <
                COMPILE_FAILURE_COOLDOWN.inMilliseconds)
        ? failed.error
        : null;
  }

  Future<String> _getOrDownloadPlayerCode(
    String playerUrl,
    int generation,
  ) async {
    while (true) {
      String? cachedCode;
      Completer<String>? download;
      var ownsDownload = false;
      await cacheMutex.lock(() {
        if (generation != disposeGeneration) {
          throw StateError('Player operation disposed');
        }
        final cached = playerCodeCache.remove(playerUrl);
        if (cached != null) {
          playerCodeCache[playerUrl] = cached;
          cachedCode = cached;
          return;
        }
        final failedAt = playerCodeFailures[playerUrl];
        if (failedAt != null &&
            monotonicMillis() - failedAt <
                PLAYER_CODE_FAILURE_COOLDOWN.inMilliseconds) {
          throw StateError('Player script download recently failed');
        }
        final existing = playerCodeDownloads[playerUrl];
        if (existing != null) {
          download = existing;
        } else {
          final created = Completer<String>();
          playerCodeDownloads[playerUrl] = created;
          download = created;
          ownsDownload = true;
        }
      });
      if (cachedCode != null) return cachedCode!;
      final activeDownload = download!;
      if (!ownsDownload) {
        try {
          return await activeDownload.future;
        } on ZoozyCancellationException {
          // A cancelled owner does not cancel a live waiter; it may
          // reserve its own download.
          await cacheMutex.lock(() {
            if (identical(playerCodeDownloads[playerUrl], activeDownload)) {
              playerCodeDownloads.remove(playerUrl);
            }
          });
          continue;
        }
      }

      try {
        final playerCode = await _downloadPlayerScript(playerUrl, generation);
        await cacheMutex.lock(() {
          // An old owner must neither refill the cache nor remove a
          // post-dispose reservation.
          if (generation == disposeGeneration &&
              identical(playerCodeDownloads[playerUrl], activeDownload)) {
            playerCodeCache.clear();
            playerCodeCache[playerUrl] = playerCode;
            playerCodeFailures.remove(playerUrl);
            playerCodeDownloads.remove(playerUrl);
          }
        });
        activeDownload.complete(playerCode);
        return playerCode;
      } catch (e) {
        // NonCancellable cleanup: wake waiters before contending on the
        // cache lock during cancellation cleanup.
        activeDownload.completeError(e);
        unawaited(activeDownload.future.catchError((_) => ''));
        await cacheMutex.lock(() {
          if (generation == disposeGeneration &&
              identical(playerCodeDownloads[playerUrl], activeDownload)) {
            playerCodeDownloads.remove(playerUrl);
            if (e is! ZoozyCancellationException) {
              playerCodeFailures.remove(playerUrl);
              playerCodeFailures[playerUrl] = monotonicMillis();
              while (playerCodeFailures.length > MAX_PLAYER_CACHE_ENTRIES) {
                playerCodeFailures.remove(playerCodeFailures.keys.first);
              }
            }
          }
        });
        rethrow;
      }
    }
  }

  // Scripts are several MB, so slow links need room; half of the 30 s
  // extraction budget stays for fallbacks.
  int playerDownloadBudgetMs = 15000;
  int playerAttemptTimeoutMs = 12000;

  Future<ZoozyHttpClient> _getOrCreateDirectClient(int generation) =>
      cacheMutex.lock(() {
        if (generation != disposeGeneration) {
          throw StateError('Player operation disposed');
        }
        return directClient ??= httpClient.noRedirects();
      });

  Future<String> _downloadPlayerScript(
    String playerUrl,
    int generation,
  ) async {
    final validatedUrl = validatedPlayerScriptUrl(playerUrl);
    final result =
        await withTimeoutOrNull<String>(Duration(milliseconds: playerDownloadBudgetMs), () async {
      Object? lastFailure;
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          final response = await getTextOnDirectClient(
            await _getOrCreateDirectClient(generation),
            validatedUrl,
            MAX_PLAYER_SCRIPT_BYTES,
            configure: (b) {
              b.header('User-Agent', OKHTTP_USER_AGENT);
              b.header('Accept', '*/*');
              b.header('Referer', 'https://www.youtube.com/');
              b.timeout(
                requestTimeoutMillis: playerAttemptTimeoutMs,
                connectTimeoutMillis: PLAYER_STALL_TIMEOUT_MS,
                socketTimeoutMillis: PLAYER_STALL_TIMEOUT_MS,
              );
            },
          );
          final body = response.body;
          if (body != null) return body;
          final retryable = RETRYABLE_HTTP_STATUSES.contains(response.statusCode);
          final failure = _PlayerScriptHttpException(
            response.statusCode,
            retryable: retryable,
          );
          lastFailure = failure;
          if (!retryable || attempt == 2) throw failure;
        } on ZoozyCancellationException {
          rethrow;
        } catch (e) {
          lastFailure = e;
          if ((e is _PlayerScriptHttpException && !e.retryable) ||
              e is ResponseTooLargeException ||
              attempt == 2) {
            rethrow;
          }
        }
        await cacheMutex.lock(() {
          if (generation != disposeGeneration) {
            throw StateError('Player operation disposed');
          }
        });
        await retryDelay(250 << attempt);
      }
      if (lastFailure != null) throw lastFailure!;
      throw StateError('Player script request failed');
    });
    if (result == null) {
      throw StateError('Player script download budget exhausted');
    }
    return result;
  }

  Map<String, String>? _parseCipherParams(String cipher) {
    if (cipher.length > MAX_MEDIA_URL_LENGTH * 4) return null;
    final params = <String, String>{};
    for (final pair in cipher.split('&')) {
      final eq = pair.indexOf('=');
      if (eq >= 0) {
        try {
          params[pair.substring(0, eq)] =
              decodeQueryComponent(pair.substring(eq + 1));
        } on FormatException {
          return null;
        }
      }
    }
    return params;
  }

  String? appendQueryParameter(
    String url,
    String name,
    String value,
  ) =>
      _isApprovedMediaUrl(url)
          ? _appendQueryParameterToApprovedUrl(url, name, value)
          : null;

  String? _appendQueryParameterToApprovedUrl(
    String url,
    String name,
    String value,
  ) {
    if (!_fullMatch(QUERY_PARAMETER_NAME_REGEX, name) ||
        value.trim().isEmpty ||
        value.length > MAX_SOLVER_OUTPUT_LENGTH) {
      return null;
    }
    final hashIndex = url.indexOf('#');
    final fragmentStart = hashIndex >= 0 ? hashIndex : url.length;
    final queryIndex = url.indexOf('?');
    final hasQuery = queryIndex >= 0 && queryIndex < fragmentStart;
    String separator;
    if (!hasQuery) {
      separator = '?';
    } else if (fragmentStart > 0 &&
        (url.codeUnitAt(fragmentStart - 1) == 0x3F /* ? */ ||
            url.codeUnitAt(fragmentStart - 1) == 0x26 /* & */)) {
      separator = '';
    } else {
      separator = '&';
    }
    final buffer = StringBuffer()
      ..write(url.substring(0, fragmentStart))
      ..write(separator)
      ..write(name)
      ..write('=')
      ..write(encodeQueryComponent(value))
      ..write(url.substring(fragmentStart));
    final result = buffer.toString();
    return result.length <= MAX_MEDIA_URL_LENGTH ? result : null;
  }

  String? replaceQueryParameter(
    String url,
    RegExpMatch match,
    String value,
  ) =>
      _isApprovedMediaUrl(url)
          ? _replaceQueryParameterInApprovedUrl(url, match, value)
          : null;

  String? _replaceQueryParameterInApprovedUrl(
    String url,
    RegExpMatch match,
    String value,
  ) {
    final hashIndex = url.indexOf('#');
    final fragmentStart = hashIndex >= 0 ? hashIndex : url.length;
    if (match.start >= fragmentStart ||
        value.trim().isEmpty ||
        value.length > MAX_SOLVER_OUTPUT_LENGTH) {
      return null;
    }
    final groupLength = match.group(1)!.length;
    final start = match.end - groupLength;
    final result = url.replaceRange(start, match.end, encodeQueryComponent(value));
    return result.length <= MAX_MEDIA_URL_LENGTH ? result : null;
  }

  RegExpMatch? _findNParameterIfApproved(String url) =>
      _isApprovedMediaUrl(url) ? _findNParameterInQuery(url) : null;

  RegExpMatch? _findNParameterInQuery(String url) {
    final hashIndex = url.indexOf('#');
    final fragmentStart = hashIndex >= 0 ? hashIndex : url.length;
    final queryStart = url.indexOf('?');
    if (queryStart < 0 || queryStart >= fragmentStart) return null;
    for (final match in N_PARAMETER_REGEX.allMatches(url, queryStart)) {
      if (match.start < fragmentStart &&
          (match.start == queryStart ||
              url.codeUnitAt(match.start) == 0x26 /* & */)) {
        return match;
      }
    }
    return null;
  }

  bool _isApprovedMediaUrl(String url) {
    if (url.isEmpty || url.length > MAX_MEDIA_URL_LENGTH) return false;
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return false;
    }
    final host = uri.host;
    final isMediaHost = host == 'googlevideo.com' ||
        host.endsWith('.googlevideo.com') ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com');
    return uri.scheme == 'https' &&
        uri.port == 443 &&
        isMediaHost &&
        uri.path == '/videoplayback' &&
        uri.userInfo.isEmpty;
  }

  bool _hasValidSignatureParameter(Map<String, String> params) {
    final sp = params['sp'];
    return sp == null || _fullMatch(QUERY_PARAMETER_NAME_REGEX, sp);
  }

  Future<void> dispose() async {
    await operationMutex.lock(() async {
      ZoozyHttpClient? clientToClose;
      await cacheMutex.lock(() {
        disposeGeneration++;
        programs.clear();
        compileFailures.clear();
        playerCodeCache.clear();
        playerCodeFailures.clear();
        playerCodeDownloads.clear();
        clientToClose = directClient;
        directClient = null;
      });
      clientToClose?.close();
    });
  }

  /// Kotlin `Format.copy(...)` with explicit null overrides: [url],
  /// [signatureCipher] and [cipher] may be forced to null; other fields
  /// pass through. Sentinels keep "not overridden" distinct from null.
  PlayerResponse.StreamingData.Format _copyFormat(
    PlayerResponse.StreamingData.Format f, {
    Object? url = _unset,
    Object? signatureCipher = _unset,
    Object? cipher = _unset,
  }) =>
      PlayerResponse.StreamingData.Format(
        itag: f.itag,
        url: identical(url, _unset) ? f.url : url as String?,
        mimeType: f.mimeType,
        bitrate: f.bitrate,
        averageBitrate: f.averageBitrate,
        width: f.width,
        height: f.height,
        contentLength: f.contentLength,
        quality: f.quality,
        audioQuality: f.audioQuality,
        approxDurationMs: f.approxDurationMs,
        audioSampleRate: f.audioSampleRate,
        audioChannels: f.audioChannels,
        loudnessDb: f.loudnessDb,
        lastModified: f.lastModified,
        xtags: f.xtags,
        audioTrack: f.audioTrack,
        isDrc: f.isDrc,
        signatureCipher: identical(signatureCipher, _unset)
            ? f.signatureCipher
            : signatureCipher as String?,
        cipher: identical(cipher, _unset) ? f.cipher : cipher as String?,
      );

  static const Object _unset = Object();
}

class _PlayerScriptHttpException extends StateError {
  final int status;
  final bool retryable;

  _PlayerScriptHttpException(this.status, {required this.retryable})
      : super('Player script request failed with HTTP $status');
}

/// // data class — map key, structural equality required.
class ProgramKey {
  final String playerUrl;
  final PlayerHints? hints;

  const ProgramKey(this.playerUrl, this.hints);

  @override
  bool operator ==(Object other) =>
      other is ProgramKey &&
      other.playerUrl == playerUrl &&
      other.hints == hints;

  @override
  int get hashCode => Object.hash(playerUrl, hints);

  @override
  String toString() => 'ProgramKey(playerUrl=$playerUrl, hints=$hints)';
}

/// // data class
class FailedProgram {
  final int configEpoch;
  final int failedAtMs;
  final UnsupportedPlayerException error;

  const FailedProgram(this.configEpoch, this.failedAtMs, this.error);
}

bool _fullMatch(RegExp re, String s) {
  final m = re.firstMatch(s);
  return m != null && m.start == 0 && m.end == s.length;
}

Uri validatedPlayerScriptUrl(String value) {
  final url = Uri.parse(value);
  final host = url.host;
  final isYouTubeHost = host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com');
  if (!(url.scheme == 'https' &&
      url.port == 443 &&
      url.userInfo.isEmpty &&
      isYouTubeHost &&
      url.path.startsWith('/s/player/') &&
      url.path.endsWith('.js'))) {
    throw ArgumentError(
        'Player script URL must use an approved YouTube HTTPS endpoint');
  }
  return url;
}
