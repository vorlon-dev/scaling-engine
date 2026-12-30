/// Port of `utils/Utils.kt`, `utils/QueryEncoding.kt` and the native
/// `Sha1`/UUID helpers, in pure Dart.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Normalizes a Cookie-header value without exposing or parsing its
/// sensitive contents.
String sanitizeCookieString(String cookie) {
  final normalized = cookie
      .replaceAll('\r', '')
      .replaceAll('\n', '')
      .replaceAll('\t', '');
  if (normalized.codeUnits.any((c) => c < 0x20 || c == 0x7f)) {
    throw ArgumentError('Cookie must not contain control characters');
  }
  var trimmed = normalized.trim();
  if (_startsWithIgnoreCase(trimmed, 'Cookie:')) {
    trimmed = trimmed.substring(7);
  }
  return trimmed.trim();
}

/// Joins line-wrapped visitor data; returns null when the result cannot be
/// sent as a single header token.
String? sanitizeVisitorData(String? visitorData) {
  if (visitorData == null) return null;
  final filtered =
      visitorData.replaceAll(RegExp(r'\s'), '');
  if (filtered.isEmpty) return null;
  final ok = filtered.runes.every((r) => r >= 0x21 && r <= 0x7e);
  return ok ? filtered : null;
}

/// Parses a normalized Cookie-header value. The returned names and values
/// remain sensitive.
Map<String, String> parseCookieString(String cookie) {
  final result = <String, String>{};
  for (final part in sanitizeCookieString(cookie).split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    String rawKey;
    String value;
    if (eq == -1) {
      rawKey = trimmed;
      value = '';
    } else {
      rawKey = trimmed.substring(0, eq).trim();
      value = trimmed.substring(eq + 1).trim();
    }
    var key = rawKey;
    if (key.startsWith('Cookie:')) {
      key = key.substring(7);
    } else if (key.startsWith('cookie:')) {
      key = key.substring(7);
    }
    key = key.trim();
    result[key] = value;
  }
  return result;
}

bool _startsWithIgnoreCase(String value, String prefix) =>
    value.length >= prefix.length &&
    value.substring(0, prefix.length).toLowerCase() == prefix.toLowerCase();

/// Decodes a percent-encoded query component, `+` treated as space.
String decodeQueryComponent(String encoded) =>
    Uri.decodeQueryComponent(encoded);

/// Port of `encodeQueryComponent` — percent-encodes everything but the
/// unreserved set (Ktor leaves this to the platform; the Kotlin version
/// implements it by hand to be deterministic).
String encodeQueryComponent(String value) {
  final buffer = StringBuffer();
  for (final byte in utf8.encode(value)) {
    final c = byte & 0xff;
    if ((c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5a) ||
        (c >= 0x61 && c <= 0x7a) ||
        c == 0x2d ||
        c == 0x2e ||
        c == 0x5f ||
        c == 0x7e) {
      buffer.writeCharCode(c);
    } else {
      const digits = '0123456789ABCDEF';
      buffer
        ..write('%')
        ..write(digits[c >> 4])
        ..write(digits[c & 15]);
    }
  }
  return buffer.toString();
}

/// SHA-1 compatibility hash in pure Dart. Do not use for passwords,
/// signatures, or security decisions. Port of the `sha1` expect/actual pair.
String sha1(String input) {
  final message = utf8.encode(input);
  final bitLength = message.length * 8;

  // Padding: 0x80 then zeros so length ≡ 56 mod 64, then 8-byte big-endian
  // bit length.
  final padded = BytesBuilder()..add(message);
  padded.addByte(0x80);
  while (padded.length % 64 != 56) {
    padded.addByte(0);
  }
  final lengthBytes = Uint8List(8);
  for (var i = 0; i < 8; i++) {
    lengthBytes[7 - i] = (bitLength >> (8 * i)) & 0xff;
  }
  padded.add(lengthBytes);
  final data = padded.takeBytes();

  var h0 = 0x67452301;
  var h1 = 0xEFCDAB89;
  var h2 = 0x98BADCFE;
  var h3 = 0x10325476;
  var h4 = 0xC3D2E1F0;

  final w = Uint32List(80);
  for (var block = 0; block < data.length; block += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = (data[block + i * 4] << 24) |
          (data[block + i * 4 + 1] << 16) |
          (data[block + i * 4 + 2] << 8) |
          data[block + i * 4 + 3];
    }
    for (var i = 16; i < 80; i++) {
      final value = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16];
      w[i] = _rotl(value, 1);
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;

    for (var i = 0; i < 80; i++) {
      int f;
      int k;
      if (i < 20) {
        f = (b & c) | ((~b & 0xFFFFFFFF) & d);
        k = 0x5A827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ED9EBA1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8F1BBCDC;
      } else {
        f = b ^ c ^ d;
        k = 0xCA62C1D6;
      }
      final temp =
          (_rotl(a, 5) + f + e + k + w[i]) & 0xFFFFFFFF;
      e = d;
      d = c;
      c = _rotl(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) & 0xFFFFFFFF;
    h1 = (h1 + b) & 0xFFFFFFFF;
    h2 = (h2 + c) & 0xFFFFFFFF;
    h3 = (h3 + d) & 0xFFFFFFFF;
    h4 = (h4 + e) & 0xFFFFFFFF;
  }

  return [_word(h0), _word(h1), _word(h2), _word(h3), _word(h4)].join();
}

int _rotl(int value, int shift) =>
    ((value << shift) | (value >> (32 - shift))) & 0xFFFFFFFF;

String _word(int value) =>
    value.toRadixString(16).padLeft(8, '0');

final math.Random _random = math.Random.secure();

/// Random UUID (lowercase, no braces), mapped from Kotlin's `UUID.randomUUID`.
String randomUuid() {
  final bytes = Uint8List.fromList(
      List<int>.generate(16, (_) => _random.nextInt(256)));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant
  final hex = bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20, 32)}';
}

/// Random uppercase hex string of [length] characters.
String randomHex(int length) {
  const chars = '0123456789ABCDEF';
  return String.fromCharCodes(
      List<int>.generate(length, (_) => chars.codeUnitAt(_random.nextInt(16))));
}

/// Monotonic milliseconds since the library loaded (Kotlin `TimeSource`
/// marks). Use for cooldowns and elapsed time only, never wall-clock time.
int monotonicMillis() => _mono.elapsedMilliseconds;

final Stopwatch _mono = Stopwatch()..start();

/// Current wall-clock epoch milliseconds (Kotlin `Clock.System.now()`).
int epochMillis() => DateTime.now().millisecondsSinceEpoch;
