/// Port of `InnerTube.kt` — the core InnerTube API client.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'errors.dart';
import 'http.dart';
import 'json.dart';
import 'logger.dart';
import 'models/models.dart';
import 'models/body/browse_body.dart';
import 'models/body/feedback_body.dart';
import 'models/body/get_queue_body.dart';
import 'models/body/get_search_suggestions_body.dart';
import 'models/body/get_transcript_body.dart';
import 'models/body/like_body.dart';
import 'models/body/next_body.dart';
import 'models/body/player_body.dart';
import 'models/body/perform_comment_action_body.dart';
import 'models/body/playlist_delete_body.dart';
import 'models/body/resolve_url_body.dart';
import 'models/body/search_body.dart';
import 'models/body/subscribe_body.dart';
import 'models/body/create_playlist_body.dart';
import 'models/body/edit_playlist_body.dart';
import 'models/body/create_comment_body.dart';
import 'models/body/create_comment_reply_body.dart';
import 'models/body/delete_privately_owned_entity_body.dart';
import 'models/body/account_menu_body.dart';
import 'models/body/accounts_list_body.dart';
import 'models/response/image_upload_response.dart';
import 'response_body.dart';
import 'utils/connection_reuse.dart';
import 'utils/concurrency.dart';
import 'utils/iterable.dart';
import 'utils/mutex.dart';
import 'utils/state_flow.dart';
import 'utils/utils.dart';

/// The HTTP status failure type, port of `InnerTubeHttpException`.
class InnerTubeHttpException extends Error {
  final String operation;
  final int statusCode;

  InnerTubeHttpException(this.operation, this.statusCode);

  @override
  String toString() => '$operation failed with HTTP $statusCode';
}

String _logType(Object error) => error.runtimeType.toString();

const _unset = Object();

/// Immutable request identity. Contains credentials and must not be
/// serialized or logged directly. Port of the Kotlin `SessionSnapshot`.
// data class
class SessionSnapshot {
  const SessionSnapshot({
    this.locale = defaultYouTubeLocale,
    this.visitorData,
    this.dataSyncId,
    this.delegatedSessionId,
    this.authUser = '0',
    this.cookie,
    this.sapisid,
    this.useLoginForBrowse = false,
    this.regionOverrideActive = false,
    this.generation = 0,
  });

  SessionSnapshot copy({
    YouTubeLocale? locale,
    Object? visitorData = _unset,
    Object? dataSyncId = _unset,
    Object? delegatedSessionId = _unset,
    String? authUser,
    Object? cookie = _unset,
    Object? sapisid = _unset,
    bool? useLoginForBrowse,
    bool? regionOverrideActive,
    int? generation,
  }) =>
      SessionSnapshot(
        locale: locale ?? this.locale,
        visitorData: visitorData == _unset ? this.visitorData : visitorData as String?,
        dataSyncId: dataSyncId == _unset ? this.dataSyncId : dataSyncId as String?,
        delegatedSessionId:
            delegatedSessionId == _unset ? this.delegatedSessionId : delegatedSessionId as String?,
        authUser: authUser ?? this.authUser,
        cookie: cookie == _unset ? this.cookie : cookie as String?,
        sapisid: sapisid == _unset ? this.sapisid : sapisid as String?,
        useLoginForBrowse: useLoginForBrowse ?? this.useLoginForBrowse,
        regionOverrideActive: regionOverrideActive ?? this.regionOverrideActive,
        generation: generation ?? this.generation,
      );

  @override
  bool operator ==(Object other) =>
      other is SessionSnapshot &&
      other.locale == locale &&
      other.visitorData == visitorData &&
      other.dataSyncId == dataSyncId &&
      other.delegatedSessionId == delegatedSessionId &&
      other.authUser == authUser &&
      other.cookie == cookie &&
      other.sapisid == sapisid &&
      other.useLoginForBrowse == useLoginForBrowse &&
      other.regionOverrideActive == regionOverrideActive &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(
      locale,
      visitorData,
      dataSyncId,
      delegatedSessionId,
      authUser,
      cookie,
      sapisid,
      useLoginForBrowse,
      regionOverrideActive,
      generation);

  @override
  String toString() => 'SessionSnapshot('
      'locale=$locale, '
      'visitorData=${_presence(visitorData)}, '
      'dataSyncId=${_presence(dataSyncId)}, '
      'delegatedSessionId=${_presence(delegatedSessionId)}, '
      'authUser=${_presence(authUser)}, '
      'cookie=${_presence(cookie)}, '
      'sapisid=${_presence(sapisid)}, '
      'useLoginForBrowse=$useLoginForBrowse, '
      'regionOverrideActive=$regionOverrideActive, '
      'generation=$generation)';

  static String _presence(String? value) =>
      (value == null || value.trim().isEmpty) ? 'missing' : 'present';
}
}


/// The InnerTube client. Port of the Kotlin `InnerTube` class.
class InnerTube {
  final ZoozyHttpClient httpClient;
  final RetryDelay? _retryDelay;
  final InnerTubeLogger _logger;

  InnerTube(this.httpClient, [RetryDelay? retryDelay, InnerTubeLogger? logger])
      : _retryDelay = retryDelay,
        _logger = logger ?? innerTubeLoggerNone;

  RetryDelay get retryDelay => _retryDelay ?? defaultRetryDelay;
  InnerTubeLogger get logger => _logger;

  static const _tag = 'InnerTube';
  static const _originWww = 'https://www.youtube.com';
  static const _refererWww = '$_originWww/';
  static const _apiBaseWww = '$_originWww/youtubei/v1';

  static const _originMweb = 'https://m.youtube.com';
  static const _refererMweb = '$_originMweb/';
  static const _apiBaseMweb = '$_originMweb/youtubei/v1';

  static const _originMusic = 'https://music.youtube.com';
  static const _refererMusic = '$_originMusic/';
  static const _apiBaseMusic = '$_originMusic/youtubei/v1';
  static const _visitorDataUrl = '$_originWww/sw.js_data';
  static const _transcriptApiKey = 'AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30';

  static const _originStudio = 'https://studio.youtube.com';
  static const _refererStudio = '$_originStudio/';
  static const _apiBaseStudio = '$_originStudio/youtubei/v1';
  static const _tvBearerPlayerEndpoint = '$_apiBaseWww/player';
  static const _tvBearerTimeoutMs = 8000;
  static const _maxApiResponseBytes = 4 * 1024 * 1024;
  static const _maxResolveUrlResponseBytes = 256 * 1024;
  static const _videoIdPattern = '[A-Za-z0-9_-]{11}';
  static final RegExp _videoId = RegExp(_videoIdPattern);
  static const _maxTvBearerResponseBytes = 4 * 1024 * 1024;

  static const _transientStatusCodes = {408, 425, 429, 500, 502, 503, 504};
  static const _maxRetryAfterMs = 5000;
  static const _maxStatsResponseBytes = 64 * 1024;
  static const _statsHosts = {
    's.youtube.com',
    'www.youtube.com',
    'music.youtube.com',
  };
  static const _statsPaths = {'/api/stats/playback', '/api/stats/watchtime'};
  static const _mediaRequestHeaders = {
    'accept',
    'accept-language',
    'range',
    'user-agent',
  };
  static final RegExp _visitorDataRegex =
      RegExp(r'"(?:VISITOR_DATA|visitorData)"\s*:\s*"([^"]+)"');
  static const _maxUploadStartResponseBytes = 64 * 1024;
  static const _maxImageUploadResponseBytes = 64 * 1024;
  static const _maxUploadBytes = 300 * 1024 * 1024;
  static const _visitorFetchTimeoutMs = 15000;
  static const _serviceWorkerVisitorTimeoutMs = 4000;
  static const _maxMediaProbeBytes = 16;
  static const _fieldMaskHeader = 'X-Goog-FieldMask';
  static const _visitorFailureCooldownMs = 30000;
  static const _maxVisitorResponseBytes = 4 * 1024 * 1024;
  static const _playerResponseFieldMask =
      'playabilityStatus(status,reason,desktopLegacyAgeGateReason),'
      'streamingData(formats($_playerFormatFields),adaptiveFormats($_playerFormatFields),'
      'expiresInSeconds,hlsManifestUrl,dashManifestUrl,serverAbrStreamingUrl,drmParams,licenseInfos),'
      'videoDetails(videoId,title,author,channelId,lengthSeconds,musicVideoType,viewCount,thumbnail,isLiveContent),'
      'playbackTracking(videostatsPlaybackUrl,videostatsWatchtimeUrl,atrUrl,'
      'videostatsScheduledFlushWalltimeSeconds,videostatsDefaultFlushIntervalSeconds),'
      'playerConfig(audioConfig(loudnessDb,perceptualLoudnessDb),'
      'mediaCommonConfig(mediaUstreamerRequestConfig(videoPlaybackUstreamerConfig)))';
  static const _playerResponseTvFieldMask =
      '$_playerResponseFieldMask,'
      'adPlacements(adPlacementRenderer(config(adPlacementConfig(kind)),'
      'renderer(instreamVideoAdRenderer(playerVars,skipOffsetMilliseconds))))';

  static const _playerFormatFields =
      'itag,url,mimeType,bitrate,averageBitrate,width,height,contentLength,quality,audioQuality,'
      'approxDurationMs,audioSampleRate,audioChannels,loudnessDb,lastModified,xtags,audioTrack,isDrc,signatureCipher,'
      'drmFamilies,drmTrackType';

  // These requests are POSTs. The dart:io transport only follows redirects for
  // GET/HEAD, matching the Kotlin checkHttpMethod behaviour; the no-redirect
  // view below covers the GET cases.
  ZoozyHttpClient get _authenticatedPostClient => _noRedirectClient;

  ZoozyHttpClient get _anonymousClient => _noRedirectClient;

  ZoozyHttpClient? _noRedirectClientCache;
  bool _closed = false;

  /// Redirect-disabled client view. Throws once the tube is closed.
  /// Port of the Kotlin `internal val noRedirectClient`.
  ZoozyHttpClient get noRedirectClient {
    if (_closed) throw InnerTubeClosedException();
    final cached = _noRedirectClientCache;
    if (cached != null) return cached;
    return _noRedirectClientCache = httpClient.noRedirects();
  }

  ZoozyHttpClient get _noRedirectClient => noRedirectClient;

  // Post-client selection, port of postClient(...).
  ZoozyHttpClient _postClient(
    YouTubeClient client,
    SessionSnapshot requestSession, {
    bool includeAccountCookies = true,
  }) =>
      includeAccountCookies &&
              client.loginSupported &&
              (requestSession.cookie?.isNotEmpty ?? false) &&
              (requestSession.cookie?.trim().isNotEmpty ?? false)
          ? _authenticatedPostClient
          : _anonymousClient;

  _PrefCookieCache? _cachedPrefCookie;

  String _effectivePrefCookie(String? cookie, String hl, String gl) {
    final cached = _cachedPrefCookie;
    if (cached != null && cached.cookie == cookie && cached.hl == hl && cached.gl == gl) {
      return cached.value;
    }
    final built = injectPrefCookie(cookie, hl, gl);
    _cachedPrefCookie = _PrefCookieCache(cookie, hl, gl, built);
    return built;
  }

  /// Immutable request identity. Contains credentials and must not be
  /// serialized or logged directly. Port of the Kotlin `SessionSnapshot`.
  /// (Dart has no nested classes, so it lives at library scope.)
    final YouTubeLocale locale;
    final String? visitorData;
    final String? dataSyncId;

    /// Brand-account page id; null for a personal account.
    final String? delegatedSessionId;
    final String authUser;
    final String? cookie;
    final String? sapisid;
    final bool useLoginForBrowse;
    final bool regionOverrideActive;
    final int generation;


