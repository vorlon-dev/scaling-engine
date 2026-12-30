/// Port of `cipher/RemotePlayerConfigStore.kt`.
///
/// Runtime store for Faraday player configs.
///
/// The store deliberately separates the normal six-hour refresh from the
/// two failure-triggered refreshes: an unknown player hash and a CDN
/// rejection. Both failure paths are single-flight and rate-limited so a
/// bad player rotation cannot create a request storm.
library;

import 'dart:async';

import '../errors.dart';
import '../http.dart';
import '../logger.dart';
import '../utils/concurrency.dart';
import '../utils/iterable.dart';
import '../utils/mutex.dart';
import '../utils/utils.dart';
import 'player_config_repository.dart';
import 'remote_player_config_parser.dart';
import 'restricted_http_fetch.dart';

class RemotePlayerConfigStore {
  RemotePlayerConfigStore._(
    this._httpClient,
    this.repository,
    this._logger,
    this._nowMs,
    this._cooldownNowMs,
  );

  factory RemotePlayerConfigStore(
    ZoozyHttpClient httpClient,
    PlayerConfigRepository repository, {
    InnerTubeLogger? logger,
  }) =>
      RemotePlayerConfigStore._(httpClient, repository,
          logger ?? innerTubeLoggerNone, epochMillis, _monotonicClock());

  /// Internal constructor: fixed clock for both time sources.
  factory RemotePlayerConfigStore.withNow(
    ZoozyHttpClient httpClient,
    PlayerConfigRepository repository,
    int Function() nowMs,
  ) =>
      RemotePlayerConfigStore._(
          httpClient, repository, innerTubeLoggerNone, nowMs, nowMs);

  /// Internal constructor: separate wall and cooldown clocks.
  factory RemotePlayerConfigStore.withNowAndCooldown(
    ZoozyHttpClient httpClient,
    PlayerConfigRepository repository,
    int Function() nowMs,
    int Function() cooldownNowMs,
  ) =>
      RemotePlayerConfigStore._(
          httpClient, repository, innerTubeLoggerNone, nowMs, cooldownNowMs);

