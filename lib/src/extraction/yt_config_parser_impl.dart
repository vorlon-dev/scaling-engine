/// Port of `extraction/YtConfigParserImpl.kt`.
///
/// The Kotlin original delegates its bounded no-redirect text fetches to the
/// cipher module's `RestrictedHttpFetch`; this port performs the same
/// exchange directly through `ZoozyHttpClient.openStream` plus
/// `bodyAsTextLimited` so the module stays self-contained.
library;

import 'dart:async';
import 'dart:convert';

import '../cipher/remote_player_config_store.dart'
    show RemotePlayerConfigStore;
import '../cipher/youtube_cipher_service.dart'
    show YouTubeCipherService, validatedPlayerScriptUrl;
import '../errors.dart' show ZoozyCancellationException;
import '../http.dart' show ZoozyHttpClient, ZoozyHttpRequest;
import '../innertube.dart' show InnerTube;
import '../logger.dart';
import '../models/youtube_client.dart' show YouTubeClient;
import '../response_body.dart' show bodyAsTextLimited;
import 'extraction_models.dart' show PlayerConfig;
import 'yt_config_parser.dart';

class YtConfigParserImpl implements YtConfigParser {
  final ZoozyHttpClient httpClient;
  final InnerTube innerTube;
  final RemotePlayerConfigStore? remotePlayerConfigStore;
  final InnerTubeLogger logger;

  /// When set, the signature-timestamp fallback reuses the cipher service's
  /// player download.
  final YouTubeCipherService? cipherService;

  YtConfigParserImpl(
    this.httpClient,
    this.innerTube, [
    this.remotePlayerConfigStore,
    InnerTubeLogger? logger,
    this.cipherService,
  ]) : logger = logger ?? innerTubeLoggerNone;

  @override
  Future<PlayerConfig> fetchConfig(
    String videoId, {
    bool useLoginCookies = false,
  }) async {
    if (!_matchesEntire(_safeVideoId, videoId)) {
      throw ArgumentError('Invalid video ID');
    }
    return _fetchConfigPage(
      videoId,
      useLoginCookies,
      'https://www.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1',
      'watch',
      null,
    );
  }

  @override
  Future<PlayerConfig> fetchEmbeddedConfig(
    String videoId, {
    bool useLoginCookies = false,
  }) async {
    if (!_matchesEntire(_safeVideoId, videoId)) {
      throw ArgumentError('Invalid video ID');
    }
    return _fetchConfigPage(
      videoId,
      useLoginCookies,
      'https://www.youtube.com/embed/$videoId?html5=1',
      'embed',
      'https://www.reddit.com/',
    );
  }