  SessionSnapshot _session = const SessionSnapshot();
  final StateFlow<SessionSnapshot> _sessionFlow =
      StateFlow<SessionSnapshot>(const SessionSnapshot());

  /// Stream of session changes (port of `sessionFlow`).
  StateFlow<SessionSnapshot> get sessionFlow => _sessionFlow;

  SessionSnapshot get _currentSession => _session;

  final Mutex _visitorDataFetchMutex = Mutex();
  final TaskScope _visitorDataScope = TaskScope();
  _VisitorDataFlight? _visitorDataFlight;

  bool _playerFieldMaskEnabled = true;

  final ConnectionRepeats connectionRepeats = ConnectionRepeats();

  String? _rejectedFieldMask;
  (SessionSnapshot, int)? _visitorDataFailure;
  final List<_SessionBoundRequest> _sessionBoundRequests = [];

  YouTubeLocale get locale => _session.locale;
  set locale(YouTubeLocale value) => _updateSession((it) => it.copy(locale: value));

  String? get visitorData => _session.visitorData;
  set visitorData(String? value) =>
      _updateSession((it) => it.copy(visitorData: sanitizeVisitorData(value)));

  String? get dataSyncId => _session.dataSyncId;
  set dataSyncId(String? value) => _updateSession((it) => it.copy(dataSyncId: value));

  String get authUser => _session.authUser;
  set authUser(String value) =>
      _updateSession((it) => it.copy(authUser: _sanitizeAuthUser(value)));

  String? get cookie => _session.cookie;
  set cookie(String? value) {
    final sanitized = value == null ? null : sanitizeCookieString(value);
    _updateSession((it) =>
        it.copy(cookie: sanitized, sapisid: _resolveSapisidValue(sanitized)));
  }

  bool get useLoginForBrowse => _session.useLoginForBrowse;
  set useLoginForBrowse(bool value) =>
      _updateSession((it) => it.copy(useLoginForBrowse: value));

  bool get regionOverrideActive => _session.regionOverrideActive;
  set regionOverrideActive(bool value) =>
      _updateSession((it) => it.copy(regionOverrideActive: value));

  InnerTube createIsolatedSession(bool includeAccount) {
    final current = sessionSnapshot();
    final isolated = InnerTube(httpClient, retryDelay, logger);
    isolated
      ..locale = current.locale
      ..regionOverrideActive = current.regionOverrideActive
      ..replaceSession(
        cookie: includeAccount ? current.cookie : null,
        visitorData: current.visitorData,
        dataSyncId: includeAccount ? current.dataSyncId : null,
        authUser: includeAccount ? current.authUser : '0',
        useLoginForBrowse: current.useLoginForBrowse && includeAccount,
        delegatedSessionId: includeAccount ? current.delegatedSessionId : null,
      );
    return isolated;
  }

  /// Cancels library-owned visitor-data work and session-bound requests.
  /// The caller retains ownership of [httpClient].
  void close() {
    _closed = true;
    unawaited(_visitorDataScope.cancel());
    final requests = List.of(_sessionBoundRequests);
    _sessionBoundRequests.clear();
    for (final request in requests) {
      request.token.cancel();
    }
    _visitorDataFlight = null;
  }

  void _updateSession(SessionSnapshot Function(SessionSnapshot) transform) {
    final current = _session;
    final updated = transform(current);
    if (updated == current) return;
    _publishSession(current, updated);
  }

  SessionSnapshot sessionSnapshot() => _session;

  SessionSnapshot? sessionSnapshotWithVisitorData(
    SessionSnapshot expected,
    String visitorData,
  ) {
    final current = _session;
    return (current.visitorData == visitorData &&
            _sessionIsCompatible(expected, current))
        ? current
        : null;
  }

  bool clearSessionIfMatches(SessionSnapshot expected) => _publishSession(
        expected,
        expected.copy(
          visitorData: null,
          dataSyncId: null,
          delegatedSessionId: null,
          authUser: '0',
          cookie: null,
          sapisid: null,
          useLoginForBrowse: false,
        ),
      );

  bool _publishSession(SessionSnapshot expected, SessionSnapshot updated) {
    final current = _session;
    if (updated == expected) return current == expected;
    // Callers pass value copies, so match by equality.
    if (current != expected) return false;
    final versioned = updated.copy(generation: expected.generation + 1);
    _session = versioned;
    if (_sessionFlow.value.generation < versioned.generation) {
      _sessionFlow.value = versioned;
    }
    _cancelStaleSessionRequests(versioned);
    return true;
  }

  bool _sessionIsCompatible(SessionSnapshot expected, SessionSnapshot current) =>
      expected.generation == current.generation ||
      (expected.visitorData == null &&
          current.visitorData != null &&
          current.generation == expected.generation + 1 &&
          expected
                  .copy(
                      visitorData: current.visitorData,
                      generation: current.generation) ==
              current);

  void _cancelStaleSessionRequests(SessionSnapshot current) {
    final stale = _sessionBoundRequests
        .where((request) =>
            request.session.generation <= current.generation &&
            !_sessionIsCompatible(request.session, current))
        .toList();
    _sessionBoundRequests.removeWhere(stale.contains);
    for (final request in stale) {
      request.token.cancel();
    }
  }

  Future<T> _withSessionBoundRequest<T>(
    SessionSnapshot requestSession,
    Future<T> Function() block,
  ) async {
    if (!_sessionIsCompatible(requestSession, _session)) {
      throw ZoozyCancellationException('InnerTube session changed');
    }
    final request = _SessionBoundRequest(requestSession);
    _sessionBoundRequests.add(request);
    try {
      if (!_sessionIsCompatible(requestSession, _session)) {
        throw ZoozyCancellationException('InnerTube session changed');
      }
      final result = await block();
      request.token.ensureActive();
      if (!_sessionIsCompatible(requestSession, _session)) {
        throw ZoozyCancellationException('InnerTube session changed');
      }
      return result;
    } finally {
      _sessionBoundRequests.remove(request);
    }
  }

  void replaceSession({
    String? cookie,
    String? visitorData,
    String? dataSyncId,
    required String authUser,
    required bool useLoginForBrowse,
    String? delegatedSessionId,
  }) {
    final sanitizedCookie = cookie == null ? null : sanitizeCookieString(cookie);
    _updateSession((current) => current.copy(
          visitorData: sanitizeVisitorData(visitorData),
          dataSyncId: dataSyncId,
          delegatedSessionId:
              (delegatedSessionId == null || delegatedatedSessionIdBlank(delegatedSessionId))
                  ? null
                  : delegatedSessionId,
          authUser: _sanitizeAuthUser(authUser),
          cookie: sanitizedCookie,
          sapisid: _resolveSapisidValue(sanitizedCookie),
          useLoginForBrowse: useLoginForBrowse,
        ));
  }

  static bool delegatedatedSessionIdBlank(String value) =>
      value.trim().isEmpty;

  String _sanitizeAuthUser(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    return digits.isEmpty ? '0' : digits;
  }

