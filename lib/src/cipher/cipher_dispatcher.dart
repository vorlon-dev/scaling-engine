/// Port of `cipher/CipherDispatcher.kt` merged with its platform actuals
/// (`CipherDispatcher.jvm.kt`, `CipherDispatcher.native.kt`).
///
/// The Kotlin common code declares `expect val cipherDispatcher` — the
/// dispatch seam for cipher work. The JVM actual reuses
/// `Dispatchers.Default`. The native actual runs the cipher through
/// QuackJS on a dedicated `NSThread` with a 16 MiB stack, reused across
/// dispatches, because QuackJS recursion over player code needs more
/// stack than the 512 KB GCD worker threads provide and an overflow there
/// ends the process.
///
/// Dart has no coroutine dispatchers: code already runs on the platform
/// event loop, so the default dispatch is the identity. Hosts that run
/// the cipher engine on a dedicated isolate (mirroring the native
/// large-stack worker) install their own runner here; the library never
/// swaps it itself.
library;

import 'dart:async';

/// Runs a block of cipher work, returning its result — the
/// `withContext(cipherDispatcher) { … }` analogue.
typedef CipherDispatcher = Future<T> Function<T>(FutureOr<T> Function() block);

/// `internal expect val cipherDispatcher: CoroutineDispatcher` — as a
/// host-replaceable dispatch function. The identity default matches the
/// JVM actual (`Dispatchers.Default`): work continues on the caller's
/// event loop.
CipherDispatcher cipherDispatcher = _dispatchInline;

Future<T> _dispatchInline<T>(FutureOr<T> Function() block) =>
    Future<T>.sync(block);
