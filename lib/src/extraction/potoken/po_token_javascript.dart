/// Port of `extraction/potoken/PoTokenJavaScript.kt`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../json.dart';
import 'po_token_exception.dart';
import 'web_page_attestation_challenge.dart';

const int _attestationLimit = 4 * 1024 * 1024;
const int _interpreterLimit = 8 * 1024 * 1024;
const int _integrityLimit = 1024 * 1024;
const int _decodedLimit = 64 * 1024;
const int _listCountLimit = 64 * 1024;

/// Sensitive integrity token bytes and its server lifetime. Do not log this
/// value.
class IntegrityTokenData {
  final String tokenJavaScript;
  final int lifetimeSeconds;

  const IntegrityTokenData(this.tokenJavaScript, this.lifetimeSeconds);

  @override
  String toString() =>
      'IntegrityTokenData(tokenJavaScript=${tokenJavaScript.length} chars, '
      'lifetimeSeconds=$lifetimeSeconds)';
}

WebPageAttestationContext parseWebPageAttestationContext(String webPage) {
  final context = extractWebPageAttestationContext(webPage);
  if (context == null) {
    throw PoTokenException('Web page has no paired BotGuard challenge and event ID');
  }
  return context;
}

String parseAttestationInterpreterUrl(String rawAttestation) {
  requireSize(rawAttestation, _attestationLimit, 'attestation response');
  try {
    final decoded = jsonDecode(rawAttestation);
    final root = jmap(decoded);
    if (root == null) {
      throw PoTokenException('Invalid BotGuard attestation response');
    }
    requireFieldCount(root);
    final challenge = jmap(root['bgChallenge']);
    if (challenge == null) {
      throw PoTokenException('Attestation response has no BotGuard challenge');
    }
    requireFieldCount(challenge);
    return _attestationInterpreterUrl(challenge);
  } catch (error) {
    if (error is PoTokenException) rethrow;
    throw PoTokenException('Invalid BotGuard attestation response');
  }
}

String _attestationInterpreterUrl(Map<String, Object?> challenge) {
  final interpreterUrl = jmap(challenge['interpreterUrl']);
  if (interpreterUrl == null) {
    throw PoTokenException('Attestation response has no BotGuard interpreter URL');
  }
  requireFieldCount(interpreterUrl);
  final value = jstr(interpreterUrl['privateDoNotAccessOrElseTrustedResourceUrlWrappedValue']);
  if (value == null) {
    throw PoTokenException('Attestation response has no BotGuard interpreter URL');
  }
  requireSize(value, _interpreterLimit, 'interpreter URL');
  return requireTrustedAttestationInterpreterUrl(value);
}

String requireTrustedAttestationInterpreterUrl(String value) {
  requireSize(value, 2048, 'interpreter URL');
  final rawUrl = value.startsWith('//') ? 'https:$value' : value;
  final Uri url;
  try {
    url = Uri.parse(rawUrl);
  } catch (_) {
    throw PoTokenException('BotGuard returned an invalid interpreter URL');
  }
  final port = url.port == 0 ? 443 : url.port;
  if (url.scheme != 'https' ||
      port != 443 ||
      !_trustedInterpreterHosts.contains(url.host) ||
      url.userInfo.isNotEmpty ||
      !_isTrustedInterpreterPath(url.host, url.path)) {
    throw PoTokenException('BotGuard returned an untrusted interpreter URL');
  }
  return url.toString();
}

String parseAttestationChallengeData(
  String rawAttestation,
  String interpreterJavascript,
) {
  requireSize(rawAttestation, _attestationLimit, 'attestation response');
  requireSize(interpreterJavascript, _interpreterLimit, 'interpreter');
  try {
    final decoded = jsonDecode(rawAttestation);
    final root = jmap(decoded);
    if (root == null) {
      throw PoTokenException('Invalid BotGuard attestation response');
    }
    requireFieldCount(root);
    final challenge = jmap(root['bgChallenge']);
    if (challenge == null) {
      throw PoTokenException('Attestation response has no BotGuard challenge');
    }
    requireFieldCount(challenge);
    final interpreterUrl = _attestationInterpreterUrl(challenge);
    final interpreterHash = challenge['interpreterHash'];
    if (interpreterHash == null) {
      throw PoTokenException('Challenge is missing interpreter hash');
    }
    final program = challenge['program'];
    if (program == null) {
      throw PoTokenException('Challenge is missing program');
    }
    final globalName = challenge['globalName'];
    if (globalName == null) {
      throw PoTokenException('Challenge is missing global name');
    }
    final result = <String, Object?>{
      'interpreterJavascript': <String, Object?>{
        'privateDoNotAccessOrElseSafeScriptWrappedValue': interpreterJavascript,
        'privateDoNotAccessOrElseTrustedResourceUrlWrappedValue': interpreterUrl,
      },
      'interpreterHash': interpreterHash,
      'program': program,
      'globalName': globalName,
    };
    return jsonEncode(result);
  } catch (error) {
    if (error is PoTokenException) rethrow;
    throw PoTokenException('Invalid BotGuard attestation response');
  }
}