  Future<PlayerConfig> _fetchConfigPage(
    String videoId,
    bool useLoginCookies,
    String pageUrl,
    String pageKind,
    String? referer,
  ) async {
    String? cookie;
    final rawCookie = innerTube.cookie;
    if (rawCookie != null && useLoginCookies) {
      final joined = rawCookie
          .split(';')
          .map((part) => part.trim())
          .where((part) =>
              part.isNotEmpty && !part.toLowerCase().startsWith('pref='))
          .join('; ');
      cookie = joined.isEmpty ? null : joined;
    }

    Future<_FetchedConfigPage> fetchHtml(String? requestCookie) async {
      // Reuse completed-script progress, and accept only delimited timestamps
      // from an unfinished script.
      final timestampScan = SignatureTimestampScan(this);
      String? playerUrl;
      String? visitorData;
      String? clientVersion;
      String? encryptedHostFlags;
      String? storeStsPlayerUrl;
      int? storeSts;
      int? prefixTimestamp;
      var stoppedEarly = false;
      Future<bool> hasConfig(String html) async {
        visitorData ??= _extractVisitorData(html);
        clientVersion ??= _extractClientVersion(html);
        if (visitorData == null || clientVersion == null) return false;
        if (pageKind == 'embed') {
          encryptedHostFlags ??= _extractEncryptedHostFlags(html);
          if (encryptedHostFlags == null) return false;
        }
        // A later prefix can contain a higher-priority player URL. Match the
        // final parse.
        final url = _extractPlayerUrl(html);
        if (url == null) return false;
        playerUrl = url;
        prefixTimestamp = timestampScan.scanPrefix(html);
        if (prefixTimestamp != null) {
          stoppedEarly = true;
          return true;
        }
        if (storeStsPlayerUrl != url) {
          storeStsPlayerUrl = url;
          storeSts = remotePlayerConfigStore
              ?.getCachedSignatureTimestamp(url);
        }
        stoppedEarly = storeSts != null;
        return stoppedEarly;
      }

      final pageHeaders = <String, String>{
        'User-Agent': YouTubeClient.USER_AGENT_WEB,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': innerTube.locale.acceptLanguageHeader(),
      };
      if (referer != null) pageHeaders['Referer'] = referer;
      if (requestCookie != null) pageHeaders['Cookie'] = requestCookie;
      final html = await _getText(
        httpClient,
        Uri.parse(pageUrl),
        _pageMaxBytes,
        hasConfig,
        pageHeaders,
        Duration(milliseconds: _pageTimeoutMs),
      );
      // A prefix accepted via cache may end in a partial number. Only natural
      // EOF delimits it.
      final timestamp =
          stoppedEarly ? prefixTimestamp : timestampScan.scan(html, isFinal: true);
      return _FetchedConfigPage(
        html,
        timestamp,
        playerUrl,
        visitorData,
        clientVersion,
        encryptedHostFlags,
        stoppedEarly,
      );
    }

    final _FetchedConfigPage fetched;
    try {
      fetched = await fetchHtml(cookie);
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      if (cookie == null) rethrow;
      logW(
        logger,
        _tag,
        'authenticated config page unavailable; retrying without cookies',
        details: {'exceptionType': error.runtimeType.toString()},
      );
      fetched = await fetchHtml(null);
    }
    final html = fetched.html;
    final playerUrl = (fetched.stoppedEarly ? fetched.playerUrl : null) ??
        _extractPlayerUrl(html) ??
        await _fetchIframePlayerUrl();
    if (playerUrl == null) {
      throw StateError('Unable to parse YouTube player JavaScript URL');
    }
    final resolvedSts = fetched.timestamp ??
        await remotePlayerConfigStore?.getSignatureTimestamp(playerUrl) ??
        await _fetchPlayerSignatureTimestamp(playerUrl);
    final visitorData = fetched.visitorData ?? _extractVisitorData(html);
    final clientVersion = fetched.clientVersion ?? _extractClientVersion(html);
    final encryptedHostFlags = pageKind == 'embed'
        ? fetched.encryptedHostFlags ?? _extractEncryptedHostFlags(html)
        : null;
    logD(
      logger,
      _tag,
      'fetchConfig parsed page=$pageKind htmlSize=${html.length} '
          'hasSts=${resolvedSts != null} hasVisitorData=${visitorData != null} '
          'hasEncryptedHostFlags=${encryptedHostFlags != null}',
    );
    return PlayerConfig(playerUrl, resolvedSts, visitorData, clientVersion,
        encryptedHostFlags);
  }

  Future<int?> _fetchPlayerSignatureTimestamp(String playerUrl) async {
    try {
      final js = cipherService != null
          ? await cipherService!.playerCode(playerUrl)
          : await _getText(
              httpClient,
              Uri.parse(playerUrl),
              _playerJsMaxBytes,
              null,
              {'User-Agent': YouTubeClient.USER_AGENT_WEB},
              Duration(milliseconds: _playerTimeoutMs),
            );
      return _extractSignatureTimestamp(js);
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      logD(
        logger,
        _tag,
        'player JS timestamp unavailable '
            'type=${error.runtimeType.toString()}',
      );
      return null;
    }
  }

  Future<String?> _fetchIframePlayerUrl() async {    try {
      final api = await _getText(
        httpClient,
        Uri.parse('https://www.youtube.com/iframe_api'),
        _iframeMaxBytes,
        null,
        {'User-Agent': YouTubeClient.USER_AGENT_WEB},
        Duration(milliseconds: _playerTimeoutMs),
      );
      final playerId = _extractPlayerId(api);
      if (playerId == null) return null;
      return _validatePlayerUrl(
          'https://www.youtube.com/s/player/$playerId/player_ias.vflset/en_GB/base.js');
    } catch (error) {
      if (error is ZoozyCancellationException) rethrow;
      logD(
        logger,
        _tag,
        'iframe player URL unavailable '
            'type=${error.runtimeType.toString()}',
      );
      return null;
    }
  }

