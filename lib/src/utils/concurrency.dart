/// Structured-concurrency helpers replacing Kotlin coroutines: cooperative
/// cancellation tokens, scopes (SupervisorJob equivalents), retry delays.
library;

import 'dart:async';

import '../errors.dart';

/// Cooperative cancellation token, standing in for Kotlin `Job`
/// cancellation. Tasks check [isCancelled] (or call [ensureActive]) at await
/// points; cancelling a scope marks its tokens cancelled.
class CancellationToken {
  var _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List.of(_listeners)) {
      listener();
    }
    _listeners.clear();
  }

  /// Throws [ZoozyCancellationException] when already cancelled.
  void ensureActive() {
    if (_cancelled) throw ZoozyCancellationException('Scope was cancelled');
  }

  /// Completes when this token is cancelled.
  Future<void> get whenCancelled {
    if (_cancelled) return Future<void>.value();
    final completer = Completer<void>();
    _listeners.add(completer.complete);
    return completer.future;
  }
}

typedef RetryDelay = FutureOr<void> Function(Duration delay);

/// Default retry delay: `delay(it)`.
Future<void> defaultRetryDelay(Duration delay) => Future<void>.delayed(delay);

/// A task scope owning a [CancellationToken] — the SupervisorJob analogue.
/// `launch` runs a task that keeps running independently; `cancel` marks the
/// token and awaits tracked completions (best-effort cooperative join).
class TaskScope {
  final CancellationToken token = CancellationToken();
  final List<Future<void>> _tasks = [];
  var _closed = false;

  bool get isCancelled => token.isCancelled;

  /// `scope.launch { }` — fire-and-forget task inside this scope.
  Future<T> launch<T>(FutureOr<T> Function() body) async {
    token.ensureActive();
    final done = Completer<void>();
    final tracked = done.future;
    _tasks.add(tracked);
    try {
      final result = await body();
      return result;
    } finally {
      done.complete();
      _tasks.remove(tracked);
    }
  }

  /// Cancels the scope and waits for tracked tasks to settle.
  Future<void> cancel() async {
    _closed = true;
    token.cancel();
    final pending = List.of(_tasks);
    await Future.wait(pending.map((f) => f.catchError((_) {})));
  }

  void ensureActive() => token.ensureActive();
}

/// Cancellation-aware delay: returns early when [token] is cancelled.
Future<void> cancellableDelay(Duration duration, CancellationToken token) {
  token.ensureActive();
  return Future.any<void>([
    Future<void>.delayed(duration),
    token.whenCancelled,
  ]);
}

/// `withTimeoutOrNull(duration) { ... }` analogue.
Future<T?> withTimeoutOrNull<T>(Duration timeout, Future<T> Function() body) async {
  try {
    return await body().timeout(timeout);
  } on TimeoutException {
    return null;
  }
}