IntegrityTokenData parseIntegrityTokenData(String rawIntegrityTokenData) {
  requireSize(rawIntegrityTokenData, _integrityLimit, 'integrity response');
  try {
    final decoded = jsonDecode(rawIntegrityTokenData);
    final data = jlist(decoded);
    if (data == null || data.length < 2 || data.length > 3) {
      throw PoTokenException('Invalid BotGuard integrity response');
    }
    final token = _base64ToU8(jstr(data[0]) ?? '');
    final lifetime = int.tryParse(jstr(data[1]) ?? '');
    if (lifetime == null) {
      throw PoTokenException('Invalid BotGuard integrity response');
    }
    return IntegrityTokenData(token, lifetime);
  } catch (error) {
    if (error is PoTokenException) rethrow;
    throw PoTokenException('Invalid BotGuard integrity response');
  }
}

String stringToU8(String identifier) {
  requireSize(identifier, 1024, 'identifier');
  final bytes = utf8.encode(identifier);
  if (bytes.length > 1024) {
    throw PoTokenException('identifier exceeds its size limit');
  }
  return _newUint8Array(bytes);
}

String u8ToBase64(String poToken) {
  requireSize(poToken, _decodedLimit, 'token byte list');
  final values = poToken.split(',');
  if (values.length > _listCountLimit ||
      values.any((it) => it.isEmpty || it.length > 3)) {
    throw PoTokenException('Invalid BotGuard token byte list');
  }
  final bytes = Uint8List(values.length);
  for (var index = 0; index < values.length; index++) {
    final number = int.tryParse(values[index]);
    if (number == null) {
      throw PoTokenException('Invalid BotGuard token byte');
    }
    if (number < 0 || number > 255) {
      throw PoTokenException('BotGuard token byte is out of range');
    }
    bytes[index] = number;
  }
  return base64UrlEncode(bytes);
}

String _base64ToU8(String base64) {
  requireSize(base64, _decodedLimit, 'integrity token');
  final normalized =
      base64.replaceAll('+', '-').replaceAll('/', '_').replaceAll('.', '=');
  final withoutPadding = normalized;
  var lastNonPadding = withoutPadding.length;
  while (lastNonPadding > 0 && withoutPadding[lastNonPadding - 1] == '=') {
    lastNonPadding--;
  }
  final body = withoutPadding.substring(0, lastNonPadding);
  if (normalized.length % 4 == 1 || body.contains('=')) {
    throw PoTokenException('Cannot decode BotGuard base64 payload');
  }
  final padded =
      normalized + '=' * ((4 - normalized.length % 4) % 4);
  final Uint8List bytes;
  try {
    bytes = base64Url.decode(padded);
  } catch (_) {
    throw PoTokenException('Cannot decode BotGuard base64 payload');
  }
  if (bytes.length > _decodedLimit) {
    throw PoTokenException('BotGuard integrity token is too large');
  }
  return _newUint8Array(bytes);
}

String _newUint8Array(List<int> contents) =>
    'new Uint8Array([${contents.map((it) => (it & 0xff).toString()).join(',')}])';

bool _isTrustedInterpreterPath(String host, String path) =>
    path == '/botguard.js' ||
    (host == 'www.google.com' &&
        RegExp(r'^/js/th/[A-Za-z0-9_-]{20,256}\.js$').hasMatch(path));

const Set<String> _trustedInterpreterHosts = {'www.google.com', 'www.gstatic.com'};