  String? _extractPlayerUrl(String html) {
    for (final key in _playerUrlKeys) {
      var match = html.indexOf(key);
      while (match >= 0) {
        final start = match + key.length;
        final end = html.indexOf('"', start);
        if (end < 0) break;
        if (end > start) {
          final url = _playerUrlFromPath(_unescapeJs(html.substring(start, end)));
          if (url != null) return url;
        }
        match = html.indexOf(key, end);
      }
    }
    final unescaped = _unescapeJs(html);
    var position = 0;
    while (true) {
      final start = unescaped.indexOf(_playerPathPrefix, position);
      if (start < 0) return null;
      if (start > 0 &&
          _playerUrlBoundaryCharacters.contains(unescaped[start - 1])) {
        position = start + 1;
        continue;
      }
      var end = start;
      var lastScriptSuffix = -1;
      while (end < unescaped.length && !_quoteChars.contains(unescaped[end])) {
        if (end + 3 <= unescaped.length &&
            unescaped.substring(end, end + 3) == '.js') {
          lastScriptSuffix = end;
        }
        end++;
      }
      var candidate = start;
      while (candidate >= 0 && candidate < end) {
        var hashEnd = candidate + _playerPathPrefix.length;
        final hashStart = hashEnd;
        while (hashEnd < end &&
            _playerHashCharacters.contains(unescaped[hashEnd])) {
          hashEnd++;
        }
        if (hashEnd > hashStart &&
            _getOrNull(unescaped, hashEnd) == 0x2F /* / */ &&
            (candidate == start ||
                !_playerUrlBoundaryCharacters
                    .contains(unescaped[candidate - 1]))) {
          // Every later candidate shares this suffix, so search it only once.
          if (lastScriptSuffix > hashEnd) {
            final url =
                _playerUrlFromPath(unescaped.substring(candidate, end));
            if (url != null) return url;
          }
          break;
        }
        final from = candidate + _playerPathPrefix.length > hashEnd
            ? candidate + _playerPathPrefix.length
            : hashEnd;
        candidate = unescaped.indexOf(_playerPathPrefix, from);
      }
      position = end > start + 1 ? end : start + 1;
    }
  }

  String? _playerUrlFromPath(String path) => _validatePlayerUrl(path.startsWith('http')
      ? path
      : 'https://www.youtube.com${path.startsWith('/') ? path : '/$path'}');

  String _unescapeJs(String value) =>
      value.replaceAll('\\/', '/').replaceAll('\\u0026', '&');

  String? _extractPlayerId(String script) =>
      _playerIdRegex.firstMatch(script.replaceAll('\\/', '/'))?.group(1);

  int? _extractSignatureTimestamp(String html) =>
      SignatureTimestampScan(this).scan(html, isFinal: true);

  int? _extractClientVersion(String html) =>
      _extractConfigString(html, _clientVersionKeys);

  String? _extractEncryptedHostFlags(String html) =>
      _extractConfigString(html, _encryptedHostFlagsKeys);

  String? _extractVisitorData(String html) =>
      _extractConfigString(html, _visitorDataKeys);

  String? _extractConfigString(
    String html,
    List<String> keys,
  ) {
    final nextMatches = List<int>.generate(
        keys.length, (index) => html.indexOf(keys[index]));
    while (true) {
      var bestIndex = -1;
      var bestKey = -1;
      for (var key = 0; key < keys.length; key++) {
        final found = nextMatches[key];
        if (found >= 0 && (bestIndex < 0 || found < bestIndex)) {
          bestIndex = found;
          bestKey = key;
        }
      }
      if (bestIndex < 0) break;
      var start = bestIndex + keys[bestKey].length;
      nextMatches[bestKey] = html.indexOf(keys[bestKey], start);
      while (_getOrNull(html, start) != null &&
          _wsChars.contains(html.codeUnitAt(start))) {
        start++;
      }
      final colon = _getOrNull(html, start);
      start++;
      if (colon != 0x3A /* : */) continue;
      while (_getOrNull(html, start) != null &&
          _wsChars.contains(html.codeUnitAt(start))) {
        start++;
      }
      if (_getOrNull(html, start) != 0x22 /* " */) continue;
      var position = start + 1;
      final limit = html.length < start + _maxConfigStringLength
          ? html.length
          : start + _maxConfigStringLength;
      while (position < limit) {
        final char = html.codeUnitAt(position++);
        if (char == 0x5C /* \ */) {
          position++;
        } else if (char == 0x22 /* " */) {
          String? value;
          try {
            final decoded = jsonDecode(html.substring(start, position));
            if (decoded is String) value = decoded;
          } catch (_) {
            value = null;
          }
          if (value != null && value.trim().isNotEmpty) return value;
          break;
        }
      }
    }
    return null;
  }

