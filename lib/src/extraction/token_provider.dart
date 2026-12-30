/// Port of `extraction/TokenProvider.kt`.
library;

import 'dart:async';

import 'strategy/playback_client_manifest.dart' show PoTokenProviderKind;

final Duration TV_BEARER_MINIMUM_LIFETIME = Duration(seconds: 8);

// data class
class TokenProviderCapabilities {
  final Set<PoTokenProviderKind> providers;
  final bool usesWebView;

  const TokenProviderCapabilities({
    this.providers = const {},
    this.usesWebView = false,
  });
}

/// Implementations handle sensitive cookies and attestation tokens; never log
/// their values.
abstract class TokenProvider {
  TokenProviderCapabilities get capabilities =>
      const TokenProviderCapabilities();

  /// Cookie and returned token values are sensitive and must not be logged.
  ///
  /// Kotlin declares the 3-argument and the 4-argument (kinds) `getPoToken`
  /// overloads; the kinds variant is [getPoTokenForKinds] in Dart.
  Future<PoTokenResult?> getPoToken(
    String videoId,
    String visitorData, [
    String? cookie,
  ]);

  /// Non-blocking memory cache lookup; returns null when no ready token is
  /// already cached.
  PoTokenResult? peekCachedPoToken(
    String videoId,
    String visitorData, [
    String? cookie,
  ]) =>
      null;

  /// Whether a token of any of [kinds] can be minted. Providers that start a
  /// runtime on demand may accept kinds that [capabilities] does not list yet.
  bool supportsPoTokenKinds(Set<PoTokenProviderKind> kinds) =>
      kinds.any((k) => capabilities.providers.contains(k));

  /// Like the three-argument overload, for providers whose mints differ:
  /// returns only a token of [acceptedKinds].
  Future<PoTokenResult?> getPoTokenForKinds(
    String videoId,
    String visitorData,
    String? cookie,
    Set<PoTokenProviderKind> acceptedKinds,
  ) =>
      supportsPoTokenKinds(acceptedKinds)
          ? getPoToken(videoId, visitorData, cookie)
          : Future<PoTokenResult?>.value(null);

  Future<void> prewarm([String? cookie]) async {}

  Future<void> invalidateAttestation() async {}

  /// Releases runtimes and cached tokens, for example while the app is idle. A
  /// later request starts them again.
  Future<void> close() async {}
}

class UnavailableTokenProvider extends TokenProvider {
  @override
  Future<PoTokenResult?> getPoToken(
    String videoId,
    String visitorData, [
    String? cookie,
  ]) async => null;
}

/// A host-acquired, short-lived bearer credential scoped to one existing TV
/// player profile. The host owns consent, secure storage, refresh, and
/// revocation.
class TvBearerCredential {
  final String profileId;
  final DateTime expiresAt;
  final int sessionGeneration;
  final String? visitorData;
  final String _bearerValue;

  TvBearerCredential._(
    String value,
    this.profileId,
    this.expiresAt,
    this.sessionGeneration,
    this.visitorData,
  ) : _bearerValue = value;

  factory TvBearerCredential(
    String value,
    String profileId,
    DateTime expiresAt,
    int sessionGeneration, [
    String? visitorData,
  ]) {
    if (value.length < 1 ||
        value.length > _maxBearerLength ||
        !value.runes.every((c) => c >= 0x21 && c <= 0x7e)) {
      throw ArgumentError('TV bearer credential must be a bounded header-safe value');
    }
    if (!_approvedProfileIds.contains(profileId)) {
      throw ArgumentError('Invalid TV bearer profile ID');
    }
    if (sessionGeneration < 0) {
      throw ArgumentError('TV bearer session generation must be non-negative');
    }
    if (visitorData != null &&
        (visitorData.length > _maxVisitorDataLength ||
            !visitorData.runes.every((c) => c >= 0x21 && c <= 0x7e))) {
      throw ArgumentError('TV bearer visitor data is not header-safe');
    }
    return TvBearerCredential._(
        value, profileId, expiresAt, sessionGeneration, visitorData);
  }

  @override
  String toString() =>
      'TvBearerCredential('
      'value=present, '
      'profileId=$profileId, '
      'expiresAt=$expiresAt, '
      'sessionGeneration=$sessionGeneration, '
      'visitorData=${_presence(visitorData)})';

  String bearerValue() => _bearerValue;

  bool isUsableFor(
    int generation, {
    Duration minimumLifetime = Duration.zero,
    DateTime Function()? now,
  }) =>
      sessionGeneration == generation &&
      expiresAt.isAfter((now ?? DateTime.now()).add(minimumLifetime));

  static String _presence(String? value) =>
      value == null || value.trim().isEmpty ? 'missing' : 'present';

  static const int _maxBearerLength = 4096;
  static const int _maxVisitorDataLength = 4096;
  static const Set<String> _approvedProfileIds = {
    'TVHTML5',
    'TVHTML5_DOWNGRADED',
  };
}

/// Called for each explicit TV discovery request; implementations must not
/// return stale account credentials.
abstract class TvBearerCredentialProvider {
  Future<TvBearerCredential?> getCredential(
    String videoId,
    int sessionGeneration,
  );

  /// Return false when host-owned logout, revocation, or account replacement
  /// invalidated [credential].
  Future<bool> isCredentialCurrent(TvBearerCredential credential);
}

// data class
class PoTokenResult {
  final String playerRequestToken;
  final String streamingDataToken;
  final String visitorData;

  const PoTokenResult(
    this.playerRequestToken,
    this.streamingDataToken,
    this.visitorData,
  );

  @override
  String toString() =>
      'PoTokenResult('
      'playerRequestToken=${_presence(playerRequestToken)}, '
      'streamingDataToken=${_presence(streamingDataToken)}, '
      'visitorData=${_presence(visitorData)})';

  static String _presence(String value) =>
      value.trim().isEmpty ? 'missing' : 'present';
}
