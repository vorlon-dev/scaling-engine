/// Port of `extraction/potoken/PoTokenMintCache.kt`.
library;

import 'dart:async';

import '../../errors.dart';
import '../../logger.dart';
import '../../utils/concurrency.dart';
import '../../utils/mutex.dart';
import '../../utils/utils.dart';
import '../token_provider.dart';
import 'po_token_exception.dart';

/// `internal data class MintedPoToken`.
class MintedPoToken {
  final PoTokenResult result;
  final int expiresAtMs;

  const MintedPoToken(this.result, this.expiresAtMs);

  MintedPoToken copy({int? expiresAtMs}) =>
      MintedPoToken(result, expiresAtMs ?? this.expiresAtMs);
}

/// `data class PoTokenMintCache.Request` — compared by value, never logged.
class Request {
  final String videoId;
  final Identity identity;

  const Request(this.videoId, this.identity);

  @override
  bool operator ==(Object other) =>
      other is Request && other.videoId == videoId && other.identity == identity;

  @override
  int get hashCode => Object.hash(videoId, identity);

  @override
  String toString() => 'Request(redacted)';
}

/// `data class PoTokenMintCache.Identity` — compared by value, never logged.
class Identity {
  final String visitorData;
  final String? cookie;

  const Identity(this.visitorData, this.cookie);

  @override
  bool operator ==(Object other) =>
      other is Identity &&
      other.visitorData == visitorData &&
      other.cookie == cookie;

  @override
  int get hashCode => Object.hash(visitorData, cookie);

  @override
  String toString() => 'Identity(redacted)';
}

typedef MintToken = Future<MintedPoToken> Function(Request request);

typedef ResetTokens = Future<void> Function();

/// Shares one attestation between callers. Concurrent requests for a video
/// join a single mint, which a cancelled caller does not abort, and a
/// failure pauses minting briefly instead of rerunning a slow attestation
/// for every request.
///
/// The Kotlin coroutine machinery maps to Dart as follows: `scope.async(
/// start = LAZY)` becomes a lazily started flight future; `Deferred.cancel`
/// completes the flight with [ZoozyCancellationException]; the atomic
/// reference and CAS loops collapse into plain fields on Dart's single event
/// loop; `TimeSource.Monotonic` marks become `monotonicMillis()` integers.
class PoTokenMintCache {
  final TaskScope scope;
  final InnerTubeLogger logger;
  final int Function() _nowMs;
  final MintToken _mint;
  final ResetTokens _reset;

  PoTokenMintCache({
    required this.scope,
    required this.logger,
    int Function() nowMs = epochMillis,
    required MintToken mint,
    required ResetTokens reset,
  })  : _nowMs = nowMs,
        _mint = mint,
        _reset = reset;

  Map<Request, MintedPoToken> _results = {};
  final Mutex _pendingMutex = Mutex();
  final Map<Request, _Flight> _pending = {};

  // Guarded by _mintMutex.
  final Mutex _mintMutex = Mutex();
  Identity? _mintedIdentity;
  Identity? _failedIdentity;
  // The Kotlin initial `timeSource.markNow()` is a mark that has already
  // passed; zero plays that role for `monotonicMillis()` integers.
  int _retryAfterMs = 0;

  int nowMs() => _nowMs();

  PoTokenResult? peek(Request request) {
    final minted = _results[request];
    if (minted == null) return null;
    if (nowMs() < minted.expiresAtMs) return minted.result;
    return null;
  }

  Future<PoTokenResult?> get(Request request) async {
    while (true) {
      final peeked = peek(request);
      if (peeked != null) return peeked;
      final flight = await _pendingMutex.lock(() {
        // A settled mint stays here until the next request; its token may
        // have expired since.
        _pending.removeWhere((_, settled) => settled.isCompleted || settled.isCancelled);
        return _pending.putIfAbsent(
          request,
          () => _Flight(() => scope.launch(() => mintOnce(request))),
        );
      });
      try {
        return await flight.start();
      } on ZoozyCancellationException {
        // Either this caller was cancelled, or invalidate() dropped the
        // mint and it has to start over.
        scope.token.ensureActive();
      }
    }
  }

