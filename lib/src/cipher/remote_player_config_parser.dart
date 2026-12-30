/// Port of `cipher/RemotePlayerConfigParser.kt`.
library;

import 'dart:convert';

/// Parses and validates Faraday remote player config tables, and extracts
/// player hashes from player script URLs.
class RemotePlayerConfigParser {
  RemotePlayerConfigParser._();

  static const int SUPPORTED_SCHEMA_VERSION = 1;
  static const int MAX_CONFIG_BYTES = 4 * 1024 * 1024;
  static const int MAX_CONFIG_DEPTH = 16;
  static const int MAX_CONFIG_TOKENS = 16 * 1024;

  static final RegExp SIG_RE =
      RegExp(r'^[A-Za-z0-9$_]{1,8}\(\d+,\d+,INPUT\)$');
  static final RegExp NCLASS_RE = RegExp(r'^[A-Za-z0-9$_]{1,8}$');
  static final RegExp HASH_RE = RegExp(r'^[a-f0-9]{8}$');
  static final List<RegExp> PLAYER_HASH_PATTERNS = [
    RegExp(r'/player/([a-f0-9]{8})/'),
    RegExp(r'player_ias\.vflset/[^/]+/([a-f0-9]{8})/'),
    RegExp(r'/s/player/([a-f0-9]{8})/'),
  ];

  /// One hardcoded player config: the signature expression, n class name
  /// and signature timestamp.
  ///
  /// // data class
  static bool _fullMatch(RegExp re, String s) {
    final m = re.firstMatch(s);
    return m != null && m.start == 0 && m.end == s.length;
  }

  static Map<String, Object?> _root(String jsonText) {
    final decoded = jsonDecode(jsonText);
    if (decoded is Map) return decoded.cast<String, Object?>();
    throw const FormatException('root is not a JSON object');
  }

  static ParseResult parse(String jsonText) {
    if (!withinJsonLimits(jsonText)) {
      return ParseResult.failure('config JSON exceeded supported limits');
    }
    final Map<String, Object?> root;
    try {
      root = _root(jsonText);
    } on FormatException {
      return ParseResult.failure('root is not a JSON object');
    } catch (_) {
      return ParseResult.failure('malformed JSON');
    }

    final schemaRaw = root['schemaVersion'];
    if (schemaRaw is! int) {
      return ParseResult.failure('schemaVersion missing or not an int');
    }
    final schemaVersion = schemaRaw;
    if (schemaVersion <= 0) {
      return ParseResult.failure('schemaVersion must be positive');
    }
    if (schemaVersion > SUPPORTED_SCHEMA_VERSION) {
      return ParseResult.failure(
          'unsupported schemaVersion $schemaVersion (supported: $SUPPORTED_SCHEMA_VERSION)');
    }

    final playersRaw = root['players'];
    if (playersRaw is! Map) {
      return ParseResult.failure('players missing or not an object');
    }
    final players = playersRaw.cast<String, Object?>();

    final configs = <String, HardcodedPlayerConfig>{};
    final skipped = <String>[];

    for (final entry in players.entries) {
      final hash = entry.key;
      final parsed = parseEntry(
          hash,
          entry.value is Map
              ? (entry.value as Map).cast<String, Object?>()
              : null);
      if (parsed == null) {
        skipped.add(hash);
        continue;
      }
      final config = parsed.$1;
      final aliases = parsed.$2;
      final keys = <String>[hash, ...aliases];
      String? duplicate = keys.firstWhereOrNull((it) => configs.containsKey(it));
      duplicate ??= _firstRepeatedKey(keys);
      if (duplicate != null) {
        return ParseResult.failure(
            "duplicate hash/alias '$duplicate' (entry $hash)");
      }
      configs[hash] = config;
      for (final alias in aliases) {
        configs[alias] = config;
      }
    }

    return ParseResult.success(configs, skipped);
  }

