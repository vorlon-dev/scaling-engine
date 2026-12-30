/// Port of `extraction/strategy/ClientHealthTracker.kt`.
library;

import '../../extraction_models.dart';
import '../../utils/utils.dart';
import 'playback_client_manifest.dart';

enum ClientFailureKind {
  PLAYER_REQUEST,
  PLAYABILITY,
  TOKEN,
  MEDIA_FORBIDDEN,
  MEDIA_FAILURE,
}

enum ClientHealthContent {
  NORMAL,
  EXPLICIT,
  KIDS,
  AGE_RESTRICTED,
  LIVE,
  UPLOAD,
}

// data class
class ClientHealthScope {
  final ClientHealthContent content;
  final bool authenticated;
  final bool wantVideo;

  const ClientHealthScope({
    required this.content,
    required this.authenticated,
    required this.wantVideo,
  });

  @override
  bool operator ==(Object other) =>
      other is ClientHealthScope &&
      other.content == content &&
      other.authenticated == authenticated &&
      other.wantVideo == wantVideo;

  @override
  int get hashCode =>
      Object.hash(content, authenticated, wantVideo);

  static ClientHealthScope from(
    ContentHints hints,
    bool authenticated,
  ) =>
      ClientHealthScope(
        content: ClientHealthScope.contentFor(hints),
        authenticated: authenticated,
        wantVideo: hints.wantVideo,
      );

  static ClientHealthContent contentFor(ContentHints hints) {
    if (hints.isUploaded == true) return ClientHealthContent.UPLOAD;
    if (hints.isLive == true) return ClientHealthContent.LIVE;
    if (hints.isAgeRestricted == true) return ClientHealthContent.AGE_RESTRICTED;
    if (hints.isKidsContent == true) return ClientHealthContent.KIDS;
    if (hints.isExplicit == true) return ClientHealthContent.EXPLICIT;
    return ClientHealthContent.NORMAL;
  }
}

abstract class ClientHealthMonitor {
  int scoreAdjustment(String clientId, [ClientHealthScope? scope]) => 0;

  void recordSuccess(String clientId, [ClientHealthScope? scope]) {}

  void recordFailure(String clientId, ClientFailureKind kind, [ClientHealthScope? scope]) {}

  static final ClientHealthMonitor NONE = _NoneClientHealthMonitor();
}

class _NoneClientHealthMonitor extends ClientHealthMonitor {}

/// Map key; structural equality.
class _Key {
  final String clientId;
  final ClientHealthScope? scope;

  const _Key(this.clientId, this.scope);

  @override
  bool operator ==(Object other) =>
      other is _Key && other.clientId == clientId && other.scope == scope;

  @override
  int get hashCode => Object.hash(clientId, scope);
}

class _Health {
  final int consecutiveFailures;
  final int cooldownUntilMs;
  final int lastFailureAtMs;

  const _Health(this.consecutiveFailures, this.cooldownUntilMs, this.lastFailureAtMs);
}

class _State {
  final int generation;
  final Map<_Key, _Health> health;

  const _State(this.generation, this.health);
}

/// Process-local default used when the host supplies no monitor, so a client
/// that keeps timing out stops leading every extraction. Nothing is
/// persisted, and entries are bounded.
///
/// Ported from `InMemoryClientHealthMonitor` (the Kotlin atomic-reference
/// compare-and-set loop collapses to plain assignments on Dart's single
/// event loop).
class InMemoryClientHealthMonitor implements ClientHealthMonitor {
  final int Function() _sessionGeneration;
  final int Function() _nowMs;

  InMemoryClientHealthMonitor({
    int Function() sessionGeneration = _zeroGeneration,
    int Function() nowMs = epochMillis,
  })  : _sessionGeneration = sessionGeneration,
        _nowMs = nowMs;

  static int _zeroGeneration() => 0;

  _State _state = const _State(0, {});

  @override
  int scoreAdjustment(String clientId, [ClientHealthScope? scope]) {
    final now = _nowMs();
    if (_state.generation != _sessionGeneration()) {
      _update((health) => health);
    }
    final health = _state.health;
    final entries = <_Health>[];
    final clientWide = health[_Key(clientId, null)];
    if (clientWide != null) entries.add(clientWide);
    if (scope != null) {
      final scoped = health[_Key(clientId, scope)];
      if (scoped != null) entries.add(scoped);
    }
    // The library only reports failures, so old ones must fade out or a
    // client would stay demoted forever.
    return entries
        .where((it) => now - it.lastFailureAtMs < failureMemoryMs)
        .fold<int>(0, (total, it) {
      final capped = it.consecutiveFailures < maxConsecutiveFailures
          ? it.consecutiveFailures
          : maxConsecutiveFailures;
      return total + (-capped * failurePenalty) -
          (it.cooldownUntilMs > now ? cooldownPenalty : 0);
    });
  }

  @override
  void recordSuccess(String clientId, [ClientHealthScope? scope]) =>
      _update((health) {
        final next = Map.of(health)..remove(_Key(clientId, scope));
        return next;
      });

  @override
  void recordFailure(
    String clientId,
    ClientFailureKind kind, [
    ClientHealthScope? scope,
  ]) =>
      recordFailureWithGeneration(
        clientId,
        kind,
        scope,
        _sessionGeneration(),
      );

  void recordFailureWithGeneration(
    String clientId,
    ClientFailureKind kind,
    ClientHealthScope? scope,
    int generation,
  ) {
    final now = _nowMs();
    _update(
      expectedGeneration: generation,
      (health) {
        final key = _Key(clientId, scope);
        final previous = health[key];
        final remembered = previous != null &&
            now - previous.lastFailureAtMs < failureMemoryMs;
        final consecutive = (remembered ? previous!.consecutiveFailures : 0) + 1;
        final cooldownMs = kind == ClientFailureKind.MEDIA_FORBIDDEN
            ? forbiddenCooldownMs
            : consecutive >= failuresBeforeCooldown
                ? defaultCooldownMs
                : 0;
        // Re-inserting moves the key to the end, so trimming drops the least
        // recently updated entries.
        final next = Map.of(health)..remove(key);
        next[key] = _Health(consecutive, now + cooldownMs, now);
        if (next.length <= maxEntries) return next;
        final entries = next.entries.toList();
        final kept = entries.sublist(entries.length - maxEntries);
        return Map.fromEntries(kept.map((entry) => MapEntry(entry.key, entry.value)));
      },
    );
  }

  void _update(
    Map<_Key, _Health> Function(Map<_Key, _Health> health) transform, {
    int? expectedGeneration,
  }) {
    final current = _state;
    final generation = _sessionGeneration();
    if (expectedGeneration != null && expectedGeneration != generation) return;
    // Generation also changes for visitor/locale updates: conservatively
    // forget authenticated learning.
    Map<_Key, _Health> health;
    if (current.generation == generation) {
      health = current.health;
    } else {
      health = {
        for (final entry in current.health.entries)
          if (entry.key.scope?.authenticated != true) entry.key: entry.value
      };
    }
    _state = _State(generation, transform(health));
  }

  static const int maxConsecutiveFailures = 5;
  static const int failurePenalty = 18;
  static const int cooldownPenalty = 1000;
  static const int failuresBeforeCooldown = 2;
  static const int defaultCooldownMs = 2 * 60 * 1000;
  static const int forbiddenCooldownMs = 10 * 60 * 1000;
  static const int maxEntries = 128;
  static const int failureMemoryMs = 10 * 60 * 1000;
}