  String? _validatePlayerUrl(String value) {
    final Uri parsed;
    try {
      parsed = Uri.parse(value);
    } catch (_) {
      return null;
    }
    if (parsed.scheme == 'https' &&
        parsed.port == 443 &&
        _approvedYouTubeHost(parsed.host) &&
        parsed.userInfo.isEmpty &&
        _matchesEntire(_playerPath, parsed.path)) {
      return value;
    }
    return null;
  }

  /// Port of the Kotlin `getText`: bounded GET with manual redirects to
  /// approved YouTube URLs only.
  Future<String> _getText(
    ZoozyHttpClient client,
    Uri url,
    int maxBytes,
    FutureOr<bool> Function(String prefix)? stopWhen,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    var currentUrl = url;
    for (var redirectCount = 0; redirectCount <= _maxRedirects; redirectCount++) {
      final response = await client.noRedirects().openStream(ZoozyHttpRequest(
            method: 'GET',
            url: currentUrl,
            headers: headers,
            timeout: timeout,
          ));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return bodyAsTextLimited(response, maxBytes, stopWhen: stopWhen);
      }
      await response.channel.cancel(null);
      final location = response.header('location');
      if (location == null ||
          !_redirectStatusCodes.contains(response.statusCode) ||
          redirectCount >= _maxRedirects) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final Uri redirectUrl;
      try {
        redirectUrl = currentUrl.resolve(location);
      } catch (_) {
        throw StateError('HTTP ${response.statusCode}');
      }
      if (!_approvedYouTubeUrl(redirectUrl)) {
        throw StateError('HTTP ${response.statusCode}');
      }
      currentUrl = redirectUrl;
    }
    throw StateError('Too many redirects');
  }

  bool _approvedYouTubeUrl(Uri url) =>
      url.scheme == 'https' &&
      url.port == 443 &&
      _approvedYouTubeHost(url.host) &&
      url.userInfo.isEmpty &&
      (url.path == '/watch' ||
          url.path == '/iframe_api' ||
          _matchesEntire(_embedPath, url.path) ||
          _matchesEntire(_playerPath, url.path));

  bool _approvedYouTubeHost(String host) =>
      host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' ||
      host.endsWith('.youtube-nocookie.com');

  // -------------------------------------------------------------------------
  // Signature-timestamp scan (`SignatureTimestampScan` + helpers)
  // -------------------------------------------------------------------------

  int? _scanSignatureTimestamp(
    String html, {
    bool allowEndOfInput = true,
  }) {
    var position = 0;
    while (position < html.length) {
      final start = position;
      final char = html.codeUnitAt(position++);
      int keyStart;
      int keyEnd;
      if (char == 0x2F /* / */) {
        final next = _getOrNull(html, position);
        if (next == 0x2F /* / */) {
          final index = html.indexOf('\n', position + 1);
          position = index >= 0 ? index : html.length;
          continue;
        }
        if (next == 0x2A /* * */) {
          final index = html.indexOf('*/', position + 1);
          position = index >= 0 ? index + 2 : html.length;
          continue;
        }
        // A lone '/' may start a regex literal.
        var previous = start - 1;
        while (previous >= 0 && _isWhitespace(html.codeUnitAt(previous))) {
          previous--;
        }
        // shortcut: recognizes regexes at expression starts, extend only for
        // observed player syntax.
        if (previous < 0 ||
            _regexBoundaryChars.contains(html.codeUnitAt(previous))) {
          var inClass = false;
          while (position < html.length &&
              html.codeUnitAt(position) != 0x0A &&
              html.codeUnitAt(position) != 0x0D) {
            final scanned = html.codeUnitAt(position++);
            if (scanned == 0x5C /* \ */) {
              position++;
            } else if (scanned == 0x5B /* [ */) {
              inClass = true;
            } else if (scanned == 0x5D /* ] */) {
              inClass = false;
            } else if (scanned == 0x2F /* / */) {
              if (!inClass) break;
            }
          }
        }
        continue;
      }
      if (char == 0x22 /* " */ || char == 0x27 /* ' */ || char == 0x60 /* ` */) {
        while (position < html.length && html.codeUnitAt(position) != char) {
          if (html.codeUnitAt(position) == 0x5C /* \ */) position++;
          position++;
        }
        if (position >= html.length) break;
        keyStart = start + 1;
        keyEnd = position;
        position++;
      } else if (_isLetter(char) || char == 0x5F /* _ */ || char == 0x24 /* $ */) {
        while (position < html.length &&
            (_isLetterOrDigit(html.codeUnitAt(position)) ||
                html.codeUnitAt(position) == 0x5F ||
                html.codeUnitAt(position) == 0x24)) {
          position++;
        }
        keyStart = start;
        keyEnd = position;
      } else {
        continue;
      }
      if (!_isTimestampKey(html, keyStart, keyEnd)) continue;
      while (position < html.length &&
          _isWhitespace(html.codeUnitAt(position))) {
        position++;
      }
      if (_getOrNull(html, position) != 0x3A /* : */) continue;
      position++;
      while (position < html.length &&
          _isWhitespace(html.codeUnitAt(position))) {
        position++;
      }
      final numberStart = position;
      while (position < html.length &&
          html.codeUnitAt(position) >= 0x30 &&
          html.codeUnitAt(position) <= 0x39) {
        position++;
      }
      final next = _getOrNull(html, position);
      // A streamed chunk can split a UTF-8 character and decode its partial
      // bytes as replacement text.
      final bool hasBoundary;
      if (next == null || next == 0xFFFD || next == 0x24 /* $ */) {
        hasBoundary = allowEndOfInput;
      } else {
        hasBoundary = !_isLetterOrDigit(next) &&
            next != 0x2E /* . */ &&
            next != 0x5F /* _ */;
      }
      if (position - numberStart == 5 && hasBoundary) {
        var value = 0;
        for (var index = numberStart; index < position; index++) {
          value = value * 10 + (html.codeUnitAt(index) - 0x30);
        }
        return value;
      }
    }
    return null;
  }

  bool _isTimestampKey(
    String html,
    int start,
    int end,
  ) {
    final length = end - start;
    if (length == 3) {
      return (html.codeUnitAt(start) == 0x73 &&
              html.codeUnitAt(start + 1) == 0x74 &&
              html.codeUnitAt(start + 2) == 0x73) ||
          (html.codeUnitAt(start) == 0x53 &&
              html.codeUnitAt(start + 1) == 0x54 &&
              html.codeUnitAt(start + 2) == 0x53);
    }
    if (length == 18) {
      return html.codeUnitAt(start) == 0x73 &&
          html.substring(start, start + 18) == 'signatureTimestamp';
    }
    return false;
  }

  static const String _tag = 'YtConfigParser';
  static const int _pageTimeoutMs = 10000;
  static const int _playerTimeoutMs = 8000;
  static const int _pageMaxBytes = 4 * 1024 * 1024;
  static const int _playerJsMaxBytes = 8 * 1024 * 1024;
  static const int _iframeMaxBytes = 1 * 1024 * 1024;
  static const int _maxRedirects = 3;
  static const Set<int> _redirectStatusCodes = {301, 302, 303, 307, 308};
  static final RegExp _safeVideoId = RegExp(r'[A-Za-z0-9_-]{1,64}');
  static final RegExp _embedPath = RegExp(r'/embed/[A-Za-z0-9_-]{1,64}');
  static final RegExp _playerPath = RegExp(r'/s/player/[A-Za-z0-9_-]+/.+\.js');
  static const String _playerPathPrefix = '/s/player/';
  static const String _playerHashCharacters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
  static const String _playerUrlBoundaryCharacters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:/';
  static final RegExp _playerIdRegex = RegExp(r'/s/player/([a-zA-Z0-9_-]+)/');
  static const List<String> _playerUrlKeys = ['"PLAYER_JS_URL":"', '"jsUrl":"'];
  static const int _maxConfigStringLength = 64 * 1024;
  static const List<String> _clientVersionKeys = [
    '"INNERTUBE_CLIENT_VERSION"'
  ];
  static const List<String> _encryptedHostFlagsKeys = ['"encryptedHostFlags"'];
  static const List<String> _visitorDataKeys = [
    '"VISITOR_DATA"',
    '"visitorData"'
  ];
}