  static String? _firstRepeatedKey(List<String> keys) {
    final counts = <String, int>{};
    for (final key in keys) {
      counts[key] = (counts[key] ?? 0) + 1;
    }
    for (final entry in counts.entries) {
      if (entry.value > 1) return entry.key;
    }
    return null;
  }

  /// Extracts the 8-hex-digit player hash from a player script URL.
  static String? extractPlayerHash(String playerUrl) {
    for (final pattern in PLAYER_HASH_PATTERNS) {
      final match = pattern.firstMatch(playerUrl);
      if (match != null) return match.group(1);
    }
    return null;
  }

  static int? parseLegacySignatureTimestamp(
    String jsonText,
    String expectedPlayerHash,
  ) {
    if (!withinJsonLimits(jsonText)) return null;
    final Map<String, Object?> root;
    try {
      root = _root(jsonText);
    } catch (_) {
      return null;
    }
    final playerHash = root['playerHash'] is String ? root['playerHash'] as String : null;
    if (playerHash != null && playerHash != expectedPlayerHash) return null;
    final player = root['player'] is Map ? (root['player'] as Map).cast<String, Object?>() : null;
    return _positiveInt(root, 'signatureTimestamp') ??
        _positiveInt(root, 'sts') ??
        _positiveInt(player, 'signatureTimestamp') ??
        _positiveInt(player, 'sts');
  }

  /// Count keys and ignored values too, before the JSON decoder allocates
  /// their tree.
  static bool withinJsonLimits(String text) {
    if (text.length > MAX_CONFIG_BYTES) return false;
    var bytes = 0;
    var depth = 0;
    var tokens = 0;
    var inString = false;
    var escaped = false;
    var inPrimitive = false;
    for (var index = 0; index < text.length; index++) {
      final char = text.codeUnitAt(index);
      final next = index + 1 < text.length ? text.codeUnitAt(index + 1) : -1;
      final prev = index > 0 ? text.codeUnitAt(index - 1) : -1;
      final isHigh = char >= 0xD800 && char <= 0xDBFF;
      final isLow = char >= 0xDC00 && char <= 0xDFFF;
      bytes += char < 0x80
          ? 1
          : char < 0x800
              ? 2
              : isHigh && next >= 0xDC00 && next <= 0xDFFF
                  ? 2
                  : isLow && prev >= 0xD800 && prev <= 0xDBFF
                      ? 2
                      : 3;
      if (bytes > MAX_CONFIG_BYTES) return false;
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == 0x5C /* \\ */) {
          escaped = true;
        } else if (char == 0x22 /* " */) {
          inString = false;
        }
        continue;
      }
      if (char == 0x22 /* " */) {
        tokens++;
        inString = true;
        inPrimitive = false;
      } else if (char == 0x7B /* { */ || char == 0x5B /* [ */) {
        tokens++;
        depth++;
        inPrimitive = false;
        if (depth > MAX_CONFIG_DEPTH) return false;
      } else if (char == 0x7D /* } */ || char == 0x5D /* ] */) {
        depth--;
        inPrimitive = false;
      } else if (char == 0x2C /* , */ ||
          char == 0x3A /* : */ ||
          char == 0x20 /* space */ ||
          char == 0x09 /* \t */ ||
          char == 0x0D /* \r */ ||
          char == 0x0A /* \n */) {
        inPrimitive = false;
      } else {
        if (!inPrimitive) tokens++;
        inPrimitive = true;
      }
      if (tokens > MAX_CONFIG_TOKENS) return false;
    }
    return true;
  }

  static int? _positiveInt(Map<String, Object?>? obj, String name) {
    if (obj == null) return null;
    final parsed = _jint(obj[name]);
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static int? _jint(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static (HardcodedPlayerConfig, List<String>)? parseEntry(
    String hash,
    Map<String, Object?>? obj,
  ) {
    if (obj == null || !_fullMatch(HASH_RE, hash)) return null;

    final sig = obj['sig'] is String ? obj['sig'] as String : null;
    if (sig == null || !_fullMatch(SIG_RE, sig)) return null;

    final nClass = obj['nClass'] is String ? obj['nClass'] as String : null;
    if (nClass == null || !_fullMatch(NCLASS_RE, nClass)) return null;

    final stsRaw = obj['sts'];
    if (stsRaw is String || stsRaw is! int) return null;
    final sts = stsRaw;
    if (sts <= 0) return null;

    final List<String> aliases;
    final aliasesElement = obj['aliases'];
    if (aliasesElement == null) {
      aliases = const [];
    } else {
      if (aliasesElement is! List) return null;
      final parsed = <String>[];
      for (final element in aliasesElement) {
        if (element is! String) return null;
        if (!_fullMatch(HASH_RE, element)) return null;
        parsed.add(element);
      }
      aliases = parsed;
    }

    final config = HardcodedPlayerConfig(
      signatureExpression: sig,
      nClass: nClass,
      signatureTimestamp: sts,
    );
    return (config, aliases);
  }
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T element) test) {
    for (final element in this) {
      if (test(element)) return element;
    }
    return null;
  }
}

