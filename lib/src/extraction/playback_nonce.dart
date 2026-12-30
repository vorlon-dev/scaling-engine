/// Port of `extraction/PlaybackNonce.kt`.
library;

import 'dart:math' as math;

import '../utils/iterable.dart';

final math.Random _random = math.Random();

String generateClientPlaybackNonce() {
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    buffer.write(_cpnAlphabet[_random.nextInt(_cpnAlphabet.length)]);
  }
  return buffer.toString();
}

String appendClientPlaybackNonce(
  String url,
  String clientPlaybackNonce,
) {
  if (!_validNonce(clientPlaybackNonce)) return url;
  final parsed = _approvedMediaUrl(url);
  if (parsed == null) return url;
  if (parsed.queryParameters.containsKey('cpn')) return url;
  return _addQueryBeforeFragment(url, 'cpn=$clientPlaybackNonce');
}

String appendHlsClientPlaybackNonce(
  String url,
  String clientPlaybackNonce,
) {
  if (!_validNonce(clientPlaybackNonce) || !isAllowedHlsUrl(url)) return url;
  if (_tryParseUrl(url)?.queryParameters.containsKey('cpn') == true) return url;
  return _addQueryBeforeFragment(url, 'cpn=$clientPlaybackNonce');
}

bool isAllowedHlsUrl(String value) {
  final parsed = _tryParseUrl(value);
  if (parsed == null) return false;
  final host = parsed.host;
  return parsed.scheme == 'https' &&
      parsed.port == 443 &&
      parsed.userInfo.isEmpty &&
      (host == 'googlevideo.com' || host.endsWith('.googlevideo.com') ||
          host == 'youtube.com' || host.endsWith('.youtube.com')) &&
      (parsed.path.startsWith('/manifest/') ||
          parsed.path.startsWith('/api/manifest/'));
}

String replaceClientPlaybackNonce(
  String url,
  String clientPlaybackNonce,
) {
  if (!_validNonce(clientPlaybackNonce)) return url;
  if (_approvedMediaUrl(url) == null) return url;
  final match = _cpnRegex.firstMatch(url.substringBefore('#'));
  if (match == null) {
    return appendClientPlaybackNonce(url, clientPlaybackNonce);
  } else {
    return url.replaceRange(
      match.start,
      match.end,
      '${match.group(1)}cpn=$clientPlaybackNonce',
    );
  }
}

Uri? _tryParseUrl(String value) {
  try {
    return Uri.parse(value);
  } catch (_) {
    return null;
  }
}

Uri? _approvedMediaUrl(String value) {
  final parsed = _tryParseUrl(value);
  if (parsed == null) return null;
  final host = parsed.host;
  if (parsed.scheme == 'https' &&
      parsed.port == 443 &&
      (host == 'googlevideo.com' || host.endsWith('.googlevideo.com')) &&
      parsed.path == '/videoplayback' &&
      parsed.userInfo.isEmpty) {
    return parsed;
  }
  return null;
}

String _addQueryBeforeFragment(
  String url,
  String parameter,
) {
  final fragmentIndex = url.indexOf('#');
  final beforeFragment =
      fragmentIndex < 0 ? url : url.substring(0, fragmentIndex);
  final fragment = fragmentIndex < 0 ? '' : url.substring(fragmentIndex);
  return beforeFragment +
      (beforeFragment.contains('?') ? '&$parameter' : '?$parameter') +
      fragment;
}

bool _validNonce(String value) =>
    value.length == 16 &&
    value.codeUnits.every(_cpnAlphabetCodeUnits.contains);

const String _cpnAlphabet =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';
final Set<int> _cpnAlphabetCodeUnits = Set<int>.of(_cpnAlphabet.codeUnits);
final RegExp _cpnRegex = RegExp(r'([?&])cpn=[^&#]*');