class _FetchedConfigPage {
  final String html;
  final int? timestamp;
  final String? playerUrl;
  final String? visitorData;
  final String? clientVersion;
  final String? encryptedHostFlags;
  final bool stoppedEarly;

  const _FetchedConfigPage(
    this.html,
    this.timestamp,
    this.playerUrl,
    this.visitorData,
    this.clientVersion,
    this.encryptedHostFlags,
    this.stoppedEarly,
  );
}

/// Port of the inner `SignatureTimestampScan` class.
class SignatureTimestampScan {
  final YtConfigParserImpl _owner;

  SignatureTimestampScan(this._owner);

  int _position = 0;
  int _bodyStart = -1;
  int _closingPosition = 0;
  int? _timestamp;

  int? scanPrefix(String html) {
    final scanned = scan(html);
    if (scanned != null) return scanned;
    if (_bodyStart >= 0) {
      return _scanInner(html.substring(_bodyStart), allowEndOfInput: false);
    }
    return null;
  }

  int? scan(String html, {bool isFinal = false}) {
    final existing = _timestamp;
    if (existing != null) return existing;
    if (!html.trimLeft().startsWith('<')) {
      return _scanInner(html, allowEndOfInput: isFinal);
    }
    while (true) {
      if (_bodyStart < 0) {
        final start = _indexOfIgnoreCase(html, '<script', _position);
        if (start < 0) {
          _position =
              _position > html.length - 6 ? _position : html.length - 6;
          return null;
        }
        final boundary = _getOrNull(html, start + 7);
        if (boundary == null) return null;
        if (_isLetterOrDigit(boundary) || boundary == 0x5F /* _ */) {
          _position = start + 7;
          continue;
        }
        final end = html.indexOf('>', start + 7);
        if (end < 0) {
          _position = start;
          return null;
        }
        _bodyStart = end + 1;
        _closingPosition = _bodyStart;
      }
      var close = _indexOfIgnoreCase(html, '</script', _closingPosition);
      var end = -1;
      while (close >= 0) {
        end = close + 8;
        while (_getOrNull(html, end) != null &&
            _wsChars.contains(html.codeUnitAt(end))) {
          end++;
        }
        if (_getOrNull(html, end) == 0x3E /* > */) break;
        if (end == html.length) {
          _closingPosition = close;
          if (!isFinal) return null;
          close = -1;
          break;
        }
        close = _indexOfIgnoreCase(html, '</script', close + 8);
      }
      if (close < 0 && !isFinal) {
        _closingPosition = _closingPosition > html.length - 8
            ? _closingPosition
            : html.length - 8;
        return null;
      }
      _timestamp = _scanInner(
        html.substring(_bodyStart, close < 0 ? html.length : close),
        allowEndOfInput: false,
      );
      final found = _timestamp;
      if (found != null || close < 0) return found;
      _position = end + 1;
      _bodyStart = -1;
    }
  }

