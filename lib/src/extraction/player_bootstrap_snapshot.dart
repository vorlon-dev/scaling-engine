/// Port of `extraction/PlayerBootstrapSnapshot.kt`.
library;

import 'dart:convert';

import '../cipher/youtube_cipher_service.dart' show validatedPlayerScriptUrl;
import '../models/youtube_locale.dart' show YouTubeLocale;
import '../json.dart' show jint, jstr;
import 'extraction_models.dart' show PlayerConfig;

/// The public part of a signed-out watch config, persisted so the first
/// cipher-dependent extraction after a restart can skip the watch-page
/// round-trip. Holds no visitor data, cookies, tokens, embed flags or media
/// URLs.
class PlayerBootstrapSnapshot {
  final int version;
  final String playerUrl;
  final int? signatureTimestamp;
  final String? clientVersion;
  final String hl;
  final String gl;
  final int savedAtMs;

  PlayerBootstrapSnapshot({
    this.version = _version,
    required this.playerUrl,
    this.signatureTimestamp,
    this.clientVersion,
    required this.hl,
    required this.gl,
    required this.savedAtMs,
  });

  /// The restored config for [locale], or null when stale, from another
  /// locale, or not a valid player URL.
  PlayerConfig? toPlayerConfig(
    YouTubeLocale locale,
    int nowMs,
    int maxAgeMs,
  ) {
    if (version != _version || hl != locale.hl || gl != locale.gl) return null;
    if (savedAtMs > nowMs || nowMs - savedAtMs > maxAgeMs) return null;
    if (signatureTimestamp != null && signatureTimestamp! <= 0) return null;
    if (clientVersion != null &&
        _clientVersionRegex.stringMatch(clientVersion!) != clientVersion) {
      return null;
    }
    try {
      validatedPlayerScriptUrl(playerUrl);
    } catch (_) {
      return null;
    }
    return PlayerConfig(
        playerUrl, signatureTimestamp, null, clientVersion);
  }

  /// Kotlin: `JSON.encodeToString(serializer(), this)`.
  String encode() => jsonEncode(<String, Object?>{
        'version': version,
        'playerUrl': playerUrl,
        'signatureTimestamp': signatureTimestamp,
        'clientVersion': clientVersion,
        'hl': hl,
        'gl': gl,
        'savedAtMs': savedAtMs,
      });

  static const int _version = 1;
  static const int _maxEncodedLength = 4 * 1024;
  static final RegExp _clientVersionRegex = RegExp(r'[0-9][0-9.]{0,31}');

  static PlayerBootstrapSnapshot? of(
    PlayerConfig config,
    YouTubeLocale locale,
    int nowMs,
  ) {
    if (config.playerUrl.trim().isEmpty) return null;
    return PlayerBootstrapSnapshot(
      playerUrl: config.playerUrl,
      signatureTimestamp: config.signatureTimestamp,
      clientVersion: config.clientVersion,
      hl: locale.hl,
      gl: locale.gl,
      savedAtMs: nowMs,
    );
  }

  static PlayerBootstrapSnapshot? decode(String? value) {
    if (value == null || value.length > _maxEncodedLength) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(value);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final json = decoded.cast<String, Object?>();
    final playerUrl = jstr(json['playerUrl']);
    if (playerUrl == null) return null;
    return PlayerBootstrapSnapshot(
      version: jint(json['version']) ?? _version,
      playerUrl: playerUrl,
      signatureTimestamp: jint(json['signatureTimestamp']),
      clientVersion: jstr(json['clientVersion']),
      hl: jstr(json['hl']) ?? '',
      gl: jstr(json['gl']) ?? '',
      savedAtMs: jint(json['savedAtMs']) ?? 0,
    );
  }
}
