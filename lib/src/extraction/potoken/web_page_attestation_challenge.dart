/// Port of `extraction/potoken/WebPageAttestationChallenge.kt`.
library;

import 'dart:convert';

import '../../json.dart';
import 'po_token_exception.dart';

const int _webPageLimit = 4 * 1024 * 1024;
const int _identifierLimit = 1024;
const int _jsonFieldLimit = 256;

final RegExp _ytConfigSet = RegExp(r'ytcfg\s*\.\s*set');

final RegExp _ytAtN = RegExp(r'window\s*\.\s*ytAtN');

final RegExp _challengeKey = RegExp(r"""(?:["']R["']|\bR)\s*:""");

final RegExp _ytAtR = RegExp(r'window\s*\.\s*ytAtR');

/// Sensitive BotGuard page data. Do not log this value: it contains an
/// event ID and raw challenge data.
class WebPageAttestationContext {
  final String challenge;
  final String eventId;

  const WebPageAttestationContext({
    required this.challenge,
    required this.eventId,
  });

  @override
  String toString() =>
      'WebPageAttestationContext(challenge=${challenge.length} chars, '
      'eventId=${eventId.length} chars)';
}

/// Returns the paired page challenge and event ID, or null when the page is
/// not usable.
WebPageAttestationContext? extractWebPageAttestationContext(String webPage) {
  requireSize(webPage, _webPageLimit, 'web page');
  final challenge = extractWebPageAttestationChallenge(webPage);
  if (challenge == null) return null;
  final eventId = _extractYtConfigEventId(webPage);
  if (eventId == null) return null;
  return WebPageAttestationContext(challenge: challenge, eventId: eventId);
}

/// Returns the BotGuard challenge from a page, or null when it cannot be
/// extracted.
String? extractWebPageAttestationChallenge(String webPage) {
  requireSize(webPage, _webPageLimit, 'web page');
  final atN = extractYtAtN(webPage);
  if (atN != null) return atN;
  final atR = _extractYtAtR(webPage);
  if (atR == null) return null;
  return _validatedChallenge(atR);
}

String? _validatedChallenge(String rawChallengeData) {
  try {
    final decoded = jsonDecode(rawChallengeData);
    final root = jmap(decoded);
    if (root == null) return null;
    requireFieldCount(root);
    final challenge = root['bgChallenge'];
    if (challenge == null) return null;
    return jsonEncode(<String, Object?>{'bgChallenge': challenge});
  } catch (_) {
    return null;
  }
}

String? _extractYtConfigEventId(String webPage) {
  var position = 0;
  while (position < webPage.length) {
    final call = _findFrom(_ytConfigSet, webPage, position);
    if (call == null) break;
    final openParenthesis = webPage.indexOf('(', call.end);
    if (openParenthesis < 0) break;
    final scan = _extractJavaScriptObject(webPage, openParenthesis + 1);
    position = scan.end;
    final rawConfig = scan.value;
    if (rawConfig == null) continue;
    String? eventId;
    try {
      final decoded = jsonDecode(rawConfig);
      final config = jmap(decoded);
      if (config == null) {
        eventId = null;
      } else {
        requireFieldCount(config);
        eventId = jstr(config['EVENT_ID']);
      }
    } catch (_) {
      eventId = null;
    }
    if (eventId != null &&
        eventId.trim().isNotEmpty &&
        eventId.length <= _identifierLimit) {
      return eventId;
    }
  }
  return null;
}

/// Port of the internal `extractYtAtN`.
String? extractYtAtN(String webPage) {
  var position = 0;
  while (position < webPage.length) {
    final call = _findFrom(_ytAtN, webPage, position);
    if (call == null) break;
    final scan = _extractYtAtNCall(webPage, call.end);
    final value = scan.value;
    if (value != null) {
      final validated = _validatedChallenge(value);
      if (validated != null) return validated;
    }
    // Never retry a prefix inside the suffix we have already scanned.
    position = scan.end;
  }
  return null;
}

class _JavaScriptScan {
  final String? value;
  final int end;

  const _JavaScriptScan(this.value, this.end);
}

