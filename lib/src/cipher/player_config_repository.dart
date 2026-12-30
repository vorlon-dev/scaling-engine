/// Port of `cipher/PlayerConfigRepository.kt`.
library;

/// Host-supplied persistent storage for remote player configs.
abstract class PlayerConfigRepository {
  bool get enabled;

  String get sourceUrl;

  String get defaultSourceUrl;

  String get cachedJson;

  set cachedJson(String value);

  int get cachedAtMs;

  set cachedAtMs(int value);

  String get cachedSourceUrl;

  set cachedSourceUrl(String value);

  String get cachedEtag;

  set cachedEtag(String value);

  /// Creates a non-persistent repository with remote config loading
  /// disabled.
  static PlayerConfigRepository disabled() => _DisabledPlayerConfigRepository();
}

class _DisabledPlayerConfigRepository implements PlayerConfigRepository {
  @override
  bool get enabled => false;

  @override
  String get sourceUrl => '';

  @override
  String get defaultSourceUrl => '';

  @override
  String get cachedJson => '';

  @override
  set cachedJson(String value) {}

  @override
  int get cachedAtMs => 0;

  @override
  set cachedAtMs(int value) {}

  @override
  String get cachedSourceUrl => '';

  @override
  set cachedSourceUrl(String value) {}

  @override
  String get cachedEtag => '';

  @override
  set cachedEtag(String value) {}
}