  Future<PoTokenResult?> mintOnce(Request request) =>
      _mintMutex.lock(() async {
        final peeked = peek(request);
        if (peeked != null) return peeked;
        if (request.identity == _failedIdentity &&
            !(monotonicMillis() >= _retryAfterMs)) {
          return null;
        }
        final startedMs = monotonicMillis();
        try {
          if (_mintedIdentity != null && _mintedIdentity != request.identity) {
            await _resetLocked();
          }
          final minted = await _mint(request);
          _mintedIdentity = request.identity;
          _failedIdentity = null;
          _store(
            request,
            minted.copy(
              expiresAtMs: _minOf(minted.expiresAtMs, nowMs() + tokenLifetimeMs),
            ),
          );
          logD(logger, tag, 'PO token minted in ${monotonicMillis() - startedMs}ms');
          return minted.result;
        } catch (error) {
          if (error is ZoozyCancellationException) {
            // Kotlin resets under NonCancellable, then rethrows when the
            // caller itself is cancelled.
            await _resetLocked();
            scope.token.ensureActive();
          }
          logW(
            logger,
            tag,
            'PO token mint failed (${error.runtimeType}): '
            '${error is PoTokenException ? error.message : null}',
          );
          await _resetLocked();
          _failedIdentity = request.identity;
          _retryAfterMs = monotonicMillis() + failureCooldownMs;
          return null;
        }
      });

  void _store(Request request, MintedPoToken minted) {
    final now = nowMs();
    final live = <Request, MintedPoToken>{};
    _results.forEach((key, value) {
      if (now < value.expiresAtMs) live[key] = value;
    });
    live[request] = minted;
    if (live.length <= maxResults) {
      _results = live;
      return;
    }
    final entries = live.entries.toList();
    _results = Map.fromEntries(
      entries
          .sublist(entries.length - maxResults)
          .map((entry) => MapEntry(entry.key, entry.value)),
    );
  }

  /// Drops every token and running mint. Callers that wait for one start
  /// over with a new attestation.
  Future<void> invalidate() async {
    await _pendingMutex.lock(() async {
      for (final flight in _pending.values) {
        flight.cancel();
      }
      _pending.clear();
    });
    await _mintMutex.lock(() async {
      await _resetLocked();
      _failedIdentity = null;
    });
  }

  Future<void> _resetLocked() async {
    _results = {};
    _mintedIdentity = null;
    await _reset();
  }

  static const String tag = 'PoTokenMintCache';
  static const int maxResults = 32;
  static const int tokenLifetimeMs = 10 * 60 * 1000;
  static const int failureCooldownMs = 30 * 1000;

  static int _minOf(int a, int b) => a < b ? a : b;
}

/// One in-flight mint, the `Deferred<PoTokenResult?>` of the Kotlin source.
/// Lazily started when first awaited; `cancel` settles it with a
/// [ZoozyCancellationException] so awaiters start over.
class _Flight {
  final Future<PoTokenResult?> Function() _starter;
  Completer<PoTokenResult?>? _completer;
  bool _cancelled = false;

  _Flight(this._starter);

  bool get isCancelled => _cancelled;

  bool get isCompleted => _cancelled || (_completer?.isCompleted ?? false);

  Future<PoTokenResult?> start() {
    final existing = _completer;
    if (existing != null) return existing.future;
    if (_cancelled) {
      return Future<PoTokenResult?>.error(
        ZoozyCancellationException('Po token mint dropped'),
      );
    }
    final completer = Completer<PoTokenResult?>();
    _completer = completer;
    Future.sync(_starter)
        .then(completer.complete)
        .catchError((Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    });
    return completer.future;
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final completer = _completer;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        ZoozyCancellationException('Po token mint dropped'),
      );
    }
  }
}