_JavaScriptScan _extractYtAtNCall(String webPage, int callEnd) {
  final openParenthesis = webPage.indexOf('(', callEnd);
  if (openParenthesis < 0) {
    return _JavaScriptScan(null, webPage.length);
  }
  var position = openParenthesis + 1;
  String? quote;
  var escaped = false;
  while (position < webPage.length) {
    final char = webPage[position];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (char == '\\') {
        escaped = true;
      } else if (char == quote) {
        quote = null;
      }
    } else {
      if (char == "'" || char == '"') {
        quote = char;
      } else if (char == '{') {
        break;
      } else if (char == ')') {
        return _JavaScriptScan(null, position + 1);
      }
    }
    position++;
  }
  if (position >= webPage.length) {
    return _JavaScriptScan(null, webPage.length);
  }
  final scan = _extractJavaScriptObject(webPage, position);
  final value = scan.value == null
      ? null
      : _extractYtAtNRawChallenge(scan.value!);
  return _JavaScriptScan(value, scan.end);
}

_JavaScriptScan _extractJavaScriptObject(String source, int start) {
  var position = start;
  while (position < source.length && _isWhitespace(source[position])) {
    position++;
  }
  if (position >= source.length || source[position] != '{') {
    return _JavaScriptScan(null, position);
  }
  final objectStart = position;
  var depth = 0;
  String? quote;
  var escaped = false;
  while (position < source.length) {
    final char = source[position++];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (char == '\\') {
        escaped = true;
      } else if (char == quote) {
        quote = null;
      }
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
    } else if (char == '{') {
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0) {
        return _JavaScriptScan(
          source.substring(objectStart, position),
          position,
        );
      }
    }
  }
  return _JavaScriptScan(null, source.length);
}

String? _extractYtAtNRawChallenge(String wrapper) {
  final key = _challengeKey.firstMatch(wrapper);
  if (key == null) return null;
  var position = key.end;
  while (position < wrapper.length && _isWhitespace(wrapper[position])) {
    position++;
  }
  if (position >= wrapper.length) return null;
  final char = wrapper[position];
  if (char == "'" || char == '"') {
    return _decodeJavaScriptString(wrapper, position);
  }
  if (char == '{') {
    return _extractJavaScriptObject(wrapper, position).value;
  }
  return null;
}

String? _extractYtAtR(String webPage) {
  final assignment = _ytAtR.firstMatch(webPage);
  if (assignment == null) return null;
  final equals = webPage.indexOf('=', assignment.end);
  if (equals < 0) return null;
  var position = equals + 1;
  while (position < webPage.length && _isWhitespace(webPage[position])) {
    position++;
  }
  return _decodeJavaScriptString(webPage, position);
}

String? _decodeJavaScriptString(String source, int start) {
  var position = start;
  if (position >= source.length) return null;
  final first = source[position];
  if (first != "'" && first != '"') return null;
  final quote = source[position++];
  final decoded = StringBuffer();
  while (position < source.length) {
    final char = source[position++];
    if (char == quote) return decoded.toString();
    if (char != '\\') {
      decoded.write(char);
      continue;
    }
    if (position >= source.length) return null;
    final escaped = source[position++];
    switch (escaped) {
      case "'":
      case '"':
      case '\\':
      case '/':
        decoded.write(escaped);
      case 'b':
        decoded.write('\b');
      case 'f':
        decoded.write('\f');
      case 'n':
        decoded.write('\n');
      case 'r':
        decoded.write('\r');
      case 't':
        decoded.write('\t');
      case 'u':
      case 'x':
        final digits = escaped == 'u' ? 4 : 2;
        if (position + digits > source.length) return null;
        final codePoint = int.tryParse(
          source.substring(position, position + digits),
          radix: 16,
        );
        if (codePoint == null) return null;
        decoded.writeCharCode(codePoint & 0xFFFF);
        position += digits;
      case '\n':
        continue;
      default:
        decoded.write(escaped);
    }
  }
  return null;
}

/// Kotlin `Char.isWhitespace()` for the practical whitespace set of
/// JavaScript sources.
bool _isWhitespace(String char) {
  if (char.length != 1) return false;
  final code = char.codeUnitAt(0);
  return code == 0x20 || (code >= 0x09 && code <= 0x0D);
}

RegExpMatch? _findFrom(RegExp regex, String input, int start) {
  for (final match in regex.allMatches(input, start)) {
    return match;
  }
  return null;
}

/// Port of the internal `requireSize`.
void requireSize(String value, int limit, String name) {
  if (value.length > limit) {
    throw PoTokenException('$name exceeds its size limit');
  }
}

/// Port of the internal `requireFieldCount`.
void requireFieldCount(Map<String, Object?> value) {
  if (value.length > _jsonFieldLimit) {
    throw PoTokenException('JSON object has too many fields');
  }
}