  static int Function() _monotonicClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsedMilliseconds;
  }

  static const String TAG = 'RemotePlayerConfigStore';
  static const int REFRESH_TTL_MS = 6 * 60 * 60 * 1000;
  static const int FAILURE_RETRY_MS = 60 * 1000;
  static const int FAILURE_REFRESH_COOLDOWN_MS = 5 * 60 * 1000;
  static const int REQUEST_TIMEOUT_MS = 5000;
  static const int MAX_LEGACY_TIMESTAMP_CACHE_ENTRIES = 16;
  static const int MAX_CONFIG_RESPONSE_BYTES = 4 * 1024 * 1024;
  static const String LEGACY_FARADAY_CONFIG_URL =
      'https://github.com/MetrolistGroup/faraday/releases/download/{playerTag}/{playerHash}.json';
  static const String OKHTTP_USER_AGENT = 'okhttp/5.4.0';

  final ZoozyHttpClient _httpClient;
  final PlayerConfigRepository repository;
  final InnerTubeLogger _logger;
  final int Function() _nowMs;
  final int Function() _cooldownNowMs;

  final Mutex mutex = Mutex();
  final Mutex refreshMutex = Mutex();
  final TaskScope backgroundScope = TaskScope();

  Future<void>? backgroundRefresh;

  final Map<(String, String), CachedLegacyTimestamp> legacyTimestampCache = {};
  final Map<(String, String), Completer<int?>> legacyTimestampDownloads = {};

  // Guarded by mutex together with configSourceUrl.
  Map<String, HardcodedPlayerConfig> configs = const {};

  String? configSourceUrl;

  int _configEpoch = 0;

  /// Advances whenever a newly fetched or cached table changes the active
  /// config set.
  int get configEpoch => _configEpoch;

  String? lastRefreshAttemptSourceUrl;
  int lastRefreshAttemptAtMs = 0;

  String? lastUnknownHashRefreshSourceUrl;
  int lastUnknownHashRefreshAtMs = 0;

  String? lastStreamRejectionRefreshSourceUrl;
  int lastStreamRejectionRefreshAtMs = 0;

  Future<void> refreshIfStale() async {
    if (!repository.enabled) return;
    final now = _nowMs();
    final sourceUrl = _configuredUrl();
    if (sourceUrl == null) return;
    if (await _hasFreshCache(sourceUrl, now)) return;
    if (_hasRecentRefreshAttempt(sourceUrl, _cooldownNowMs())) {
      await mutex.lock(() async {
        _ensureLoadedFromCache(sourceUrl);
      });
      return;
    }
    await _refresh(sourceUrl, false);
  }

  /// Force a table refresh when the current player hash is not known
  /// locally. Returns true only when the active table changed.
  Future<bool> forceRefresh({String? missingHash}) async {
    if (!repository.enabled) return false;
    final sourceUrl = _configuredUrl();
    if (sourceUrl == null) return false;
    if (missingHash != null && await _isKnownHash(missingHash, sourceUrl)) {
      return false;
    }
    final reservation = await _reserveUnknownHashRefresh(sourceUrl);
    if (reservation == null) return false;
    try {
      final result =
          await _refresh(sourceUrl, true, skipRecentAttempt: missingHash != null);
      if (!result.requestAttempted) {
        await _releaseUnknownHashRefresh(sourceUrl, reservation);
      }
      return result.changed;
    } on ZoozyCancellationException {
      await _releaseUnknownHashRefresh(sourceUrl, reservation);
      rethrow;
    }
  }

  /// Force a conditional refresh after a deciphered URL is rejected by the
  /// CDN. This is intentionally separate from unknown-hash cooldown: a
  /// stale or wrong solver can produce a bad signature without throwing an
  /// extraction exception.
  Future<bool> refreshAfterStreamRejection() async {
    if (!repository.enabled) return false;
    final sourceUrl = _configuredUrl();
    if (sourceUrl == null) return false;
    final reservation = await _reserveStreamRejectionRefresh(sourceUrl);
    if (reservation == null) return false;
    try {
      final result = await _refresh(sourceUrl, true);
      if (!result.requestAttempted) {
        await _releaseStreamRejectionRefresh(sourceUrl, reservation);
      }
      return result.changed;
    } on ZoozyCancellationException {
      await _releaseStreamRejectionRefresh(sourceUrl, reservation);
      rethrow;
    }
  }

  Future<int?> _reserveUnknownHashRefresh(String sourceUrl) =>
      mutex.lock(() {
        final now = _cooldownNowMs();
        if (_withinCooldown(lastUnknownHashRefreshSourceUrl,
            lastUnknownHashRefreshAtMs, sourceUrl, now)) {
          return null;
        }
        lastUnknownHashRefreshSourceUrl = sourceUrl;
        lastUnknownHashRefreshAtMs = now;
        return now;
      });

  Future<int?> _reserveStreamRejectionRefresh(String sourceUrl) =>
      mutex.lock(() {
        final now = _cooldownNowMs();
        if (_withinCooldown(lastStreamRejectionRefreshSourceUrl,
            lastStreamRejectionRefreshAtMs, sourceUrl, now)) {
          return null;
        }
        lastStreamRejectionRefreshSourceUrl = sourceUrl;
        lastStreamRejectionRefreshAtMs = now;
        return now;
      });

  Future<void> _releaseUnknownHashRefresh(
    String sourceUrl,
    int reservedAt,
  ) =>
      mutex.lock(() {
        if (lastUnknownHashRefreshSourceUrl == sourceUrl &&
            lastUnknownHashRefreshAtMs == reservedAt) {
          lastUnknownHashRefreshSourceUrl = null;
          lastUnknownHashRefreshAtMs = 0;
        }
      });

  Future<void> _releaseStreamRejectionRefresh(
    String sourceUrl,
    int reservedAt,
  ) =>
      mutex.lock(() {
        if (lastStreamRejectionRefreshSourceUrl == sourceUrl &&
            lastStreamRejectionRefreshAtMs == reservedAt) {
          lastStreamRejectionRefreshSourceUrl = null;
          lastStreamRejectionRefreshAtMs = 0;
        }
      });

  Future<RefreshResult> _refresh(
    String sourceUrl,
    bool force, {
    bool skipRecentAttempt = false,
  }) =>
      refreshMutex.lock(() async {
        if (_configuredUrl() != sourceUrl) return RefreshResult(false, false);
        final now = _nowMs();
        if (!force && await _hasFreshCache(sourceUrl, now)) {
          return RefreshResult(false, false);
        }
        if ((!force || skipRecentAttempt) &&
            _hasRecentRefreshAttempt(sourceUrl, _cooldownNowMs())) {
          await mutex.lock(() async {
            _ensureLoadedFromCache(sourceUrl);
          });
          return RefreshResult(false, false);
        }

        final cachedEtag = await mutex.lock(() {
          _ensureLoadedFromCache(sourceUrl);
          return (configSourceUrl == sourceUrl &&
                  repository.cachedSourceUrl == sourceUrl &&
                  repository.cachedEtag.trim().isNotEmpty)
              ? repository.cachedEtag
              : null;
        });
        RestrictedTextResponse? response;
        try {
          final validatedSourceUrl = validatedSourceUrlOrNull(sourceUrl);
          if (validatedSourceUrl == null) return RefreshResult(false, false);

          Future<RestrictedTextResponse> fetch(String? etag) =>
              getTextWithoutRedirects(
                _httpClient,
                validatedSourceUrl,
                MAX_CONFIG_RESPONSE_BYTES,
                configure: (b) {
                  b.header('User-Agent', OKHTTP_USER_AGENT);
                  b.header('Accept', 'application/json');
                  if (etag != null) b.header('If-None-Match', etag);
                  b.timeout(
                    requestTimeoutMillis: REQUEST_TIMEOUT_MS,
                    connectTimeoutMillis: REQUEST_TIMEOUT_MS,
                    socketTimeoutMillis: REQUEST_TIMEOUT_MS,
                  );
                },
              );
          final first = await fetch(cachedEtag);
          final usable =
              await mutex.lock(() => configSourceUrl == sourceUrl);
          response =
              (first.statusCode == 304 && !usable) ? await fetch(null) : first;
        } on ZoozyCancellationException {
          rethrow;
        } catch (e) {
          logW(_logger, TAG,
              'Remote player config refresh failed (${_logType(e)})');
        }

        lastRefreshAttemptSourceUrl = sourceUrl;
        lastRefreshAttemptAtMs = _cooldownNowMs();

        return await mutex.lock(() {
          if (_configuredUrl() != sourceUrl) return RefreshResult(false, true);
          if (response == null) {
            _ensureLoadedFromCache(sourceUrl);
            return RefreshResult(false, true);
          }
          final status = response.statusCode;
          final responseEtag = response.headers['etag'];
          if (status == 304) {
            if (configSourceUrl != sourceUrl) {
              return RefreshResult(false, true);
            }
            final fetchedAt = _nowMs();
            repository.cachedAtMs = fetchedAt;
            if (responseEtag != null && responseEtag.trim().isNotEmpty) {
              repository.cachedEtag = responseEtag;
            }
            _ensureLoadedFromCache(sourceUrl);
            logD(_logger, TAG, 'Remote player configs unchanged (304)');
            return RefreshResult(false, true);
          }
          if (status < 200 || status > 299) {
            logW(_logger, TAG, 'Remote player configs HTTP $status');
            _ensureLoadedFromCache(sourceUrl);
            return RefreshResult(false, true);
          }

          final body = response.body;
          if (body == null) return RefreshResult(false, true);
          final result = RemotePlayerConfigParser.parse(body);
          if (result is ParseResultSuccess) {
            final changed = _applyConfigs(sourceUrl, result.configs);
            repository.cachedJson = body;
            repository.cachedAtMs = _nowMs();
            repository.cachedSourceUrl = sourceUrl;
            repository.cachedEtag = responseEtag ?? '';
            logD(
              _logger,
              TAG,
              'Remote player configs applied (${result.configs.length} entries) '
              'changed=$changed epoch=$configEpoch',
            );
            return RefreshResult(changed, true);
          }
          final reason = result is ParseResultFailure ? result.reason : '';
          logW(_logger, TAG, 'Remote player configs rejected: $reason');
          _ensureLoadedFromCache(sourceUrl);
          return RefreshResult(false, true);
        });
      });

  Future<int?> getCachedSignatureTimestamp(String playerUrl) async {
    if (!repository.enabled) return null;
    final hash = RemotePlayerConfigParser.extractPlayerHash(playerUrl);
    if (hash == null) return null;
    return await mutex.lock(() {
      final sourceUrl = _configuredUrl();
      if (sourceUrl != null) {
        _ensureLoadedFromCache(sourceUrl);
        if (configSourceUrl == sourceUrl) {
          final config = configs[hash];
          if (config != null) return config.signatureTimestamp;
        }
      }
      final url = _legacyConfigUrl(hash);
      if (url == null) return null;
      final cached = legacyTimestampCache[(url, hash)];
      return (cached != null && _hasFreshAge(cached.fetchedAtMs, _nowMs()))
          ? cached.value
          : null;
    });
  }

  Future<int?> getSignatureTimestamp(String playerUrl) async =>
      (await getConfig(playerUrl))?.signatureTimestamp ??
      await _getLegacySignatureTimestamp(playerUrl);

  Future<ConfigSnapshot> cachedConfigSnapshot(String playerUrl) =>
      mutex.lock(() {
        final sourceUrl = repository.enabled ? _configuredUrl() : null;
        if (sourceUrl != null) _ensureLoadedFromCache(sourceUrl);
        final hash = RemotePlayerConfigParser.extractPlayerHash(playerUrl);
        final config = (sourceUrl != null &&
                configSourceUrl == sourceUrl &&
                hash != null)
            ? configs[hash]
            : null;
        return ConfigSnapshot(config, configEpoch);
      });

  Future<HardcodedPlayerConfig?> getConfig(String playerUrl) async {
    if (!repository.enabled) return null;
    final hash = RemotePlayerConfigParser.extractPlayerHash(playerUrl);
    if (hash == null) return null;
    final sourceUrl = _configuredUrl();
    if (sourceUrl == null) return null;
    final fresh = await _hasFreshCache(sourceUrl, _nowMs());
    if (!fresh) {
      // Serve a known player from the stale table and revalidate in the
      // background, keeping the refresh round-trip off the playback path.
      // Unknown hashes still wait for the refresh.
      final known = await mutex
          .lock(() => configSourceUrl == sourceUrl ? configs[hash] : null);
      if (known != null) {
        refreshInBackground();
        return known;
      }
    }
    if (!fresh) await refreshIfStale();
    return await mutex
        .lock(() => configSourceUrl == sourceUrl ? configs[hash] : null);
  }

  void refreshInBackground({String? missingHash}) {
    if (backgroundRefresh != null) return;
    final task = backgroundScope.launch(() async {
      try {
        await refreshIfStale();
        if (missingHash != null) await forceRefresh(missingHash: missingHash);
      } on ZoozyCancellationException {
        rethrow;
      } catch (_) {
        // refresh() already records the attempt; the next lookup retries
        // after its cooldown.
      }
    });
    backgroundRefresh =
        task.whenComplete(() => backgroundRefresh = null).catchError((_) {});
  }

  Future<bool> _isKnownHash(
    String hash,
    String sourceUrl,
  ) =>
      mutex.lock(() {
        _ensureLoadedFromCache(sourceUrl);
        return (configSourceUrl == sourceUrl && configs.containsKey(hash));
      });

  bool _applyConfigs(
    String sourceUrl,
    Map<String, HardcodedPlayerConfig> newConfigs,
  ) {
    final changed = configSourceUrl != sourceUrl || !_mapEquals(configs, newConfigs);
    configs = newConfigs;
    configSourceUrl = sourceUrl;
    if (changed) _configEpoch += 1;
    return changed;
  }

  Future<bool> _hasFreshCache(
    String sourceUrl,
    int now,
  ) =>
      mutex.lock(() {
        _ensureLoadedFromCache(sourceUrl);
        return configSourceUrl == sourceUrl &&
            repository.cachedSourceUrl == sourceUrl &&
            _hasFreshAge(repository.cachedAtMs, now);
      });

  bool _hasFreshAge(
    int fetchedAtMs,
    int now,
  ) =>
      now >= fetchedAtMs &&
      now - fetchedAtMs >= 0 &&
      now - fetchedAtMs < REFRESH_TTL_MS;

  bool _hasRecentRefreshAttempt(
    String sourceUrl,
    int now,
  ) =>
      lastRefreshAttemptSourceUrl == sourceUrl &&
      now - lastRefreshAttemptAtMs >= 0 &&
      now - lastRefreshAttemptAtMs < FAILURE_RETRY_MS;

  bool _withinCooldown(
    String? previousSourceUrl,
    int previousAtMs,
    String sourceUrl,
    int now,
  ) =>
      previousSourceUrl == sourceUrl &&
      now >= previousAtMs &&
      now - previousAtMs >= 0 &&
      now - previousAtMs < FAILURE_REFRESH_COOLDOWN_MS;

  void _ensureLoadedFromCache(String sourceUrl) {
    if (configSourceUrl == sourceUrl) return;
    if (repository.cachedSourceUrl != sourceUrl) return;
    final cached = repository.cachedJson;
    if (cached.trim().isEmpty) {
      repository.cachedEtag = '';
      repository.cachedAtMs = 0;
      return;
    }
    final result = RemotePlayerConfigParser.parse(cached);
    if (result is ParseResultSuccess) {
      _applyConfigs(sourceUrl, result.configs);
    } else if (result is ParseResultFailure) {
      repository.cachedEtag = '';
      repository.cachedAtMs = 0;
      repository.cachedJson = '';
      logW(_logger, TAG, 'Cached remote player configs rejected: ${result.reason}');
    }
  }

  Future<int?> _getLegacySignatureTimestamp(String playerUrl) async {
    if (!repository.enabled) return null;
    final playerHash = RemotePlayerConfigParser.extractPlayerHash(playerUrl);
    if (playerHash == null) return null;
    final url = _legacyConfigUrl(playerHash);
    if (url == null) return null;
    final key = (url, playerHash);
    while (true) {
      Completer<int?>? download;
      var ownsDownload = false;
      int? cacheHit = 0;
      var hit = false;
      await mutex.lock(() {
        final cached = legacyTimestampCache.remove(key);
        if (cached != null && _hasFreshAge(cached.fetchedAtMs, _nowMs())) {
          legacyTimestampCache[key] = cached;
          hit = true;
          cacheHit = cached.value;
          return;
        }
        final existing = legacyTimestampDownloads[key];
        if (existing != null) {
          download = existing;
        } else {
          final created = Completer<int?>();
          legacyTimestampDownloads[key] = created;
          download = created;
          ownsDownload = true;
        }
      });
      if (hit) return cacheHit;
      final activeDownload = download!;
      if (!ownsDownload) {
        try {
          return await activeDownload.future;
        } on ZoozyCancellationException {
          // A cancelled owner does not cancel a live waiter; it may reserve
          // its own download.
          await mutex.lock(() {
            if (identical(legacyTimestampDownloads[key], activeDownload)) {
              legacyTimestampDownloads.remove(key);
            }
          });
          continue;
        }
      }

      try {
        int? value;
        try {
          final response = await getTextWithoutRedirects(
            _httpClient,
            Uri.parse(url),
            MAX_CONFIG_RESPONSE_BYTES,
            configure: (b) {
              b.header('User-Agent', OKHTTP_USER_AGENT);
              b.header('Accept', 'application/json');
              b.timeout(
                requestTimeoutMillis: REQUEST_TIMEOUT_MS,
                connectTimeoutMillis: REQUEST_TIMEOUT_MS,
                socketTimeoutMillis: REQUEST_TIMEOUT_MS,
              );
            },
          );
          final body = response.body;
          if (body != null) {
            value = RemotePlayerConfigParser.parseLegacySignatureTimestamp(
                body, playerHash);
          }
        } on ZoozyCancellationException {
          rethrow;
        } catch (e) {
          logD(
            _logger,
            TAG,
            'Legacy player config timestamp unavailable hash=$playerHash '
            'type=${_logType(e)}',
          );
        }
        final result = await mutex.lock(() {
          legacyTimestampCache[key] = CachedLegacyTimestamp(value, _nowMs());
          while (legacyTimestampCache.length >
              MAX_LEGACY_TIMESTAMP_CACHE_ENTRIES) {
            final firstKey = legacyTimestampCache.keys.first;
            legacyTimestampCache.remove(firstKey);
          }
          if (identical(legacyTimestampDownloads[key], activeDownload)) {
            legacyTimestampDownloads.remove(key);
          }
          return value;
        });
        activeDownload.complete(result);
        return result;
      } catch (e) {
        // NonCancellable cleanup: wake waiters before contending on the
        // cache lock during cancellation cleanup.
        activeDownload.completeError(e);
        unawaited(activeDownload.future.catchError((_) => 0));
        await mutex.lock(() {
          if (identical(legacyTimestampDownloads[key], activeDownload)) {
            legacyTimestampDownloads.remove(key);
          }
        });
        rethrow;
      }
    }
  }

  String? _legacyConfigUrl(String playerHash) {
    final configured = repository.sourceUrl.trim();
    if (configured.isEmpty ||
        configured == LEGACY_FARADAY_CONFIG_URL ||
        configured.substringBefore('?').endsWith('/player_configs.json')) {
      return null;
    }
    final candidate = configured
        .replaceAll('{playerHash}', playerHash)
        .replaceAll('{playerTag}', 'player-$playerHash');
    return validatedSourceUrlOrNull(candidate) != null ? candidate : null;
  }

  String? _configuredUrl() {
    final configured = repository.sourceUrl.trim();
    if (configured.isEmpty) return null;
    String? candidate;
    if (configured == LEGACY_FARADAY_CONFIG_URL) {
      candidate = repository.defaultSourceUrl;
    } else if (configured.substringBefore('?').endsWith('/player_configs.json')) {
      candidate = configured;
    }
    if (candidate == null) return null;
    return validatedSourceUrlOrNull(candidate) != null ? candidate : null;
  }

  Uri? validatedSourceUrlOrNull(String value) {
    Uri url;
    try {
      url = Uri.parse(value);
    } catch (_) {
      return null;
    }
    final segmentsOk = url.path.split('/').every((segment) {
      String decoded;
      try {
        decoded = Uri.decodeComponent(segment);
      } catch (_) {
        return false;
      }
      return decoded != '.' && decoded != '..';
    });
    if (!segmentsOk) return null;
    final path = url.path;
    final bool hostAllowed;
    switch (url.host) {
      case 'raw.githubusercontent.com':
        hostAllowed = path.startsWith('/MetrolistGroup/faraday/');
      case 'cdn.jsdelivr.net':
        hostAllowed = path.startsWith('/gh/MetrolistGroup/faraday@');
      case 'github.com':
        hostAllowed =
            path.startsWith('/MetrolistGroup/faraday/releases/download/');
      default:
        hostAllowed = false;
    }
    final ok = url.scheme == 'https' &&
        url.port == 443 &&
        url.userInfo.isEmpty &&
        hostAllowed;
    return ok ? url : null;
  }

  static String _logType(Object e) => e.runtimeType.toString();
}

/// // data class
class CachedLegacyTimestamp {
  final int? value;
  final int fetchedAtMs;

  const CachedLegacyTimestamp(this.value, this.fetchedAtMs);
}

/// // data class
class RefreshResult {
  final bool changed;
  final bool requestAttempted;

  const RefreshResult(this.changed, this.requestAttempted);
}

/// // data class
class ConfigSnapshot {
  final HardcodedPlayerConfig? config;
  final int epoch;

  const ConfigSnapshot(this.config, this.epoch);
}

bool _mapEquals(
  Map<String, HardcodedPlayerConfig> a,
  Map<String, HardcodedPlayerConfig> b,
) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
