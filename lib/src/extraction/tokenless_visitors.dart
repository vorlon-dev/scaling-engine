/// Port of `extraction/TokenlessVisitors.kt`.
library;

import '../utils/mutex.dart';
import '../utils/utils.dart' show monotonicMillis;

/// The visitor ID that clients without account data and PO tokens send.
///
/// YouTube decides per visitor whether such a client works: some always get an
/// empty player response, others lose their media after the first minute. The
/// assignment stays with the visitor, so a host that stores one would fail on
/// every song. These clients work with any visitor, so a refused one is
/// replaced for them and the session keeps its own.
class TokenlessVisitors {
  /// Kotlin takes a `TimeSource`; the Dart port measures with
  /// [monotonicMillis] marks.
  final Future<String?> Function() fetch;

  TokenlessVisitors(this.fetch);

  String? _replacement; // AtomicReference in Kotlin.
  _Checked? _checked; // AtomicReference in Kotlin.

  // Guarded by mutex.
  final Mutex _mutex = Mutex();
  int? _retryAfter;

  String visitorFor(String sessionVisitor) => _replacement ?? sessionVisitor;

  bool needsCheck(String visitor) {
    final checked = _checked;
    if (checked == null) return true;
    if (checked.visitor != visitor) return true;
    return checked.until != null && checked.until! <= monotonicMillis();
  }

  /// Without [forGood] the check gave no answer, so it runs again after a
  /// while instead of delaying every song.
  void markChecked(
    String visitor,
    bool forGood,
  ) {
    final result = _Checked(
      visitor,
      forGood ? null : monotonicMillis() + _retryDelayMs,
    );
    final known = _checked;
    // A check that ran alongside may already have had a definite answer.
    if (!forGood &&
        known != null &&
        known.visitor == visitor &&
        known.until == null) {
      return;
    }
    _checked = result;
  }

  /// Runs [attempt] with visitors other than [refused] and keeps the first one
  /// that gets a result. When YouTube refuses all of them, the video or the
  /// network is more likely at fault, so further calls do nothing for a while.
  Future<T?> replace<T>(
    String refused,
    Future<T?> Function(String visitor) attempt,
  ) =>
      _mutex.lock(() async {
        final current = _replacement;
        // Another extraction replaced it while this one waited for its answer.
        if (current != null && current != refused) {
          final result = await attempt(current);
          if (result != null) return result;
        }
        if (_retryAfter != null && _retryAfter! > monotonicMillis()) {
          return null;
        }
        for (var i = 0; i < _maxCandidates; i++) {
          final fresh = await fetch();
          if (fresh == null ||
              fresh.trim().isEmpty ||
              fresh == refused ||
              fresh == current) {
            break; // return@repeat
          }
          final result = await attempt(fresh);
          if (result != null) {
            _replacement = fresh;
            return result;
          }
        }
        _retryAfter = monotonicMillis() + _retryDelayMs;
        return null;
      });

  static const int _maxCandidates = 3; // About one visitor in four is refused.
  static const int _retryDelayMs = 5 * 60 * 1000; // 5.minutes
}

class _Checked {
  final String visitor;

  /// Monotonic-milliseconds mark; null when the answer is definite.
  final int? until;

  const _Checked(this.visitor, this.until);
}
