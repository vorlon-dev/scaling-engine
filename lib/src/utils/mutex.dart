/// Kotlin `Mutex`/`withLock` equivalent.
library;

import 'dart:async';

class Mutex {
  var _locked = false;
  final List<Completer<void>> _waiters = [];

  bool get isLocked => _locked;

  Future<void> _acquire() async {
    if (!_locked) {
      _locked = true;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete();
    } else {
      _locked = false;
    }
  }

  /// `mutex.withLock { ... }`.
  Future<T> lock<T>(FutureOr<T> Function() action) async {
    await _acquire();
    try {
      return await action();
    } finally {
      _release();
    }
  }
}
