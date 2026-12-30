/// Port of `extraction/PlayerResponseJsonScanner.kt`.
library;

import 'dart:convert';

enum PlayerJsonInspection {
  CLEAN,
  DRM_DETECTED,
  UNBOUNDED,
}

/// Single-pass, DOM-free structural bound and DRM marker scanner for
/// `/player` JSON payloads. Preserves the depth/entry limits and exact
/// `streamingData` / format DRM semantics (including duplicate-key
/// overwrite and first-match case-insensitive precedence) without
/// materializing a JSON tree or allocating lowercase key copies on clear
/// responses.
///
/// The Kotlin `STRING_DECODER` JSON instance maps to `jsonDecode`; all
/// character comparisons run on UTF-16 code units.
class PlayerResponseJsonScanner {
  PlayerResponseJsonScanner._();

  static const int MAX_DEPTH = 64;
  static const int MAX_ENTRIES = 65 * 1024;

  static const List<String> KNOWN_DRM_KEYS = [
    'contentprotection',
    'contentprotectionids',
    'drmfamilies',
    'drmfamily',
    'drmparameters',
    'drmparams',
    'drmtracktype',
    'fairplay',
    'licenseinfo',
    'licenseinfos',
    'licenseurl',
    'playready',
    'widevine',
  ];

  static PlayerJsonInspection inspect(String payload) =>
      _Scanner(payload).inspect();
}

class _Scanner {
  final String payload;

  _Scanner(this.payload);

  int get length => payload.length;
  int pos = 0;
  int depth = 0;
  int entries = 0;
  bool unbounded = false;
  bool malformed = false;

  int charAt(int index) => payload.codeUnitAt(index);