/// One hardcoded player config parsed from a remote table.
///
/// // data class
class HardcodedPlayerConfig {
  final String signatureExpression;
  final String nClass;
  final int signatureTimestamp;

  const HardcodedPlayerConfig({
    required this.signatureExpression,
    required this.nClass,
    required this.signatureTimestamp,
  });

  @override
  bool operator ==(Object other) =>
      other is HardcodedPlayerConfig &&
      other.signatureExpression == signatureExpression &&
      other.nClass == nClass &&
      other.signatureTimestamp == signatureTimestamp;

  @override
  int get hashCode =>
      Object.hash(signatureExpression, nClass, signatureTimestamp);

  @override
  String toString() =>
      'HardcodedPlayerConfig(signatureExpression=$signatureExpression, '
      'nClass=$nClass, signatureTimestamp=$signatureTimestamp)';
}

/// Result of parsing a remote player config table.
sealed class ParseResult {
  const ParseResult();

  static ParseResult success(
    Map<String, HardcodedPlayerConfig> configs,
    List<String> skippedEntries,
  ) =>
      ParseResultSuccess(configs, skippedEntries);

  static ParseResult failure(String reason) => ParseResultFailure(reason);
}

/// A valid table: usable configs plus the entry keys that were skipped.
final class ParseResultSuccess extends ParseResult {
  final Map<String, HardcodedPlayerConfig> configs;
  final List<String> skippedEntries;

  const ParseResultSuccess(this.configs, this.skippedEntries);
}

/// The table was rejected; [reason] says why.
final class ParseResultFailure extends ParseResult {
  final String reason;

  const ParseResultFailure(this.reason);
}

/// Builds the Faraday player URL for a player hash, or null when the URL
/// carries no extractable hash.
String? faradayCipherPlayerUrl(String playerUrl) =>
    RemotePlayerConfigParser.extractPlayerHash(playerUrl)?.let((hash) =>
        'https://www.youtube.com/s/player/$hash/player_ias.vflset/en_GB/base.js');

extension<T> on T {
  R let<R>(R Function(T it) block) => block(this);
}

final RegExp _PLAYER_VARIANT_PATH = RegExp(r'/s/player/[a-f0-9]{8}/[^/]+\.vflset/');

/// Every script variant of one player build (locale, `es6`, embed, TV)
/// carries the same signature and n code. Mapping them to the
/// `player_ias` variant the Kotlin runtime and remote configs are verified
/// against lets every cipher path share one download, and keeps variants
/// the runtime cannot parse from disabling ciphers.
String canonicalPlayerUrl(String playerUrl) =>
    _PLAYER_VARIANT_PATH.hasMatch(playerUrl)
        ? faradayCipherPlayerUrl(playerUrl) ?? playerUrl
        : playerUrl;