  String? _resolveSapisidValue(String? cookie) {
    final cookieMap = cookie == null ? <String, String>{} : parseCookieString(cookie);
    for (final key in ['SAPISID', '__Secure-3PAPISID', '__Secure-1PAPISID']) {
      final value = cookieMap[key];
      if (value != null && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  String? _sapisidAuthHeader(String origin, String? sapisid) {
    if (sapisid == null) return null;
    final currentTime = epochMillis() ~/ 1000;
    final sapisidHash = sha1('$currentTime $sapisid $origin');
    return 'SAPISIDHASH ${currentTime}_$sapisidHash';
  }

  /// SAPISID present so SAPISIDHASH auth can be sent for
  /// [YouTubeClient.loginSupported] clients.
  bool hasSapCookieAuth() => hasSapCookieAuthFor(_session);

  bool hasSapCookieAuthFor(SessionSnapshot session) =>
      (session.cookie?.trim().isNotEmpty ?? false) &&
      (session.sapisid?.trim().isNotEmpty ?? false);

  // Cookies alone attribute requests to the personal account; the web client
  // names a brand-account page this way.
  void _appendDelegatedSession(Map<String, String> headers, SessionSnapshot session) {
    session.delegatedSessionId?.let((it) => headers['X-Goog-PageId'] = it);
  }

  void _uploadAuthHeaders(Map<String, String> headers, SessionSnapshot session) {
    headers['User-Agent'] = YouTubeClient.WEB_REMIX.userAgent;
    headers['X-Goog-Api-Format-Version'] = '1';
    headers['X-YouTube-Client-Name'] = YouTubeClient.WEB_REMIX.clientId;
    headers['X-YouTube-Client-Version'] = YouTubeClient.WEB_REMIX.clientVersion;
    headers['Origin'] = _originMusic;
    headers['X-Origin'] = _originMusic;
    headers['Referer'] = _refererMusic;
    headers['X-Goog-AuthUser'] = session.authUser;
    headers['Accept-Language'] = session.locale.acceptLanguageHeader();
    session.visitorData?.let((it) => headers['X-Goog-Visitor-Id'] = it);
    headers['Cookie'] = _effectivePrefCookie(session.cookie, session.locale.hl, session.locale.gl);
    _sapisidAuthHeader(_originMusic, session.sapisid)
        ?.let((it) => headers['Authorization'] = it);
  }

  /// Applies the shared InnerTube request headers, URL base and user agent.
  /// Port of the `ytClient` builder extension.
  void _ytClient(
    _RequestSpec spec,
    YouTubeClient client,
    SessionSnapshot session, {
    bool setLogin = false,
    String? visitorData,
    bool includeAccountCookies = true,
  }) {
    visitorData ??= session.visitorData;
    final endpointPath = _endpointPath(spec.endpoint);
    final (apiBase, origin, referer) = switch (endpointPath) {
      'player' when client.useMusicPlayerEndpoint => (
          _apiBaseMusic,
          _originMusic,
          _refererMusic
        ),
      _ when client.clientName == 'WEB_REMIX' => (_apiBaseMusic, _originMusic, _refererMusic),
      _ when client.clientName == 'WEB_CREATOR' => (_apiBaseStudio, _originStudio, _refererStudio),
      _ when client.clientName == 'MWEB' => (_apiBaseMweb, _originMweb, _refererMweb),
      _ => (_apiBaseWww, _originWww, _refererWww),
    };
    final requestReferer = client.isEmbedded ? 'https://www.reddit.com/' : referer;

    spec.headers['Content-Type'] = 'application/json';
    spec.headers['X-Goog-Api-Format-Version'] = '1';
    spec.headers['X-YouTube-Client-Name'] = client.clientId;
    spec.headers['X-YouTube-Client-Version'] = client.clientVersion;
    spec.headers['Origin'] = origin;
    spec.headers['X-Origin'] = origin;
    spec.headers['Referer'] = requestReferer;
    spec.headers['Accept-Language'] = session.locale.acceptLanguageHeader();
    visitorData?.let((it) => spec.headers['X-Goog-Visitor-Id'] = it);
    if (client.loginSupported && includeAccountCookies) {
      final effectiveCookie =
          _effectivePrefCookie(session.cookie, session.locale.hl, session.locale.gl);
      spec.headers['Cookie'] = effectiveCookie;
    }
    if (setLogin &&
        client.loginSupported &&
        (session.cookie?.trim().isNotEmpty ?? false)) {
      spec.headers['X-Goog-AuthUser'] = session.authUser;
      _appendDelegatedSession(spec.headers, session);
      final sapisid = session.sapisid;
      if (sapisid != null && sapisid.trim().isNotEmpty) {
        _sapisidAuthHeader(origin, sapisid)?.let((it) => spec.headers['Authorization'] = it);
      }
    }
    spec.apiBase = apiBase;
    spec.headers['User-Agent'] = client.userAgent;
  }

  static String _endpointPath(String endpoint) {
    if (endpoint.startsWith('http')) {
      return Uri.parse(endpoint).path.replaceFirst(RegExp(r'^/'), '');
    }
    return endpoint;
  }

  Future<T> _withNoRedirects<T>(Future<T> Function(ZoozyHttpClient) block) =>
      block(_noRedirectClient);

  /// [keepErrorBody] = false skips downloading non-2xx bodies; use it only
  /// where callers never read them.
  Future<ZoozyHttpResponse> _postBounded(
    ZoozyHttpClient client,
    _RequestSpec spec, {
    int maxBytes = _maxApiResponseBytes,
    bool keepErrorBody = true,
  }) =>
      _executeBounded(client, spec, maxBytes, keepErrorBody);

  Future<ZoozyHttpResponse> _getBounded(
    ZoozyHttpClient client,
    _RequestSpec spec, {
    int maxBytes = _maxApiResponseBytes,
    bool keepErrorBody = true,
  }) =>
      _executeBounded(client, spec..method = 'GET', maxBytes, keepErrorBody);

  Future<ZoozyHttpResponse> _executeBounded(
    ZoozyHttpClient client,
    _RequestSpec spec,
    int maxBytes,
    bool keepErrorBody,
  ) async {
    final streaming = await client.openStream(spec.build());
    try {
      if (!keepErrorBody && !(streaming.statusCode >= 200 && streaming.statusCode < 300)) {
        // Status and Retry-After stay available; a slow error body no longer
        // delays fallback.
        return ZoozyHttpResponse(streaming.statusCode, streaming.headers, const []);
      }
      final declared = int.tryParse(streaming.header('content-length') ?? '');
      if ((declared ?? 0) > maxBytes) {
        throw ResponseTooLargeException(maxBytes);
      }
      final bytes = await channelAsBytesLimited(streaming.channel, maxBytes + 1);
      if (bytes.length > maxBytes) {
        throw ResponseTooLargeException(maxBytes);
      }
      return ZoozyHttpResponse(streaming.statusCode, streaming.headers, bytes);
    } finally {
      await streaming.channel.cancel(null);
    }
  }

  int? _serverEpochSeconds(ZoozyStreamingResponse response) {
    final date = response.header('date');
    if (date == null) return null;
    final parsed = _parseHttpDate(date);
    return parsed == null ? null : parsed ~/ 1000;
  }

  int? _retryAfterMillisHeaders(Map<String, String> headers, int statusCode) {
    if (statusCode != 429 && statusCode != 503) return null;
    final value = headers['retry-after']?.trim();
    if (value == null || value.isEmpty) return null;
    if (RegExp(r'^[0-9]+$').hasMatch(value)) {
      // Keep an excessive delay above the retry limit without overflowing
      // when converting seconds.
      final seconds = int.tryParse(value);
      if (seconds == null) return _maxRetryAfterMs + 1;
      final capped = seconds > (_maxRetryAfterMs ~/ 1000 + 1)
          ? _maxRetryAfterMs ~/ 1000 + 1
          : seconds;
      return capped * 1000;
    }
    final date = _parseHttpDate(value);
    if (date == null) return null;
    final delta = date - epochMillis();
    return delta < 0 ? 0 : delta;
  }

  Future<T> _executeStreamingRequest<T>(
    String operation, {
    bool retryTransientFailures = true,
    bool requireSuccess = true,
    int maxAttempts = 3,
    int initialDelay = 500,
    double factor = 2.0,
    required Future<ZoozyHttpRequest> Function() prepare,
    required Future<T> Function(ZoozyStreamingResponse) onResponse,
  }) async {
    var currentDelay = initialDelay;
    var attempt = 0;
    while (true) {
      try {
        int? retryAfterMs;
        var shouldRetry = false;
        final request = await prepare();
        final streaming = await httpClient.openStream(request);
        final statusCode = streaming.statusCode;
        final responseRetryAfterMs = _retryAfterMillisHeaders(streaming.headers, statusCode);
        retryAfterMs = responseRetryAfterMs;
        final retryableStatus = _transientStatusCodes.contains(statusCode) &&
            (statusCode != 429 || responseRetryAfterMs != null) &&
            (responseRetryAfterMs == null || responseRetryAfterMs <= _maxRetryAfterMs);
        if (!retryTransientFailures || !retryableStatus || attempt + 1 >= maxAttempts) {
          if (attempt > 0 && statusCode >= 200 && statusCode < 300) {
            logW(logger, _tag, '$operation succeeded on retry ${attempt + 1}/$maxAttempts');
          }
          if (requireSuccess && !(statusCode >= 200 && statusCode < 300)) {
            await streaming.channel.cancel(null);
            throw InnerTubeHttpException(operation, statusCode);
          }
          return await onResponse(streaming);
        }
        await streaming.channel.cancel(null);
        shouldRetry = true;
        attempt++;
        logW(
            logger,
            _tag,
            '$operation returned HTTP $statusCode on attempt $attempt/$maxAttempts, '
            'retrying in ${retryAfterMs ?? currentDelay}ms');
        await retryDelay(Duration(milliseconds: (retryAfterMs ?? currentDelay)));
        currentDelay = (currentDelay * factor).toInt();
      } on ZoozyCancellationException {
        rethrow;
      } on InnerTubeHttpException {
        rethrow;
      } catch (e) {
        attempt++;
        if (!retryTransientFailures ||
            (e is! ZoozyIOException && e is! ZoozyRequestTimeoutException) ||
            attempt >= maxAttempts) {
          logW(logger, _tag, '$operation failed after $attempt attempts (${_logType(e)})');
          throw e;
        }
        logW(
            logger,
            _tag,
            '$operation failed on attempt $attempt/$maxAttempts (${_logType(e)}), '
            'retrying in ${currentDelay}ms');
        await retryDelay(Duration(milliseconds: currentDelay));
        currentDelay = (currentDelay * factor).toInt();
      }
    }
    throw StateError('unreachable');
  }

  Future<ZoozyHttpResponse> _executeRequest(
    String operation, {
    SessionSnapshot? requestSession,
    bool retryTransientFailures = true,
    bool requireSuccess = true,
    int maxAttempts = 3,
    int initialDelay = 500,
    double factor = 2.0,
    required Future<ZoozyHttpResponse> Function() block,
  }) async {
    if (requestSession != null) {
      return _withSessionBoundRequest(requestSession, () {
        return _executeRequest(
          operation,
          retryTransientFailures: retryTransientFailures,
          requireSuccess: requireSuccess,
          maxAttempts: maxAttempts,
          initialDelay: initialDelay,
          factor: factor,
          block: block,
        );
      });
    }
    var currentDelay = initialDelay;
    var attempt = 0;
    while (true) {
      try {
        final response = await block();
        final retryAfterMs =
            _retryAfterMillisHeaders(response.headers, response.statusCode);
        final retryableStatus =
            _transientStatusCodes.contains(response.statusCode) &&
                (response.statusCode != 429 || retryAfterMs != null) &&
                (retryAfterMs == null || retryAfterMs <= _maxRetryAfterMs);
        if (!retryTransientFailures || !retryableStatus || attempt + 1 >= maxAttempts) {
          if (attempt > 0 && response.statusCode >= 200 && response.statusCode < 300) {
            logW(logger, _tag, '$operation succeeded on retry ${attempt + 1}/$maxAttempts');
          }
          if (requireSuccess && !(response.statusCode >= 200 && response.statusCode < 300)) {
            throw InnerTubeHttpException(operation, response.statusCode);
          }
          return response;
        }
        attempt++;
        logW(
            logger,
            _tag,
            '$operation returned HTTP ${response.statusCode} on attempt '
            '$attempt/$maxAttempts, retrying in ${retryAfterMs ?? currentDelay}ms');
        await retryDelay(Duration(milliseconds: (retryAfterMs ?? currentDelay)));
        currentDelay = (currentDelay * factor).toInt();
      } on ZoozyCancellationException {
        rethrow;
      } on InnerTubeHttpException {
        rethrow;
      } catch (e) {
        attempt++;
        if (!retryTransientFailures ||
            (e is! ZoozyIOException && e is! ZoozyRequestTimeoutException) ||
            attempt >= maxAttempts) {
          logW(logger, _tag, '$operation failed after $attempt attempts (${_logType(e)})');
          throw e;
        }
        logW(
            logger,
            _tag,
            '$operation failed on attempt $attempt/$maxAttempts (${_logType(e)}), '
            'retrying in ${currentDelay}ms');
        await retryDelay(Duration(milliseconds: currentDelay));
        currentDelay = (currentDelay * factor).toInt();
      }
    }
  }

  Future<ZoozyHttpResponse> _executeMutation(
    String operation,
    SessionSnapshot requestSession,
    Future<ZoozyHttpResponse> Function(SessionSnapshot) block,
  ) =>
      _withSessionBoundRequest(
        requestSession,
        () => _executeRequest(
          operation: operation,
          retryTransientFailures: false,
          requireSuccess: false,
          block: () => block(requestSession),
        ),
      );

  /// [setLogin] explicitly opts this call into account auth, independently of
  /// the default browse preference.
  Future<ZoozyHttpResponse> browse(
    YouTubeClient client, {
    String? browseId,
    String? params,
    String? continuation,
    bool setLogin = false,
  }) =>
      browseWithVisitorData(client,
          browseId: browseId,
          params: params,
          continuation: continuation,
          setLogin: setLogin,
          requestVisitorData: null);

  /// Uses [requestVisitorData] for this request even during a region
  /// override, without updating the session. Null keeps the existing
  /// session visitor policy.
  Future<ZoozyHttpResponse> browseWithVisitorData(
    YouTubeClient client, {
    String? browseId,
    String? params,
    String? continuation,
    bool setLogin = false,
    String? requestVisitorData,
  }) {
    final requestSession = sessionSnapshot();
    final setLoginForRequest = setLogin || requestSession.useLoginForBrowse;
    final visitorDataForRequest = requestVisitorData != null
        ? sanitizeVisitorData(requestVisitorData)
        : (requestSession.regionOverrideActive ? null : requestSession.visitorData);
    final spec = _RequestSpec('browse');
    return _executeRequest(
      operation: 'browse',
      requestSession:
          setLoginForRequest && client.loginSupported ? requestSession : null,
      block: () async {
        _ytClient(spec, client, requestSession,
            setLogin: setLoginForRequest,
            visitorData: visitorDataForRequest,
            includeAccountCookies: setLoginForRequest);
        spec.body = jsonEncode(BrowseBody(
          context: client.toContext(
            requestSession.locale,
            visitorDataForRequest,
            setLoginForRequest ? requestSession.dataSyncId : null,
          ),
          browseId: browseId,
          params: params,
          continuation: continuation,
        ).toJson());
        return _postBounded(_postClient(client, requestSession,
            includeAccountCookies: setLoginForRequest), spec,
            keepErrorBody: false);
      },
    );
  }

  /// Posts to an endpoint that has no typed body. [account] signs the request
  /// with the current login and binds it to that session; without a login it
  /// fails the way YouTube would, with a 401. Set [retry] to false for
  /// mutations.
  Future<ZoozyHttpResponse> postEndpoint(
    String endpoint,
    YouTubeClient client, {
    bool account = false,
    bool retry = true,
    String? fieldMask,
    bool closeConnection = false,
    required Map<String, Object?> body,
  }) async {
    final requestSession = sessionSnapshot();
    if (account && !hasSapCookieAuthFor(requestSession)) {
      throw InnerTubeHttpException(endpoint, 401);
    }
    final context = client.toContext(requestSession.locale, requestSession.visitorData,
        account ? requestSession.dataSyncId : null);
    final payload = <String, Object?>{'context': context.toJson(), ...body};

    Future<ZoozyHttpResponse> request(String? mask) {
      final spec = _RequestSpec(endpoint);
      return _executeRequest(
        operation: endpoint,
        requestSession: account ? requestSession : null,
        retryTransientFailures: retry,
        block: () async {
          _ytClient(spec, client, requestSession,
              setLogin: account, includeAccountCookies: account);
          mask?.let((it) => spec.headers[_fieldMaskHeader] = it);
          if (closeConnection && canCloseConnections) {
            spec.headers['Connection'] = 'close';
          }
          spec.body = jsonEncode(payload);
          return _postBounded(_postClient(client, requestSession,
              includeAccountCookies: account), spec,
              keepErrorBody: false);
        },
      );
    }

    final mask = (fieldMask != null && fieldMask != _rejectedFieldMask) ? fieldMask : null;
    if (mask == null) return request(null);
    try {
      return await request(mask);
    } on InnerTubeHttpException catch (error) {
      if (error.statusCode != 400) rethrow;
      final result = await request(null);
      _rejectedFieldMask = mask;
      logW(logger, _tag, '$endpoint field mask rejected, disabled for this instance');
      return result;
    }
  }

  /// Returns the video ID YouTube Music now serves for [videoId], or null when
  /// it is unchanged or unknown. Re-released catalogue tracks keep their old
  /// ID, which every player client reports as unavailable.
  Future<String?> currentMusicVideoId(String videoId) async {
    if (!_videoId.hasMatch(videoId)) return null;
    final requestSession = sessionSnapshot();
    final body = await _executeStreamingRequest(
      operation: 'resolve_url',
      retryTransientFailures: false,
      prepare: () async {
        final spec = _RequestSpec('navigation/resolve_url');
        _ytClient(spec, YouTubeClient.WEB_REMIX, requestSession,
            includeAccountCookies: false);
        spec.body = jsonEncode(ResolveUrlBody(
          context: YouTubeClient.WEB_REMIX.toContext(
              requestSession.locale, requestSession.visitorData, null),
          url: 'https://music.youtube.com/watch?v=$videoId',
        ).toJson());
        return spec.build();
      },
      onResponse: (response) =>
          bodyAsTextLimited(response, _maxResolveUrlResponseBytes),
    );
    String? resolved;
    try {
      final decoded = jsonDecode(body);
      resolved = jstr(at(decoded, ['endpoint', 'watchEndpoint', 'videoId']));
    } catch (_) {
      resolved = null;
    }
    return (resolved != null && resolved != videoId && _videoId.hasMatch(resolved))
        ? resolved
        : null;
  }

  Future<ZoozyHttpResponse> player(
    YouTubeClient client,
    String videoId, {
    String? playlistId,
    int? signatureTimestamp,
    String? poToken,
    String? requestVisitorData,
    String? encryptedHostFlags,
  }) =>
      playerWithSessionBound(
        client,
        videoId,
        playlistId,
        signatureTimestamp,
        poToken,
        requestVisitorData,
        sessionSnapshot(),
        encryptedHostFlags,
      );

  YouTubeClient _withLanguage(YouTubeClient client, String language) =>
      client.userAgent.contains('{language}')
          ? client.copy(
              userAgent: client.userAgent.replaceAll('{language}', language))
          : client;

  PlayerBody _buildPlayerBody(
    YouTubeClient client,
    Context context,
    String videoId,
    int? signatureTimestamp, {
    String? playlistId,
    String? poToken,
    String? encryptedHostFlags,
    PlayerBodyThirdParty? thirdParty,
  }) =>
      PlayerBody(
        context: context,
        videoId: videoId,
        playlistId: playlistId,
        playbackContext: (client.useSignatureTimestamp || client.isEmbedded)
            ? PlayerBodyPlaybackContext(
                PlayerBodyPlaybackContentContext(
                  html5Preference:
                      client.useMusicPlayerEndpoint ? null : 'HTML5_PREF_WANTS',
                  signatureTimestamp: client.useSignatureTimestamp ? signatureTimestamp : null,
                  encryptedHostFlags: client.isEmbedded ? encryptedHostFlags : null,
                ),
              )
            : null,
        thirdParty: thirdParty,
        serviceIntegrityDimensions:
            poToken == null ? null : PlayerBodyServiceIntegrityDimensions(poToken),
        contentCheckOk: true,
        racyCheckOk: true,
        videoCheckOk: client.useMusicPlayerEndpoint ? null : true,
      );

  Future<ZoozyHttpResponse> playerWithSession(
    YouTubeClient client,
    String videoId,
    String? playlistId,
    int? signatureTimestamp,
    String? poToken,
    String? requestVisitorData,
    SessionSnapshot requestSession, {
    String? encryptedHostFlags,
    bool retryTransientFailures = true,
  }) =>
      _executeRequest(
        operation: 'player:${client.clientName}',
        retryTransientFailures: retryTransientFailures,
        block: () async {
          final result = await _timedPlayerRequest(client, () async {
            final spec = _RequestSpec('player');
            _playerRequest(spec, client, videoId, playlistId, signatureTimestamp,
                poToken, requestVisitorData, requestSession, encryptedHostFlags);
            return _postBounded(_postClient(client, requestSession), spec,
                keepErrorBody: false);
          });
          return result;
        },
      );

  /// Extraction-only player request: no transient retries, status checked
  /// before the body is read, and the bounded body is decoded once instead of
  /// being saved into a replayable response first.
  Future<String> playerTextWithSessionBound(
    YouTubeClient client,
    String videoId,
    int? signatureTimestamp,
    String? poToken,
    SessionSnapshot requestSession,
    String? encryptedHostFlags,
    int maxBytes, {
    bool closeConnection = false,
    void Function(int epochSeconds)? onServerTime,
  }) =>
      _withSessionBoundRequest(requestSession, () async {
        final result = await _timedPlayerRequest(client, () async {
          final masked = _playerFieldMaskEnabled;
          try {
            return await _extractionPlayerText(
              client,
              videoId,
              signatureTimestamp,
              poToken,
              requestSession,
              encryptedHostFlags,
              maxBytes,
              masked,
              closeConnection,
              onServerTime,
            );
          } on InnerTubeHttpException catch (e) {
            if (!masked || e.statusCode != 400) rethrow;
            // A schema change could invalidate the mask; never let that break
            // playback.
            final text = await _extractionPlayerText(
              client,
              videoId,
              signatureTimestamp,
              poToken,
              requestSession,
              encryptedHostFlags,
              maxBytes,
              false,
              closeConnection,
              onServerTime,
            );
            _playerFieldMaskEnabled = false;
            logW(logger, _tag, 'player field mask rejected, disabled for this instance');
            return text;
          }
        });
        return result;
      });

  Future<String> _extractionPlayerText(
    YouTubeClient client,
    String videoId,
    int? signatureTimestamp,
    String? poToken,
    SessionSnapshot requestSession,
    String? encryptedHostFlags,
    int maxBytes,
    bool fieldMask,
    bool closeConnection,
    void Function(int epochSeconds)? onServerTime,
  ) async {
    final spec = _RequestSpec('player');
    _playerRequest(spec, client, videoId, null, signatureTimestamp, poToken, null,
        requestSession, encryptedHostFlags);
    // Asks the server for only what PlayerResponse decodes: about half the
    // bytes to transfer and parse.
    if (fieldMask) {
      final mask = client.clientName == 'TVHTML5'
          ? _playerResponseTvFieldMask
          : _playerResponseFieldMask;
      spec.headers[_fieldMaskHeader] = mask;
    }
    if (closeConnection && canCloseConnections) {
      spec.headers['Connection'] = 'close';
    }
    final streaming = await _postClient(client, requestSession).openStream(spec.build());
    if (!(streaming.statusCode >= 200 && streaming.statusCode < 300)) {
      await streaming.channel.cancel(null);
      throw InnerTubeHttpException('player:${client.clientName}', streaming.statusCode);
    }
    _serverEpochSeconds(streaming)?.let((it) => onServerTime?.call(it));
    return bodyAsTextLimited(streaming, maxBytes);
  }

  Future<T> _timedPlayerRequest<T>(
    YouTubeClient client,
    Future<T> Function() block,
  ) async {
    final startTime = epochMillis();
    final result = await block();
    final elapsed = epochMillis() - startTime;
    logD(logger, _tag, 'player response client=${client.clientName} elapsed=${elapsed}ms');
    return result;
  }

  void _playerRequest(
    _RequestSpec spec,
    YouTubeClient client,
    String videoId,
    String? playlistId,
    int? signatureTimestamp,
    String? poToken,
    String? requestVisitorData,
    SessionSnapshot requestSession,
    String? encryptedHostFlags,
  ) {
    final visitorDataForRequest = requestVisitorData ?? requestSession.visitorData;
    final requestClient = _withLanguage(client, requestSession.locale.hl);
    logD(
        logger,
        _tag,
        'player request client=${client.clientName} version=${client.clientVersion} '
        'poToken=${poToken != null} sts=${signatureTimestamp != null} '
        'loginSupported=${client.loginSupported} loginRequired=${client.loginRequired} '
        'hasCookie=${(requestSession.cookie?.trim().isNotEmpty ?? false)} '
        'hasSapisid=${(requestSession.sapisid?.trim().isNotEmpty ?? false)} '
        'authEligible=${client.loginSupported} '
        'hasDataSync=${(requestSession.dataSyncId?.trim().isNotEmpty ?? false)}');
    _ytClient(spec, requestClient, requestSession,
        setLogin: true, visitorData: visitorDataForRequest);
    spec.body = jsonEncode(_buildPlayerBody(
      client: requestClient,
      context: requestClient.toContext(
        requestSession.locale,
        visitorDataForRequest,
        client.loginSupported ? requestSession.dataSyncId : null,
      ),
      videoId: videoId,
      signatureTimestamp: signatureTimestamp,
      playlistId: playlistId,
      poToken: poToken,
      encryptedHostFlags: encryptedHostFlags,
      thirdParty: client.isEmbedded
          ? PlayerBodyThirdParty('https://www.youtube.com/embed/$videoId')
          : null,
    ).toJson());
    spec.headers['User-Agent'] = requestClient.userAgent;
  }

  /// The HTTP status YouTube answers for a single media byte at [offset], or
  /// null without an answer.
  Future<int?> mediaByteStatus(String url, int offset) async {
    try {
      final mediaUrl = _validatedMediaUrl(url);
      return await _withNoRedirects((directClient) async {
        final streaming = await directClient.openStream(ZoozyHttpRequest(
          method: 'GET',
          url: mediaUrl,
          headers: {
            'Accept-Encoding': 'identity',
            'Range': 'bytes=$offset-$offset',
          },
        ));
        try {
          // Reading the byte keeps the connection open for the media requests
          // that follow.
          if (streaming.statusCode == 206) {
            await bodyAsTextLimited(streaming, _maxMediaProbeBytes);
          } else {
            await streaming.channel.cancel(null);
          }
          return streaming.statusCode;
        } finally {
          await streaming.channel.cancel(null);
        }
      });
    } on ZoozyCancellationException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<int?> mediaContentLength(String url, Map<String, String> requestHeaders) async {
    try {
      final mediaUrl = _validatedMediaUrl(url);
      return await _withNoRedirects((directClient) async {
        final headers = <String, String>{'Accept-Encoding': 'identity'};
        requestHeaders.forEach((name, value) {
          if (_mediaRequestHeaders.contains(name.toLowerCase())) {
            headers[name] = value;
          }
        });
        final streaming = await directClient.openStream(ZoozyHttpRequest(
          method: 'HEAD',
          url: mediaUrl,
          headers: headers,
        ));
        await streaming.channel.cancel(null);
        final contentLength =
            int.tryParse(streaming.header('content-length') ?? '');
        if (streaming.statusCode >= 200 && streaming.statusCode < 300 &&
            contentLength != null &&
            contentLength > 0) {
          return contentLength;
        }
        return null;
      });
    } on ZoozyCancellationException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<ZoozyHttpResponse> playerWithSessionBound(
    YouTubeClient client,
    String videoId,
    String? playlistId,
    int? signatureTimestamp,
    String? poToken,
    String? requestVisitorData,
    SessionSnapshot requestSession, [
    String? encryptedHostFlags,
    bool retryTransientFailures = true,
  ]) =>
      _withSessionBoundRequest(
        requestSession,
        () => playerWithSession(
          client,
          videoId,
          playlistId,
          signatureTimestamp,
          poToken,
          requestVisitorData,
          requestSession,
          encryptedHostFlags: encryptedHostFlags,
          retryTransientFailures: retryTransientFailures,
        ),
      );

  /// Sends one bearer-only TV player request. The returned body is bounded
  /// and the request never follows redirects or retries, so the bearer cannot
  /// be propagated to another endpoint.
  Future<String?> playerWithTvBearerSessionBound(
    YouTubeClient client,
    String videoId,
    int? signatureTimestamp,
    SessionSnapshot requestSession,
    String bearerToken, {
    void Function(int epochSeconds)? onServerTime,
  }) =>
      _withSessionBoundRequest(requestSession, () async {
        if (bearerToken.length < 1 ||
            bearerToken.length > 4096 ||
            !bearerToken.runes.every((c) => c >= 0x21 && c <= 0x7e)) {
          throw ArgumentError('TV bearer credential is not header-safe');
        }
        final requestClient = _withLanguage(client, requestSession.locale.hl);
        final body = _buildPlayerBody(
          client: requestClient,
          context: requestClient.toContext(
              requestSession.locale, requestSession.visitorData, null),
          videoId: videoId,
          signatureTimestamp: signatureTimestamp,
        );
        final headers = <String, String>{
          'Content-Type': 'application/json',
          'X-Goog-Api-Format-Version': '1',
          'X-YouTube-Client-Name': requestClient.clientId,
          'X-YouTube-Client-Version': requestClient.clientVersion,
          'Origin': _originWww,
          'X-Origin': _originWww,
          'Referer': _refererWww,
          'Accept-Language': requestSession.locale.acceptLanguageHeader(),
          'Authorization': 'Bearer $bearerToken',
        };
        if (requestSession.visitorData != null &&
            requestSession.visitorData!.trim().isNotEmpty) {
          headers['X-Goog-Visitor-Id'] = requestSession.visitorData!;
        }
        final streaming = await _noRedirectClient.openStream(ZoozyHttpRequest(
          method: 'POST',
          url: Uri.parse('$_tvBearerPlayerEndpoint?prettyPrint=false'),
          headers: headers,
          body: jsonEncode(body.toJson()),
          timeout: const Duration(milliseconds: _tvBearerTimeoutMs),
        ));
        if (!(streaming.statusCode >= 200 && streaming.statusCode < 300)) {
          await streaming.channel.cancel(null);
          return null;
        }
        _serverEpochSeconds(streaming)?.let((it) => onServerTime?.call(it));
        return bodyAsTextLimited(streaming, _maxTvBearerResponseBytes);
      });

  Future<ZoozyHttpResponse> next(
    YouTubeClient client, {
    String? videoId,
    String? playlistId,
    String? playlistSetVideoId,
    int? index,
    String? params,
    String? continuation,
  }) =>
      nextWithVisitorData(client,
          videoId: videoId,
          playlistId: playlistId,
          playlistSetVideoId: playlistSetVideoId,
          index: index,
          params: params,
          continuation: continuation,
          requestVisitorData: null);

  Future<ZoozyHttpResponse> nextWithVisitorData(
    YouTubeClient client, {
    String? videoId,
    String? playlistId,
    String? playlistSetVideoId,
    int? index,
    String? params,
    String? continuation,
    String? requestVisitorData,
    bool setLogin = false,
  }) {
    final requestSession = sessionSnapshot();
    final setLoginForRequest = setLogin || requestSession.useLoginForBrowse;
    final visitorDataForRequest = requestVisitorData != null
        ? sanitizeVisitorData(requestVisitorData)
        : requestSession.visitorData;
    final spec = _RequestSpec('next');
    return _executeRequest(
      operation: 'next',
      requestSession:
          setLoginForRequest && client.loginSupported ? requestSession : null,
      block: () async {
        _ytClient(spec, client, requestSession,
            setLogin: setLoginForRequest,
            visitorData: visitorDataForRequest,
            includeAccountCookies: setLoginForRequest);
        spec.body = jsonEncode(NextBody(
          context: client.toContext(
            requestSession.locale,
            visitorDataForRequest,
            setLoginForRequest ? requestSession.dataSyncId : null,
          ),
          videoId: videoId,
          playlistId: playlistId,
          playlistSetVideoId: playlistSetVideoId,
          index: index,
          params: params,
          continuation: continuation,
          contentCheckOk: true,
          racyCheckOk: true,
        ).toJson());
        return _postBounded(_postClient(client, requestSession,
            includeAccountCookies: setLoginForRequest), spec,
            keepErrorBody: false);
      },
    );
  }

  Future<ZoozyHttpResponse> registerPlayback(
    YouTubeClient client,
    String url,
    String cpn, {
    String? playlistId,
    String? currentMediaTime,
    bool? final_,
    int? format,
  }) =>
      registerPlaybackWithSession(
        client: client,
        url: url,
        cpn: cpn,
        playlistId: playlistId,
        requestSession: sessionSnapshot(),
        currentMediaTime: currentMediaTime,
        final_: final_,
        format: format,
      );

  Future<ZoozyHttpResponse> registerPlaybackWithSession({
    required YouTubeClient client,
    required String url,
    required String cpn,
    String? playlistId,
    required SessionSnapshot requestSession,
    String? currentMediaTime,
    bool? final_,
    int? format,
  }) =>
      _registerStatsWithSession(
        operation: 'registerPlayback',
        client: client,
        url: url,
        cpn: cpn,
        requestSession: requestSession,
        playlistId: playlistId,
        currentMediaTime: currentMediaTime,
        final_: final_,
        format: format,
      );

  Future<ZoozyHttpResponse> registerWatchtimeWithSession({
    required YouTubeClient client,
    required String url,
    required String cpn,
    required String startTimes,
    required String endTimes,
    required String currentMediaTime,
    required String realTime,
    required bool final_,
    int? format,
    required SessionSnapshot requestSession,
  }) =>
      _registerStatsWithSession(
        operation: 'registerWatchtime',
        client: client,
        url: url,
        cpn: cpn,
        requestSession: requestSession,
        startTimes: startTimes,
        endTimes: endTimes,
        currentMediaTime: currentMediaTime,
        realTime: realTime,
        final_: final_,
        format: format,
      );

  Future<ZoozyHttpResponse> _registerStatsWithSession({
    required String operation,
    required YouTubeClient client,
    required String url,
    required String cpn,
    required SessionSnapshot requestSession,
    String? playlistId,
    String? startTimes,
    String? endTimes,
    String? currentMediaTime,
    String? realTime,
    bool? final_,
    int? format,
  }) {
    final origin = client.clientName == 'WEB_REMIX' ? _originMusic : _originWww;
    final statsUrl = _validatedStatsUrl(url);
    final query = <String, String>{
      'prettyPrint': 'false',
      'ver': '2',
      'c': client.clientName,
      'cpn': cpn,
    };
    startTimes?.let((it) => query['st'] = it);
    endTimes?.let((it) => query['et'] = it);
    currentMediaTime?.let((it) => query['cmt'] = it);
    realTime?.let((it) => query['rt'] = it);
    final_?.let((it) => query['final'] = it ? '1' : '0');
    format?.let((it) => query['fmt'] = '$it');
    if (playlistId != null) query['list'] = playlistId;

    return _withSessionBoundRequest(requestSession, () {
      return _executeRequest(
        operation: operation,
        retryTransientFailures: false,
        requireSuccess: false,
        block: () => _withNoRedirects((directClient) {
          final spec = _RequestSpec.forUrl(statsUrl.toString())
            ..method = 'GET'
            ..query = query
            ..headers['User-Agent'] = client.userAgent
            ..headers['X-Goog-Api-Format-Version'] = '1'
            ..headers['X-YouTube-Client-Name'] = client.clientId
            ..headers['X-YouTube-Client-Version'] = client.clientVersion
            ..headers['Origin'] = origin
            ..headers['X-Origin'] = origin
            ..headers['Referer'] =
                client.clientName == 'WEB_REMIX' ? _refererMusic : _refererWww
            ..headers['Accept-Language'] = requestSession.locale.acceptLanguageHeader()
            ..headers['Cache-Control'] = 'no-cache'
            ..headers['Content-Type'] = 'application/json';
          requestSession.visitorData
              ?.let((it) => spec.headers['X-Goog-Visitor-Id'] = it);
          if (client.loginSupported) {
            requestSession.cookie?.let((cookieValue) {
              spec.headers['Cookie'] = cookieValue;
              spec.headers['X-Goog-AuthUser'] = requestSession.authUser;
              _appendDelegatedSession(spec.headers, requestSession);
              final sapisid = requestSession.sapisid;
              if (sapisid != null && sapisid.trim().isNotEmpty) {
                _sapisidAuthHeader(origin, sapisid)
                    ?.let((it) => spec.headers['Authorization'] = it);
              }
            });
          }
          return _getBounded(directClient, spec, maxBytes: _maxStatsResponseBytes);
        }),
      );
    });
  }

  Uri _validatedStatsUrl(String value) {
    final url = Uri.parse(value);
    if (url.scheme != 'https' ||
        url.port != 443 ||
        !_statsHosts.contains(url.host) ||
        !_statsPaths.contains(url.path) ||
        url.userInfo.isNotEmpty) {
      throw ArgumentError(
          'Playback statistics URL must use an approved YouTube HTTPS endpoint');
    }
    return url;
  }

  Uri _validatedMediaUrl(String value) {
    final url = Uri.parse(value);
    if (url.scheme != 'https' ||
        url.port != 443 ||
        (url.host != 'googlevideo.com' && !url.host.endsWith('.googlevideo.com')) ||
        url.path != '/videoplayback' ||
        url.userInfo.isNotEmpty) {
      throw ArgumentError(
          'Media URL must use an approved Google Video HTTPS endpoint');
    }
    return url;
  }

  Future<ZoozyHttpResponse> search(
    YouTubeClient client, {
    String? query,
    String? params,
    String? continuation,
    bool? setLogin,
  }) =>
      searchWithVisitorData(client,
          query: query,
          params: params,
          continuation: continuation,
          setLogin: setLogin,
          requestVisitorData: null);

  Future<ZoozyHttpResponse> searchWithVisitorData(
    YouTubeClient client, {
    String? query,
    String? params,
    String? continuation,
    bool? setLogin,
    String? requestVisitorData,
  }) {
    final requestSession = sessionSnapshot();
    final setLoginForRequest = setLogin ?? true;
    final visitorDataForRequest = requestVisitorData != null
        ? sanitizeVisitorData(requestVisitorData)
        : (requestSession.regionOverrideActive ? null : requestSession.visitorData);
    final spec = _RequestSpec('search');
    return _executeRequest(
      operation: 'search',
      requestSession:
          setLoginForRequest && client.loginSupported ? requestSession : null,
      block: () async {
        _ytClient(spec, client, requestSession,
            setLogin: setLoginForRequest,
            visitorData: visitorDataForRequest,
            includeAccountCookies: setLoginForRequest);
        spec.body = jsonEncode(SearchBody(
          context: client.toContext(
            requestSession.locale,
            visitorDataForRequest,
            setLoginForRequest ? requestSession.dataSyncId : null,
          ),
          query: query,
          params: params,
        ).toJson());
        if (continuation != null) {
          spec.query['continuation'] = continuation;
          spec.query['ctoken'] = continuation;
        }
        return _postBounded(_postClient(client, requestSession,
            includeAccountCookies: setLoginForRequest), spec,
            keepErrorBody: false);
      },
    );
  }

  Future<ZoozyHttpResponse> getSearchSuggestions(
    YouTubeClient client,
    String input, {
    bool setLogin = false,
  }) {
    final requestSession = sessionSnapshot();
    final spec = _RequestSpec('music/get_search_suggestions');
    return _executeRequest(
      operation: 'getSearchSuggestions',
      requestSession: setLogin && client.loginSupported ? requestSession : null,
      block: () async {
        _ytClient(spec, client, requestSession,
            setLogin: setLogin, includeAccountCookies: setLogin);
        spec.body = jsonEncode(GetSearchSuggestionsBody(
          context: client.toContext(
            requestSession.locale,
            requestSession.visitorData,
            setLogin ? requestSession.dataSyncId : null,
          ),
          input: input,
        ).toJson());
        return _postBounded(_postClient(client, requestSession,
            includeAccountCookies: setLogin), spec,
            keepErrorBody: false);
      },
    );
  }

  Future<ZoozyHttpResponse> feedback(YouTubeClient client, List<String> tokens) {
    final requestSession = sessionSnapshot();
    return _executeMutation('feedback', requestSession, (session) async {
      final spec = _RequestSpec('feedback');
      _ytClient(spec, client, session, setLogin: true);
      spec.body = jsonEncode(FeedbackBody(
        context: client.toContext(session.locale, session.visitorData, session.dataSyncId),
        feedbackTokens: tokens,
      ).toJson());
      return _postBounded(_postClient(client, session), spec);
    });
  }

  Future<ZoozyHttpResponse> getQueue(
    YouTubeClient client, {
    List<String>? videoIds,
    String? playlistId,
  }) {
    final requestSession = sessionSnapshot();
    final setLoginForRequest = requestSession.useLoginForBrowse;
    final spec = _RequestSpec('music/get_queue');
    return _executeRequest(
      operation: 'getQueue',
      requestSession:
          setLoginForRequest && client.loginSupported ? requestSession : null,
      block: () async {
        _ytClient(spec, client, requestSession,
            setLogin: setLoginForRequest,
            includeAccountCookies: setLoginForRequest);
        spec.body = jsonEncode(GetQueueBody(
          context: client.toContext(
            requestSession.locale,
            requestSession.visitorData,
            setLoginForRequest ? requestSession.dataSyncId : null,
          ),
          videoIds: videoIds,
          playlistId: playlistId,
        ).toJson());
        return _postBounded(_postClient(client, requestSession,
            includeAccountCookies: setLoginForRequest), spec,
            keepErrorBody: false);
      },
    );
  }

  Future<String> getTranscriptText(
    YouTubeClient client,
    String videoId,
    int maxBytes,
  ) async {
    final requestSession = sessionSnapshot();
    return _executeStreamingRequest(
      operation: 'getTranscript',
      prepare: () async {
        final spec = _RequestSpec(
            'https://music.youtube.com/youtubei/v1/get_transcript');
        // YouTube Music's public web-client key, not an application
        // credential.
        spec.query['key'] = _transcriptApiKey;
        spec.headers['Content-Type'] = 'application/json';
        spec.body = jsonEncode(GetTranscriptBody(
          context: client.toContext(requestSession.locale, null, null),
          params: base64Encode(
              utf8.encode('\n${String.fromCharCode(11)}$videoId')),
        ).toJson());
        return spec.build();
      },
      onResponse: (response) => bodyAsTextLimited(response, maxBytes),
    );
  }

  Future<ZoozyHttpResponse> getTranscript(
    YouTubeClient client,
    String videoId,
  ) async {
    final requestSession = sessionSnapshot();
    return _executeRequest(
      operation: 'getTranscript',
      block: () async {
        final spec = _RequestSpec(
            'https://music.youtube.com/youtubei/v1/get_transcript');
        // YouTube Music's public web-client key, not an application
        // credential.
        spec.query['key'] = _transcriptApiKey;
        spec.headers['Content-Type'] = 'application/json';
        spec.body = jsonEncode(GetTranscriptBody(
          context: client.toContext(requestSession.locale, null, null),
          params: base64Encode(
              utf8.encode('\n${String.fromCharCode(11)}$videoId')),
        ).toJson());
        return _postBounded(_anonymousClient, spec, keepErrorBody: false);
      },
    );
  }

  Future<ZoozyHttpResponse> accountMenu(YouTubeClient client) {
    final requestSession = sessionSnapshot();
    return _executeRequest(
      operation: 'accountMenu',
      requestSession: requestSession,
      requireSuccess: false,
      block: () async {
        final spec = _RequestSpec('account/account_menu');
        _ytClient(spec, client, requestSession, setLogin: true);
        spec.body = jsonEncode(AccountMenuBody(client
            .toContext(requestSession.locale, requestSession.visitorData,
                requestSession.dataSyncId)
            .toJson());
        return _postBounded(_postClient(client, requestSession), spec);
      },
    );
  }

  Future<ZoozyHttpResponse> accountsList(YouTubeClient client) {
    final requestSession = sessionSnapshot();
    return _executeRequest(
      operation: 'accountsList',
      requestSession: requestSession,
      requireSuccess: false,
      block: () async {
        final spec = _RequestSpec('account/accounts_list');
        _ytClient(spec, client, requestSession, setLogin: true);
        spec.body = jsonEncode(AccountsListBody(
          context:
              client.toContext(requestSession.locale, requestSession.visitorData, null),
          requestType: 'ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER',
          callCircumstance: 'SWITCHING_USERS_FULL',
        ).toJson());
        return _postBounded(_postClient(client, requestSession), spec);
      },
    );
  }

  Future<ZoozyHttpResponse> uploadSong(
    String fileName,
    List<int> bytes, [
    void Function(double progress)? onProgress,
  ]) =>
      uploadSongStream(fileName, bytes.length, () => Stream.value(bytes),
          onProgress: onProgress);

  /// Streams a known-length song upload without materializing the file in
  /// library memory.
  Future<ZoozyHttpResponse> uploadSongStream(
    String fileName,
    int contentLength,
    Stream<List<int>> Function() content, {
    void Function(double progress)? onProgress,
  }) async {
    if (contentLength <= 0) throw ArgumentError('Upload content must not be empty');
    if (contentLength >= _maxUploadBytes) {
      throw ArgumentError('Upload content must be smaller than 300 MiB');
    }
    final requestSession = sessionSnapshot();
    return _withSessionBoundRequest(requestSession, () async {
      final startSpec = _RequestSpec(
          'https://upload.youtube.com/upload/usermusic/http?authuser=${requestSession.authUser}');
      _uploadAuthHeaders(startSpec.headers, requestSession);
      startSpec.headers['X-Goog-Upload-Command'] = 'start';
      startSpec.headers['X-Goog-Upload-Header-Content-Length'] = '$contentLength';
      startSpec.headers['X-Goog-Upload-Protocol'] = 'resumable';
      startSpec.body = ZoozyFormBody([
        ZoozyFormPart(name: 'filename', body: fileName),
      ]);
      final startResponse = await _executeRequest(
        operation: 'uploadSong:start',
        retryTransientFailures: false,
        requireSuccess: false,
        block: () => _postBounded(
            _postClient(YouTubeClient.WEB_REMIX, requestSession), startSpec,
            maxBytes: _maxUploadStartResponseBytes),
      );
      final uploadUrl = startResponse.header('X-Goog-Upload-URL');
      await bufferedBodyAsTextLimited(startResponse, _maxUploadStartResponseBytes);
      if (!(startResponse.statusCode >= 200 && startResponse.statusCode < 300)) {
        throw StateError(
            'Upload session start failed with HTTP ${startResponse.statusCode}');
      }
      if (uploadUrl == null) throw StateError('Missing upload session URL');
      final validatedUploadUrl = _validatedUploadUrl(uploadUrl);

      final finalizeSpec = _RequestSpec.forUrl(validatedUploadUrl.toString());
      _uploadAuthHeaders(finalizeSpec.headers, requestSession);
      finalizeSpec.headers['X-Goog-Upload-Command'] = 'upload, finalize';
      finalizeSpec.headers['X-Goog-Upload-Offset'] = '0';
      finalizeSpec.timeout = const Duration(seconds: 600);
      finalizeSpec.body = content();
      finalizeSpec.onUpload = (bytesSent, requestContentLength) {
        final total = requestContentLength ?? contentLength;
        if (total > 0 && onProgress != null) {
          onProgress(bytesSent / total);
        }
      };
      return _executeRequest(
        operation: 'uploadSong:finalize',
        retryTransientFailures: false,
        requireSuccess: false,
        block: () => _postBounded(
            _postClient(YouTubeClient.WEB_REMIX, requestSession), finalizeSpec,
            maxBytes: _maxUploadStartResponseBytes),
      );
    });
  }

  Uri _validatedUploadUrl(String value) {
    final url = Uri.parse(value);
    if (url.scheme != 'https' ||
        url.port != 443 ||
        url.host != 'upload.youtube.com' ||
        (url.path != '/' && !url.path.startsWith('/upload/')) ||
        url.userInfo.isNotEmpty) {
      throw ArgumentError(
          'Upload session URL must use the approved YouTube HTTPS endpoint');
    }
    return url;
  }

  Future<void> likeVideo(
    YouTubeClient client,
    String videoId, [
    SessionSnapshot? requestSession,
  ]) =>
      _likeMutation('like/like', client, LikeBodyTarget.video(videoId),
          requestSession ?? sessionSnapshot(), 'likeVideo');

  Future<void> unlikeVideo(
    YouTubeClient client,
    String videoId, [
    SessionSnapshot? requestSession,
  ]) =>
      _likeMutation('like/removelike', client, LikeBodyTarget.video(videoId),
          requestSession ?? sessionSnapshot(), 'unlikeVideo');

  Future<void> dislikeVideo(
    YouTubeClient client,
    String videoId, [
    SessionSnapshot? requestSession,
  ]) =>
      _likeMutation('like/dislike', client, LikeBodyTarget.video(videoId),
          requestSession ?? sessionSnapshot(), 'dislikeVideo');

  Future<void> _likeMutation(
    String endpoint,
    YouTubeClient client,
    LikeBodyTarget target,
    SessionSnapshot requestSession,
    String operation,
  ) =>
      _executeMutation(operation, requestSession, (session) async {
        final spec = _RequestSpec(endpoint);
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(LikeBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          target,
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> performCommentAction(
    YouTubeClient client,
    String action, [
    SessionSnapshot? requestSession,
  ]) =>
      _executeMutation('performCommentAction',
          requestSession ?? sessionSnapshot(), (session) async {
        final spec = _RequestSpec('comment/perform_comment_action');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(PerformCommentActionBody(
          context:
              client.toContext(session.locale, session.visitorData, session.dataSyncId),
          actions: [action],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> createComment(
    YouTubeClient client,
    String videoId,
    String commentText, [
    SessionSnapshot? requestSession,
  ]) async {
    if (!_videoId.hasMatch(videoId)) throw ArgumentError('Invalid video ID');
    await _executeMutation('createComment',
        requestSession ?? sessionSnapshot(), (session) async {
      final spec = _RequestSpec('comment/create_comment');
      _ytClient(spec, client, session, setLogin: true);
      spec.body = jsonEncode(CreateCommentBody(
        context:
            client.toContext(session.locale, session.visitorData, session.dataSyncId),
        commentText: commentText,
        createCommentParams: encodeCreateCommentParams(videoId),
      ).toJson());
      return _postBounded(_postClient(client, session), spec);
    });
  }

  Future<void> createCommentReply(
    YouTubeClient client,
    String createReplyParams,
    String commentText, [
    SessionSnapshot? requestSession,
  ]) =>
      _executeMutation('createCommentReply',
          requestSession ?? sessionSnapshot(), (session) async {
        final spec = _RequestSpec('comment/create_comment_reply');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(CreateCommentReplyBody(
          context:
              client.toContext(session.locale, session.visitorData, session.dataSyncId),
          commentText: commentText,
          createReplyParams: createReplyParams,
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> subscribeChannel(
    YouTubeClient client,
    String channelId, [
    String? params,
  ]) =>
      _executeMutation('subscribeChannel', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('subscription/subscribe');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(SubscribeBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          [channelId],
          params,
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> unsubscribeChannel(
    YouTubeClient client,
    String channelId, [
    String? params,
  ]) =>
      _executeMutation('unsubscribeChannel', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('subscription/unsubscribe');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(SubscribeBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          [channelId],
          params,
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> likePlaylist(YouTubeClient client, String playlistId) =>
      _executeMutation('likePlaylist', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('like/like');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(LikeBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          LikeBodyTarget.playlist(playlistId),
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> unlikePlaylist(
    YouTubeClient client,
    String playlistId, [
    SessionSnapshot? requestSession,
  ]) =>
      _executeMutation('unlikePlaylist', requestSession ?? sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('like/removelike');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(LikeBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          LikeBodyTarget.playlist(playlistId),
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> addToPlaylist(
          YouTubeClient client, String playlistId, String videoId) =>
      addToPlaylistBatch(client, playlistId, [videoId]);

  Future<void> addToPlaylistBatch(
      YouTubeClient client, String playlistId, List<String> videoIds) {
    if (videoIds.isEmpty) throw ArgumentError('Video IDs must not be empty');
    return _executeMutation('addToPlaylist', sessionSnapshot(), (session) async {
      final spec = _RequestSpec('browse/edit_playlist');
      _ytClient(spec, client, session, setLogin: true);
      spec.body = jsonEncode(EditPlaylistBody(
        client.toContext(session.locale, session.visitorData, session.dataSyncId),
        playlistId.removePrefix('VL'),
        videoIds.map(Action.addVideoAction).toList(),
      ).toJson());
      return _postBounded(_postClient(client, session), spec);
    });
  }

  Future<void> addPlaylistToPlaylist(
          YouTubeClient client, String playlistId, String addedPlaylistId) =>
      _executeMutation('addPlaylistToPlaylist', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.addPlaylistAction(addedPlaylistId.removePrefix('VL'))],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> movePlaylistSong(
    YouTubeClient client,
    String playlistId,
    String setVideoId,
    String? successorSetVideoId,
  ) =>
      _executeMutation('movePlaylistSong', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [
            Action.moveVideoAction(
                setVideoId: setVideoId,
                movedSetVideoIdSuccessor: successorSetVideoId)
          ],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> removePlaylistSong(
    YouTubeClient client,
    String playlistId,
    String setVideoId,
    String videoId,
  ) =>
      _executeMutation('removePlaylistSong', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [
            Action.removeVideoAction(setVideoId: setVideoId, removedVideoId: videoId)
          ],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> removePlaylistSongs(
    YouTubeClient client,
    String playlistId,
    List<(String, String)> songs,
  ) =>
      _executeMutation('removePlaylistSongs', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          songs
              .map((pair) => Action.removeVideoAction(
                  setVideoId: pair.$1, removedVideoId: pair.$2))
              .toList(),
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> createPlaylist(YouTubeClient client, String title) =>
      _executeMutation('createPlaylist', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('playlist/create');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(CreatePlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          title,
          'PRIVATE',
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> renamePlaylist(
          YouTubeClient client, String playlistId, String title) =>
      _executeMutation('renamePlaylist', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.renamePlaylistAction(title)],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> setPlaylistDescription(
          YouTubeClient client, String playlistId, String description) =>
      _executeMutation('setPlaylistDescription', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.setPlaylistDescriptionAction(description)],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> setPlaylistPrivacy(
          YouTubeClient client, String playlistId, PlaylistPrivacy privacy) =>
      _executeMutation('setPlaylistPrivacy', sessionSnapshot(), (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.setPlaylistPrivacyAction(privacy)],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  /// Turns collaboration on and returns a new link in
  /// `collaborationInviteLink`. YouTube answers 400 for a private playlist,
  /// and for a few seconds after a playlist is created or stops being private.
  Future<void> createPlaylistCollaborationInvite(
          YouTubeClient client, String playlistId) =>
      _executeMutation('createPlaylistCollaborationInvite', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.createCollaborationInviteAction()],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  /// Turns collaboration off, which also removes the collaborators.
  Future<void> stopPlaylistCollaboration(YouTubeClient client, String playlistId) =>
      _executeMutation('stopPlaylistCollaboration', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.stopCollaborationAction()],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  /// Joins as a collaborator. [token] is the `jct` parameter of an invite
  /// link.
  Future<void> joinPlaylistCollaboration(
          YouTubeClient client, String playlistId, String token) =>
      _executeMutation('joinPlaylistCollaboration', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.joinCollaborationAction(token)],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> setPlaylistThumbnail(
      YouTubeClient client, String playlistId, List<int> image) async {
    if (image.isEmpty) throw ArgumentError('Playlist thumbnail must not be empty');
    final requestSession = sessionSnapshot();
    final startResponse = await _executeMutation(
        'setPlaylistThumbnail:start', requestSession, (session) async {
      final spec = _RequestSpec(
          'https://music.youtube.com/playlist_image_upload/playlist_custom_thumbnail');
      _uploadAuthHeaders(spec.headers, session);
      spec.headers['X-Goog-Upload-Command'] = 'start';
      spec.headers['X-Goog-Upload-Protocol'] = 'resumable';
      spec.headers['X-Goog-Upload-Header-Content-Length'] = '${image.length}';
      return _postBounded(_postClient(YouTubeClient.WEB_REMIX, session), spec,
          maxBytes: _maxImageUploadResponseBytes);
    });
    final uploadId = startResponse.header('x-goog-upload-id') ??
        startResponse.header('x-guploader-uploadid');
    await bufferedBodyAsTextLimited(startResponse, _maxUploadStartResponseBytes);
    if (!(startResponse.statusCode >= 200 && startResponse.statusCode < 300)) {
      throw StateError(
          'Playlist thumbnail upload session start failed with HTTP ${startResponse.statusCode}');
    }
    if (uploadId == null || uploadId.trim().isEmpty) {
      throw StateError('Missing playlist thumbnail upload ID');
    }

    final uploadResponse = await _executeMutation(
        'setPlaylistThumbnail:upload', requestSession, (session) async {
      final spec = _RequestSpec(
          'https://music.youtube.com/playlist_image_upload/playlist_custom_thumbnail');
      _uploadAuthHeaders(spec.headers, session);
      spec.query['upload_id'] = uploadId;
      spec.query['upload_protocol'] = 'resumable';
      spec.headers['X-Goog-Upload-Command'] = 'upload, finalize';
      spec.headers['X-Goog-Upload-Offset'] = '0';
      spec.body = image;
      return _postBounded(_postClient(YouTubeClient.WEB_REMIX, session), spec,
          maxBytes: _maxImageUploadResponseBytes);
    });
    final uploadBody =
        await bufferedBodyAsTextLimited(uploadResponse, _maxImageUploadResponseBytes);
    if (!(uploadResponse.statusCode >= 200 && uploadResponse.statusCode < 300)) {
      throw StateError(
          'Playlist thumbnail upload failed with HTTP ${uploadResponse.statusCode}');
    }
    final encryptedBlobId =
        ImageUploadResponse.fromJson(jsonDecode(uploadBody)).encryptedBlobId;

    return _executeMutation('setPlaylistThumbnail:apply', requestSession,
        (session) async {
      final spec = _RequestSpec('browse/edit_playlist');
      _ytClient(spec, client, session, setLogin: true);
      spec.body = jsonEncode(EditPlaylistBody(
        client.toContext(session.locale, session.visitorData, session.dataSyncId),
        playlistId.removePrefix('VL'),
        [Action.setCustomThumbnailAction(encryptedBlobId)],
      ).toJson());
      return _postBounded(_postClient(client, session), spec);
    });
  }

  Future<void> removePlaylistThumbnail(YouTubeClient client, String playlistId) =>
      _executeMutation('removePlaylistThumbnail', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('browse/edit_playlist');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(EditPlaylistBody(
          client.toContext(session.locale, session.visitorData, session.dataSyncId),
          playlistId.removePrefix('VL'),
          [Action.removeCustomThumbnailAction()],
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> deletePlaylist(
    YouTubeClient client,
    String playlistId, [
    SessionSnapshot? requestSession,
  ]) =>
      _executeMutation('deletePlaylist', requestSession ?? sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('playlist/delete');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(PlaylistDeleteBody(
          context: client.toContext(
              session.locale, session.visitorData, session.dataSyncId),
          playlistId: playlistId.removePrefix('VL'),
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<void> deletePrivatelyOwnedEntity(
      YouTubeClient client, String entityId) =>
      _executeMutation('deletePrivatelyOwnedEntity', sessionSnapshot(),
          (session) async {
        final spec = _RequestSpec('music/delete_privately_owned_entity');
        _ytClient(spec, client, session, setLogin: true);
        spec.body = jsonEncode(DeletePrivatelyOwnedEntityBody(
          context:
              client.toContext(session.locale, session.visitorData, session.dataSyncId),
          entityId: entityId,
        ).toJson());
        return _postBounded(_postClient(client, session), spec);
      });

  Future<String?> fetchFreshVisitorData() =>
      fetchFreshVisitorDataFor(sessionSnapshot(), forceRefresh: true);

  Future<String?> fetchFreshVisitorDataFor(
    SessionSnapshot requestSession, {
    bool forceRefresh = false,
  }) async {
    final completer = await _visitorDataFetchMutex.lock(() async {
      _visitorDataScope.ensureActive();
      final currentSession = _session;
      if (!_sessionIsCompatible(requestSession, currentSession)) {
        throw ZoozyCancellationException('InnerTube session changed');
      }
      if (!forceRefresh || requestSession != currentSession) {
        // Compatibility (not equality) so a caller holding the
        // pre-publication snapshot still hits the visitor a concurrent flight
        // just published, which bumped the generation.
        final visitorData = currentSession.visitorData;
        if (visitorData != null &&
            visitorData.trim().isNotEmpty &&
            _sessionIsCompatible(requestSession, currentSession)) {
          final done = Completer<String?>();
          done.complete(visitorData);
          return done;
        }
      }

      final sessionIdentity = requestSession.copy(visitorData: null);
      // A just-failed bootstrap is not repeated for every tokenized client;
      // an explicit refresh bypasses this.
      final failure = _visitorDataFailure;
      if (!forceRefresh &&
          failure != null &&
          failure.$1 == sessionIdentity &&
          monotonicMillis() - failure.$2 < _visitorFailureCooldownMs) {
        final cooldown = Completer<String?>();
        cooldown.complete(null);
        return cooldown;
      }
      final flight = _visitorDataFlight;
      if (flight != null &&
          flight.sessionIdentity == sessionIdentity &&
          !flight.result.isCompleted) {
        return flight.result;
      }
      final result = Completer<String?>();
      final newFlight = _VisitorDataFlight(sessionIdentity, result);
      _visitorDataFlight = newFlight;
      unawaited(_visitorDataScope.launch(() async {
        String? outcome;
        Object? error;
        try {
          outcome = await withTimeoutOrNull(
              const Duration(milliseconds: _visitorFetchTimeoutMs),
              () => _fetchFreshVisitorDataNetwork(requestSession));
        } catch (e) {
          error = e;
        }
        // Retire the flight and publish its cooldown before waking waiters,
        // so a resumed caller sees the cooldown instead of starting another
        // bootstrap. Only the owning flight may touch the cooldown; an
        // obsolete session's flight must not overwrite the current one.
        await _visitorDataFetchMutex.lock(() async {
          final current = _visitorDataFlight;
          if (current != null && identical(current.result, result)) {
            _visitorDataFlight = null;
            if ((outcome == null || outcome.trim().isEmpty)) {
              _visitorDataFailure = (sessionIdentity, monotonicMillis());
            }
          }
        });
        if (error != null) {
          result.completeError(error as Object);
        } else {
          result.complete(outcome);
        }
      }));
      return result;
    });
    return completer.future;
  }

  /// Stops a visitor fetch that a caller no longer waits for. If it
  /// published its visitor later, it would cancel the requests that have
  /// gone on with another one.
  Future<void> abandonVisitorDataFetch(SessionSnapshot requestSession) async {
    final sessionIdentity = requestSession.copy(visitorData: null);
    _VisitorDataFlight? flight;
    await _visitorDataFetchMutex.lock(() async {
      final current = _visitorDataFlight;
      if (current != null && current.sessionIdentity == sessionIdentity) {
        flight = current;
        _visitorDataFlight = null;
        _visitorDataFailure = (sessionIdentity, monotonicMillis());
        // Other waiters go on without a visitor instead of failing with the
        // cancelled fetch.
        current.result.complete(null);
      }
    });
    flight?.jobToken.cancel();
  }

  Future<String?> _fetchFreshVisitorDataNetwork(SessionSnapshot requestSession) async {
    final startTime = epochMillis();
    logD(logger, _tag, 'fetchFreshVisitorData start');
    try {
      // The service worker gets its own deadline so a stall still leaves time
      // for the homepage fallback.
      final serviceWorkerData = await fetchServiceWorkerVisitorData(requestSession);
      final data = serviceWorkerData ??
          sanitizeVisitorData(await _fetchHomepageVisitorData(requestSession));
      if (data != null && data.trim().isNotEmpty) {
        _publishSession(requestSession, requestSession.copy(visitorData: data));
      }
      final elapsed = epochMillis() - startTime;
      logD(
          logger,
          _tag,
          'fetchFreshVisitorData success hasVisitorData=${data != null && data.trim().isNotEmpty} '
          'source=${serviceWorkerData != null ? 'service-worker' : 'homepage'} elapsed=${elapsed}ms');
      return data;
    } on ZoozyCancellationException {
      rethrow;
    } catch (e) {
      logW(logger, _tag, 'fetchFreshVisitorData failed (${_logType(e)})');
      return null;
    }
  }

  /// A new anonymous visitor that the session never sees, or null when
  /// YouTube does not answer in time.
  Future<String?> fetchServiceWorkerVisitorData(SessionSnapshot requestSession) =>
      withTimeoutOrNull(
          const Duration(milliseconds: _serviceWorkerVisitorTimeoutMs), () async {
        try {
          return await _executeStreamingRequest(
            operation: 'fetchFreshVisitorData',
            retryTransientFailures: false,
            requireSuccess: false,
            prepare: () async {
              final spec = _RequestSpec.forUrl(_visitorDataUrl);
              spec.headers['User-Agent'] = YouTubeClient.USER_AGENT_WEB;
              spec.headers['Accept'] = 'application/json,text/plain,*/*';
              spec.headers['Accept-Language'] =
                  requestSession.locale.acceptLanguageHeader();
              return spec.build();
            },
            onResponse: (response) async {
              if (response.statusCode >= 200 && response.statusCode < 300) {
                return sanitizeVisitorData(_parseServiceWorkerVisitorData(
                    await bodyAsTextLimited(response, _maxVisitorResponseBytes)));
              } else {
                await response.channel.cancel(null);
                return null;
              }
            },
          );
        } on ZoozyCancellationException {
          rethrow;
        } catch (error) {
          logD(logger, _tag,
              'service-worker visitor data unavailable (${_logType(error)})');
          return null;
        }
      });

  Future<String?> _fetchHomepageVisitorData(SessionSnapshot requestSession) =>
      _executeStreamingRequest(
        operation: 'fetchFreshVisitorData',
        requireSuccess: false,
        maxAttempts: 2,
        prepare: () async {
          final spec = _RequestSpec.forUrl(_originMusic);
          spec.headers['User-Agent'] = YouTubeClient.USER_AGENT_WEB;
          spec.headers['Accept'] =
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8';
          spec.headers['Accept-Language'] =
              requestSession.locale.acceptLanguageHeader();
          return spec.build();
        },
        onResponse: (response) async {
          if (!(response.statusCode >= 200 && response.statusCode < 300)) {
            await response.channel.cancel(null);
            return null;
          }
          final declared =
              int.tryParse(response.header('content-length') ?? '');
          if ((declared ?? 0) > _maxVisitorResponseBytes) {
            await response.channel.cancel(null);
            throw ResponseTooLargeException(_maxVisitorResponseBytes);
          }
          String? visitor;
          final html = await bodyAsTextLimited(
            response,
            _maxVisitorResponseBytes,
            stopWhen: (prefix) {
              visitor = _visitorDataRegex.firstMatch(prefix)?.group(1);
              return visitor != null;
            },
          );
          return visitor ?? _visitorDataRegex.firstMatch(html)?.group(1);
        },
      );

  String? _parseServiceWorkerVisitorData(String responseText) {
    try {
      final trimmed = responseText.substringAfter('\n').trim();
      final decoded = jsonDecode(trimmed);
      final value = jstr(at(decoded, [0, 2, 0, 0, 13]));
      return value == null || value.trim().isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }
}

class _PrefCookieCache {
  final String? cookie;
  final String hl;
  final String gl;
  final String value;

  _PrefCookieCache(this.cookie, this.hl, this.gl, this.value);
}

class _SessionBoundRequest {
  final SessionSnapshot session;
  final CancellationToken token = CancellationToken();

  _SessionBoundRequest(this.session);
}

class _VisitorDataFlight {
  final SessionSnapshot sessionIdentity;
  final Completer<String?> result;
  final CancellationToken jobToken = CancellationToken();

  _VisitorDataFlight(this.sessionIdentity, this.result);
}

/// A request under construction, standing in for Ktor's HttpRequestBuilder.
class _RequestSpec {
  /// Either a relative endpoint ("browse") or an absolute URL.
  String endpoint;

  /// API base to resolve relative endpoints against; set by `ytClient`.
  String? apiBase;

  String method = 'POST';
  final Map<String, String> headers = {};
  Map<String, String> query = {'prettyPrint': 'false'};
  Object? body;
  Duration? timeout;
  void Function(int bytesSent, int? total)? onUpload;

  _RequestSpec(this.endpoint);

  _RequestSpec.forUrl(String url) : endpoint = url;

  Uri buildUri() {
    final String full;
    if (endpoint.startsWith('http')) {
      if (apiBase != null) {
        final parsed = Uri.parse(endpoint);
        final path = parsed.path.replaceFirst(RegExp(r'^/'), '');
        full = '$apiBase/$path';
      } else {
        full = endpoint;
      }
    } else {
      final base = apiBase;
      full = base == null ? endpoint : '$base/$endpoint';
    }
    final hasQuery = full.contains('?');
    final queryPart = query.entries
        .map((entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}')
        .join('&');
    final merged = queryPart.isEmpty
        ? full
        : hasQuery
            ? '$full&$queryPart'
            : '$full?$queryPart';
    return Uri.parse(merged);
  }

  ZoozyHttpRequest build() {
    return ZoozyHttpRequest(
      method: method,
      url: buildUri(),
      headers: Map.of(headers),
      body: body,
      timeout: timeout,
      onUpload: onUpload,
    );
  }
}

extension LetX<T> on T {
  void let(void Function(T) block) => block(this);
}

/// Parses an RFC 1123 / asctime HTTP date into epoch milliseconds.
int? _parseHttpDate(String value) {
  final match = RegExp(
          r'^\s*(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun),\s*(\d{2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s*(?:GMT|UTC)?\s*$')
      .firstMatch(value);
  if (match == null) return null;
  final months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final month = months.indexOf(match.group(2)!);
  if (month == -1) return null;
  final dateTime = DateTime.utc(
    int.parse(match.group(3)!),
    month + 1,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
  return dateTime.millisecondsSinceEpoch;
}

/// Port of `injectPrefCookie`.
String injectPrefCookie(String? cookie, String hl, String gl) {
  final localeParts = [
    if (hl.trim().isNotEmpty) 'hl=$hl',
    if (gl.trim().isNotEmpty) 'gl=$gl',
  ];
  if (cookie == null || cookie.trim().isEmpty) {
    return 'PREF=${localeParts.join('&')}';
  }
  final parts =
      cookie.split(';').map((part) => part.trim()).where((part) => part.isNotEmpty);
  final prefParts = <String>[];
  final otherParts = <String>[];
  for (final part in parts) {
    if (part.length >= 5 &&
        part.substring(0, 5).toLowerCase() == 'pref=') {
      final prefValue = part.substringAfter('=');
      for (final piece in prefValue.split('&')) {
        if (!piece.startsWith('hl=') && !piece.startsWith('gl=')) {
          prefParts.add(piece);
        }
      }
    } else {
      otherParts.add(part);
    }
  }
  prefParts.insertAll(0, localeParts);
  final newPref = 'PREF=${prefParts.join('&')}';
  return [...otherParts, newPref].join('; ');
}

/// Port of `encodeCreateCommentParams`.
String encodeCreateCommentParams(String videoId) {
  if (videoId.trim().isEmpty) throw ArgumentError('videoId must not be blank');
  final videoIdBytes = utf8.encode(videoId);
  // protobuf: field 2 (video_id), wire type 2 (length-delimited) => tag 0x12
  final length = _encodeVarint(videoIdBytes.length);
  final message = Uint8List(1 + length.length + videoIdBytes.length);
  message[0] = 0x12;
  message.setRange(1, 1 + length.length, length);
  message.setRange(1 + length.length, message.length, videoIdBytes);
  return encodeQueryComponent(
      base64UrlEncode(message).replaceAll('=', ''));
}

Uint8List _encodeVarint(int value) {
  if (value < 0) throw ArgumentError('varint value must be non-negative');
  var remaining = value;
  final out = <int>[];
  do {
    var byte = remaining & 0x7f;
    remaining = remaining >> 7;
    if (remaining != 0) byte |= 0x80;
    out.add(byte);
  } while (remaining != 0);
  return Uint8List.fromList(out);
}