  PlayerJsonInspection inspect() {
    var drmDetected = false;
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
    } else if (charAt(pos) == 0x7B /* { */) {
      drmDetected = _scanRootObject();
    } else {
      _scanIgnoredValue();
    }
    if (!unbounded && !malformed) {
      _skipWhitespace();
      if (pos < length) malformed = true;
    }
    if (unbounded) return PlayerJsonInspection.UNBOUNDED;
    if (malformed) {
      return _hasBoundedRawStructure(payload)
          ? PlayerJsonInspection.CLEAN
          : PlayerJsonInspection.UNBOUNDED;
    }
    return drmDetected ? PlayerJsonInspection.DRM_DETECTED : PlayerJsonInspection.CLEAN;
  }

  bool _scanRootObject() {
    if (!_enterContainer(0x7B /* { */)) return false;
    if (charAt(pos) == 0x7D /* } */) {
      pos++;
      depth--;
      return false;
    }
    var streamingDataDrm = false;
    while (true) {
      final keySpan = _readObjectKey();
      if (malformed || unbounded) return false;
      final isStreamingData = _keyEqualsExact(keySpan, 'streamingData');
      _skipWhitespace();
      if (pos >= length) {
        malformed = true;
        return false;
      }
      if (isStreamingData) {
        if (charAt(pos) == 0x7B /* { */) {
          streamingDataDrm = _scanStreamingDataObject();
        } else {
          _scanIgnoredValue();
        }
      } else {
        _scanIgnoredValue();
      }
      if (unbounded || malformed) return false;
      if (!_advanceObjectSeparator()) return streamingDataDrm;
    }
  }

  bool _scanStreamingDataObject() {
    if (!_enterContainer(0x7B /* { */)) return false;
    if (charAt(pos) == 0x7D /* } */) {
      pos++;
      depth--;
      return false;
    }
    Map<String, bool>? ownMarkers;
    var formatsDrm = false;
    var adaptiveFormatsDrm = false;
    while (true) {
      final keySpan = _readObjectKey();
      if (malformed || unbounded) return false;
      _skipWhitespace();
      if (pos >= length) {
        malformed = true;
        return false;
      }
      if (_keyEqualsExact(keySpan, 'formats')) {
        if (charAt(pos) == 0x5B /* [ */) {
          formatsDrm = _scanFormatArray();
        } else {
          _scanIgnoredValue();
        }
      } else if (_keyEqualsExact(keySpan, 'adaptiveFormats')) {
        if (charAt(pos) == 0x5B /* [ */) {
          adaptiveFormatsDrm = _scanFormatArray();
        } else {
          _scanIgnoredValue();
        }
      } else if (_matchesKnownDrmKey(keySpan)) {
        final exactKey = _extractExactKey(keySpan);
        if (exactKey == null) return false;
        final truthy = _scanDrmValue();
        if (unbounded || malformed) return false;
        final markers = ownMarkers ??= <String, bool>{};
        markers[exactKey] = truthy;
      } else {
        _scanIgnoredValue();
      }
      if (unbounded || malformed) return false;
      if (!_advanceObjectSeparator()) {
        return _markersHaveDrm(ownMarkers) || formatsDrm || adaptiveFormatsDrm;
      }
    }
  }

  bool _scanFormatArray() {
    if (!_enterContainer(0x5B /* [ */)) return false;
    if (charAt(pos) == 0x5D /* ] */) {
      pos++;
      depth--;
      return false;
    }
    var anyFormatDrm = false;
    while (true) {
      _skipWhitespace();
      if (pos >= length) {
        malformed = true;
        return false;
      }
      if (charAt(pos) == 0x7B /* { */) {
        if (_scanFormatObject()) anyFormatDrm = true;
      } else {
        _scanIgnoredValue();
      }
      if (unbounded || malformed) return false;
      if (!_advanceArraySeparator()) return anyFormatDrm;
    }
  }

  bool _scanFormatObject() {
    if (!_enterContainer(0x7B /* { */)) return false;
    if (charAt(pos) == 0x7D /* } */) {
      pos++;
      depth--;
      return false;
    }
    Map<String, bool>? ownMarkers;
    while (true) {
      final keySpan = _readObjectKey();
      if (malformed || unbounded) return false;
      _skipWhitespace();
      if (pos >= length) {
        malformed = true;
        return false;
      }
      if (_matchesKnownDrmKey(keySpan)) {
        final exactKey = _extractExactKey(keySpan);
        if (exactKey == null) return false;
        final truthy = _scanDrmValue();
        if (unbounded || malformed) return false;
        final markers = ownMarkers ??= <String, bool>{};
        markers[exactKey] = truthy;
      } else {
        _scanIgnoredValue();
      }
      if (unbounded || malformed) return false;
      if (!_advanceObjectSeparator()) return _markersHaveDrm(ownMarkers);
    }
  }

  bool _scanDrmValue() {
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
      return false;
    }
    final first = charAt(pos);
    if (first == 0x7B /* { */) {
      if (!_enterContainer(0x7B)) return false;
      if (charAt(pos) == 0x7D /* } */) {
        pos++;
        depth--;
        return false;
      }
      // Non-empty object matches JsonObject.isNotEmpty() == true.
      while (true) {
        _readObjectKey();
        if (malformed || unbounded) return false;
        _scanIgnoredValue();
        if (unbounded || malformed) return false;
        if (!_advanceObjectSeparator()) return true;
      }
    }
    if (first == 0x5B /* [ */) {
      if (!_enterContainer(0x5B)) return false;
      if (charAt(pos) == 0x5D /* ] */) {
        pos++;
        depth--;
        return false;
      }
      var anyTruthy = false;
      while (true) {
        _skipWhitespace();
        if (pos >= length) {
          malformed = true;
          return false;
        }
        final item = charAt(pos);
        if (item == 0x7B /* { */ || item == 0x5B /* [ */) {
          // Matches hasDrmValue: any JsonObject or JsonArray item inside an
          // array is truthy.
          anyTruthy = true;
          _scanIgnoredValue();
        } else if (item == 0x22 /* " */) {
          if (_scanStringValue(checkDrm: true)) anyTruthy = true;
        } else {
          if (_scanPrimitiveValue(checkDrm: true)) anyTruthy = true;
        }
        if (unbounded || malformed) return false;
        if (!_advanceArraySeparator()) return anyTruthy;
      }
    }
    if (first == 0x22 /* " */) {
      return _scanStringValue(checkDrm: true);
    }
    return _scanPrimitiveValue(checkDrm: true);
  }

  void _scanIgnoredValue() {
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
      return;
    }
    final first = charAt(pos);
    if (first == 0x7B /* { */) {
      if (!_enterContainer(0x7B)) return;
      if (charAt(pos) == 0x7D /* } */) {
        pos++;
        depth--;
        return;
      }
      while (true) {
        _readObjectKey();
        if (malformed || unbounded) return;
        _scanIgnoredValue();
        if (unbounded || malformed) return;
        if (!_advanceObjectSeparator()) return;
      }
    }
    if (first == 0x5B /* [ */) {
      if (!_enterContainer(0x5B)) return;
      if (charAt(pos) == 0x5D /* ] */) {
        pos++;
        depth--;
        return;
      }
      while (true) {
        _scanIgnoredValue();
        if (unbounded || malformed) return;
        if (!_advanceArraySeparator()) return;
      }
    }
    if (first == 0x22 /* " */) {
      _scanStringValue(checkDrm: false);
      return;
    }
    _scanPrimitiveValue(checkDrm: false);
  }

  bool _enterContainer(int openChar) {
    if (charAt(pos) != openChar) {
      malformed = true;
      return false;
    }
    if (++depth > PlayerResponseJsonScanner.MAX_DEPTH ||
        ++entries > PlayerResponseJsonScanner.MAX_ENTRIES) {
      unbounded = true;
      return false;
    }
    pos++;
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
      return false;
    }
    return true;
  }

  bool _advanceObjectSeparator() {
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
      return false;
    }
    final first = charAt(pos);
    if (first == 0x2C /* , */) {
      if (++entries > PlayerResponseJsonScanner.MAX_ENTRIES) {
        unbounded = true;
        return false;
      }
      pos++;
      return true;
    }
    if (first == 0x7D /* } */) {
      pos++;
      depth--;
      return false;
    }
    malformed = true;
    return false;
  }

  bool _advanceArraySeparator() {
    _skipWhitespace();
    if (pos >= length) {
      malformed = true;
      return false;
    }
    final first = charAt(pos);
    if (first == 0x2C /* , */) {
      if (++entries > PlayerResponseJsonScanner.MAX_ENTRIES) {
        unbounded = true;
        return false;
      }
      pos++;
      return true;
    }
    if (first == 0x5D /* ] */) {
      pos++;
      depth--;
      return false;
    }
    malformed = true;
    return false;
  }

  _KeySpan _readObjectKey() {
    _skipWhitespace();
    if (pos >= length || charAt(pos) != 0x22 /* " */) {
      malformed = true;
      return const _KeySpan(0, 0, false);
    }
    final keyStart = pos;
    final hasEscape = _scanStringEnd();
    if (malformed) return const _KeySpan(0, 0, false);
    final keyEnd = pos;
    _skipWhitespace();
    if (pos >= length || charAt(pos) != 0x3A /* : */) {
      malformed = true;
      return const _KeySpan(0, 0, false);
    }
    if (++entries > PlayerResponseJsonScanner.MAX_ENTRIES) {
      unbounded = true;
      return const _KeySpan(0, 0, false);
    }
    pos++;
    return _KeySpan(keyStart, keyEnd, hasEscape);
  }

  bool _scanStringValue({required bool checkDrm}) {
    final start = pos;
    final hasEscape = _scanStringEnd();
    if (malformed) return false;
    return checkDrm && _isDrmTruthyString(start, pos, hasEscape);
  }

  bool _scanPrimitiveValue({required bool checkDrm}) {
    final start = pos;
    while (pos < length) {
      final code = charAt(pos);
      if (code == 0x20 /* space */ ||
          code == 0x09 /* \t */ ||
          code == 0x0D /* \r */ ||
          code == 0x0A /* \n */ ||
          code == 0x2C /* , */ ||
          code == 0x7D /* } */ ||
          code == 0x5D /* ] */) {
        break;
      }
      pos++;
    }
    final tokenLen = pos - start;
    if (tokenLen == 0) {
      malformed = true;
      return false;
    }
    final first = charAt(start);
    var validLiteral = false;
    if (first == 0x74 /* t */) {
      validLiteral = tokenLen == 4 && _regionMatches(start, 'true');
    } else if (first == 0x66 /* f */) {
      validLiteral = tokenLen == 5 && _regionMatches(start, 'false');
    } else if (first == 0x6E /* n */) {
      validLiteral = tokenLen == 4 && _regionMatches(start, 'null');
    } else if (first == 0x2D /* - */ ||
        (first >= 0x30 /* 0 */ && first <= 0x39 /* 9 */)) {
      validLiteral = true;
    }
    if (!validLiteral) {
      malformed = true;
      return false;
    }
    if (!checkDrm) return false;
    final isFalsey = first == 0x6E /* n */ ||
        first == 0x66 /* f */ ||
        (tokenLen == 1 && first == 0x30 /* 0 */);
    return !isFalsey;
  }

  /// Advances [pos] past the closing quote of a JSON string starting at
  /// [pos]; returns true if any escape was seen.
  bool _scanStringEnd() {
    pos++;
    var hasEscape = false;
    while (pos < length) {
      final code = charAt(pos);
      pos++;
      if (code == 0x5C /* \ */) {
        hasEscape = true;
        if (pos >= length) {
          malformed = true;
          return true;
        }
        pos++;
      } else if (code == 0x22 /* " */) {
        return hasEscape;
      }
    }
    malformed = true;
    return hasEscape;
  }

  bool _keyEqualsExact(_KeySpan keySpan, String expected) {
    if (!keySpan.hasEscape) {
      final contentStart = keySpan.start + 1;
      final contentLen = keySpan.endExclusive - 1 - contentStart;
      return contentLen == expected.length &&
          _regionMatches(contentStart, expected);
    }
    final decoded = _decodeJsonString(keySpan.start, keySpan.endExclusive);
    if (decoded == null) return false;
    return decoded == expected;
  }

  bool _matchesKnownDrmKey(_KeySpan keySpan) {
    if (!keySpan.hasEscape) {
      final contentStart = keySpan.start + 1;
      final contentLen = keySpan.endExclusive - 1 - contentStart;
      // All 13 known DRM markers have lengths between 8 ("widevine") and 20
      // ("contentprotectionids").
      if (contentLen < 8 || contentLen > 20) return false;
      for (final key in PlayerResponseJsonScanner.KNOWN_DRM_KEYS) {
        if (contentLen == key.length &&
            _regionMatchesIgnoreCase(contentStart, key)) {
          return true;
        }
      }
      return false;
    }
    final decoded = _decodeJsonString(keySpan.start, keySpan.endExclusive);
    if (decoded == null) return false;
    if (decoded.length < 8 || decoded.length > 20) return false;
    for (final key in PlayerResponseJsonScanner.KNOWN_DRM_KEYS) {
      if (_equalsIgnoreCase(decoded, key)) return true;
    }
    return false;
  }

  String? _extractExactKey(_KeySpan keySpan) {
    if (!keySpan.hasEscape) {
      return payload.substring(keySpan.start + 1, keySpan.endExclusive - 1);
    }
    return _decodeJsonString(keySpan.start, keySpan.endExclusive);
  }

  bool _markersHaveDrm(Map<String, bool>? markers) {
    if (markers == null || markers.isEmpty) return false;
    for (final known in PlayerResponseJsonScanner.KNOWN_DRM_KEYS) {
      for (final entry in markers.entries) {
        if (_equalsIgnoreCase(entry.key, known)) {
          if (entry.value) return true;
          break;
        }
      }
    }
    return false;
  }

  bool _isDrmTruthyString(int quoteStart, int quoteEndExclusive, bool hasEscape) {
    if (!hasEscape) {
      final contentStart = quoteStart + 1;
      final contentEnd = quoteEndExclusive - 1;
      final contentLen = contentEnd - contentStart;
      if (contentLen == 0) return false;
      if (contentLen == 1 && charAt(contentStart) == 0x30 /* 0 */) {
        return false;
      }
      if (contentLen == 5 && _regionMatches(contentStart, 'false')) {
        return false;
      }
      for (var i = contentStart; i < contentEnd; i++) {
        if (!_isWhitespace(charAt(i))) return true;
      }
      return false;
    }
    final decoded = _decodeJsonString(quoteStart, quoteEndExclusive);
    if (decoded == null) return false;
    return decoded.trim().isNotEmpty && decoded != 'false' && decoded != '0';
  }

  String? _decodeJsonString(int quoteStart, int quoteEndExclusive) {
    try {
      final decoded =
          jsonDecode(payload.substring(quoteStart, quoteEndExclusive));
      return decoded as String;
    } catch (_) {
      malformed = true;
      return null;
    }
  }

  void _skipWhitespace() {
    while (pos < length) {
      final code = charAt(pos);
      if (code == 0x20 /* space */ ||
          code == 0x09 /* \t */ ||
          code == 0x0D /* \r */ ||
          code == 0x0A /* \n */) {
        pos++;
      } else {
        return;
      }
    }
  }

  bool _regionMatches(int offset, String expected) {
    if (offset + expected.length > length) return false;
    for (var i = 0; i < expected.length; i++) {
      if (charAt(offset + i) != expected.codeUnitAt(i)) return false;
    }
    return true;
  }

  bool _regionMatchesIgnoreCase(int offset, String expected) {
    if (offset + expected.length > length) return false;
    for (var i = 0; i < expected.length; i++) {
      var a = charAt(offset + i);
      var b = expected.codeUnitAt(i);
      if (a >= 0x41 /* A */ && a <= 0x5A /* Z */) a += 0x20;
      if (b >= 0x41 /* B */ && b <= 0x5A /* Z */) b += 0x20;
      if (a != b) return false;
    }
    return true;
  }

  static bool _equalsIgnoreCase(String a, String b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      var ca = a.codeUnitAt(i);
      var cb = b.codeUnitAt(i);
      if (ca >= 0x41 && ca <= 0x5A) ca += 0x20;
      if (cb >= 0x41 && cb <= 0x5A) cb += 0x20;
      if (ca != cb) return false;
    }
    return true;
  }

  static bool _isWhitespace(int code) =>
      code == 0x20 || (code >= 0x09 && code <= 0x0D);

  static bool _hasBoundedRawStructure(String payload) {
    var depth = 0;
    var entries = 0;
    var quoted = false;
    var escaped = false;
    for (final code in payload.codeUnits) {
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (code == 0x5C /* \ */) {
          escaped = true;
        } else if (code == 0x22 /* " */) {
          quoted = false;
        }
      } else {
        if (code == 0x22 /* " */) {
          quoted = true;
        } else if (code == 0x7B /* { */ || code == 0x5B /* [ */) {
          if (++depth > PlayerResponseJsonScanner.MAX_DEPTH ||
              ++entries > PlayerResponseJsonScanner.MAX_ENTRIES) {
            return false;
          }
        } else if (code == 0x7D /* } */ || code == 0x5D /* ] */) {
          depth--;
        } else if (code == 0x2C /* , */ || code == 0x3A /* : */) {
          if (++entries > PlayerResponseJsonScanner.MAX_ENTRIES) return false;
        }
      }
    }
    return true;
  }
}

class _KeySpan {
  final int start;
  final int endExclusive;
  final bool hasEscape;

  const _KeySpan(this.start, this.endExclusive, this.hasEscape);
}