  int? _scanInner(String html, {required bool allowEndOfInput}) =>
      _owner._scanSignatureTimestamp(html, allowEndOfInput: allowEndOfInput);
}

// -----------------------------------------------------------------------------
// Character and string helpers shared by the scans.
// -----------------------------------------------------------------------------

const String _wsChars = ' \t\r\n\x0B\x0C';
const String _regexBoundaryChars = '=(:,[!&|?;{}';
const String _quoteChars = '"\'\\';

bool _isLetter(int codeUnit) =>
    (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7A) ||
    (codeUnit >= 0xC0 && codeUnit != 0xD7 && codeUnit != 0xF7);

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

bool _isLetterOrDigit(int codeUnit) => _isLetter(codeUnit) || _isDigit(codeUnit);

bool _isWhitespace(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0A ||
    codeUnit == 0x0B ||
    codeUnit == 0x0C ||
    codeUnit == 0x0D ||
    codeUnit == 0x85 ||
    codeUnit == 0xA0 ||
    codeUnit == 0x2028 ||
    codeUnit == 0x2029 ||
    codeUnit == 0xFEFF;

int? _getOrNull(String value, int index) =>
    index >= 0 && index < value.length ? value.codeUnitAt(index) : null;

int _indexOfIgnoreCase(String haystack, String needle, int from) {
  final limit = haystack.length - needle.length;
  for (var index = from < 0 ? 0 : from; index <= limit; index++) {
    if (_regionMatchesIgnoreCase(haystack, index, needle)) return index;
  }
  return -1;
}

bool _regionMatchesIgnoreCase(String value, int offset, String other) {
  if (offset < 0 || offset + other.length > value.length) return false;
  for (var index = 0; index < other.length; index++) {
    final a = value.codeUnitAt(offset + index);
    final b = other.codeUnitAt(index);
    if (a == b) continue;
    final lowerA = (a >= 0x41 && a <= 0x5A) ? a + 0x20 : a;
    final lowerB = (b >= 0x41 && b <= 0x5A) ? b + 0x20 : b;
    if (lowerA != lowerB) return false;
  }
  return true;
}

bool _matchesEntire(RegExp regex, String value) {
  final match = regex.firstMatch(value);
  return match != null && match.start == 0 && match.end == value.length;
}
