/// Port of `extraction/PlayerClientDirector.kt`.
library;

import 'dart:async';
import 'dart:convert';

import '../errors.dart';
import '../innertube.dart';
import '../logger.dart';
import '../models/response/player_response.dart' show PlayerResponse;
import '../models/youtube_client.dart';
import '../response_body.dart';
import '../sabr/sabr_bootstrap_factory.dart' show hasSabrBootstrapPrerequisites, offersLiveOnlyAsPlaylist;
import '../utils/concurrency.dart';
import '../utils/connection_reuse.dart';
import '../utils/utils.dart';
import 'extraction_models.dart';
import 'inner_tube_extractor.dart' show requiresBoundedMediaRange, carriesProgressiveAudio;
import 'playability_failure.dart';
import 'player_response_json_scanner.dart';
import 'strategy/client_fallback_strategy.dart';
import 'strategy/client_health_tracker.dart';
import 'strategy/content_aware_fallback_strategy.dart';
import 'strategy/playback_client_catalog.dart';
import 'strategy/playback_client_manifest.dart';
import 'token_provider.dart';
import 'tokenless_visitors.dart';

class PlayerClientDirector {
  final InnerTube innerTube;
  final ClientFallbackStrategy fallbackStrategy;
  final TokenProvider tokenProvider;
  final ClientHealthMonitor clientHealthMonitor;
  final InnerTubeLogger logger;
  final int playerRequestTimeoutMs;
  final int visitorDataFetchTimeoutMs;
  final int maxPlayerRequests;

  /// The Kotlin seam is `now: () -> Instant`; the Dart port passes epoch
  /// milliseconds.
  final int Function() now;

  final TokenlessVisitors tokenlessVisitors;

  PlayerClientDirector({
    required this.innerTube,
    required this.fallbackStrategy,
    required this.tokenProvider,
    ClientHealthMonitor? clientHealthMonitor,
    InnerTubeLogger? logger,
    this.playerRequestTimeoutMs = DEFAULT_PLAYER_REQUEST_TIMEOUT_MS,
    this.visitorDataFetchTimeoutMs = DEFAULT_VISITOR_DATA_FETCH_TIMEOUT_MS,
    int? maxPlayerRequests,
    int Function()? now,
    TokenlessVisitors? tokenlessVisitors,
  }) : logger = logger ?? innerTubeLoggerNone,
        clientHealthMonitor = clientHealthMonitor ?? ClientHealthMonitor.NONE,
        maxPlayerRequests = maxPlayerRequests ?? DEFAULT_MAX_PLAYER_REQUESTS,
        now = now ?? epochMillis,
        tokenlessVisitors = tokenlessVisitors ??
            TokenlessVisitors(() => innerTube.fetchServiceWorkerVisitorData(innerTube.sessionSnapshot())),
        usesAutomaticCatalog = fallbackStrategy is ContentAwareFallbackStrategy;

  final bool usesAutomaticCatalog;

  bool includesVisitorBackedLegacy(Set<String> excludedClients) {
    final strategy = fallbackStrategy;
    if (strategy is! ContentAwareFallbackStrategy) return false;
    return strategy.includesVisitorBackedLegacy(excludedClients);
  }

  static const String _TAG = 'PlayerClientDirector';
  static const int PO_TOKEN_FETCH_TIMEOUT_MS = 18 * 1000;
  static const int DEFAULT_PLAYER_REQUEST_TIMEOUT_MS = 8 * 1000;
  static const int DEFAULT_VISITOR_DATA_FETCH_TIMEOUT_MS = 8 * 1000;
  static final int DEFAULT_MAX_PLAYER_REQUESTS =
      PlaybackClientCatalog.automaticManifests.length * 2;
  static const int MAX_PLAYER_RESPONSE_BYTES = 4 * 1024 * 1024;
  static const int MAX_PLAYER_FORMATS = 2048;

  /// Media of visitors that need a PO token ends after the first MiB.
  static const int TOKEN_FREE_MEDIA_BYTES = 1200000;
  static const Duration MEDIA_CHECK_TIMEOUT = Duration(seconds: 2);
  static final RegExp _nParameterRegex =
      RegExp(r'[?&]n=[^&]+', caseSensitive: false);
  static final RegExp _unsafeProfileCharacters = RegExp(r'[^A-Za-z0-9_.-]');
  static const Set<String> _dynamicWebVersionClientNames = {
    'WEB',
    'WEB_EMBEDDED_PLAYER',
  };
  static const Set<String> _transportProbeClientNames = {
    'IOS_MUSIC',
    'ANDROID_KIDS',
    'ANDROID_PRODUCER',
    'MEDIA_CONNECT_FRONTEND',
  };

  Future<PlayerResponseBatch> fetchPlayerResponses(
    String videoId, {
    required PlayerConfig playerConfig,
    required ContentHints hints,
    Set<String> excludedClients = const {},
    bool acceptCipherOnlyResponse = false,
    bool directAudioOnlyClients = false,
    bool wantVideo = false,
    bool premiumHighQuality = false,
    PlayerRequestBudget? requestBudget,
    PoTokenPrefetch? prefetchedPoToken,
    TvBearerCredential? tvBearerCredential,
    void Function()? prepareCipher,
  }) async {
    final budget = requestBudget ??
        PlayerRequestBudget(
          hints.playbackClientOverrideId != null ? 1 : maxPlayerRequests,
        );
    return budget.withTokenScope(
      () => fetchPlayerResponsesInScope(
        videoId,
        playerConfig,
        hints,
        excludedClients,
        acceptCipherOnlyResponse,
        directAudioOnlyClients,
        wantVideo,
        premiumHighQuality,
        budget,
        prefetchedPoToken,
        tvBearerCredential,
        prepareCipher,
      ),
    );
  }

  Future<PlayerResponseBatch> fetchPlayerResponsesInScope(
    String videoId,
    PlayerConfig playerConfig,
    ContentHints hints,
    Set<String> excludedClients,
    bool acceptCipherOnlyResponse,
    bool directAudioOnlyClients,
    bool wantVideo,
    bool premiumHighQuality,
    PlayerRequestBudget requestBudget,
    PoTokenPrefetch? prefetchedPoToken,
    TvBearerCredential? tvBearerCredential,
    void Function()? prepareCipher,
  ) async {
    final startTime = epochMillis();
    final initialSession = innerTube.sessionSnapshot();
    // Embed-page encryptedHostFlags are only honoured with the visitor that
    // fetched that page.
    final embedVisitorData = _isNotBlank(playerConfig.visitorData) &&
            _isNotBlank(playerConfig.encryptedHostFlags)
        ? playerConfig.visitorData
        : null;
    final requestVisitorData = embedVisitorData ??
        (_isNotBlank(initialSession.visitorData)
            ? initialSession.visitorData
            : (_isNotBlank(playerConfig.visitorData)
                ? playerConfig.visitorData
                : null));
    var requestSession = initialSession.copy(visitorData: requestVisitorData);
    final authenticated = _isNotBlank(requestSession.sapisid);
    final effectiveRequestBudget = requestBudget;
    if (hints.isAgeRestricted == true) effectiveRequestBudget.ageRestricted = true;
    final routingHints = effectiveRequestBudget.withKnownAge(hints);
    final selectionRequest = ClientSelectionRequest(
      hints: routingHints,
      authenticated: authenticated,
      premium: hints.premium,
      availablePoTokenProviders: tokenProvider.capabilities.providers,
      javaScriptRuntimeAvailable: playerConfig.playerUrl.trim().isNotEmpty,
      webViewAvailable: tokenProvider.capabilities.usesWebView,
      fastPathOnly: directAudioOnlyClients,
      transportPreference: hints.isLive == true
          ? PlaybackTransportPreference.HLS
          : (hints.sabrFirst || hints.wantVideo
              ? PlaybackTransportPreference.SABR
              : PlaybackTransportPreference.AUTO),
      excludedClients: excludedClients,
    );
    ClientSelectionResult selection;
    if (fallbackStrategy is ContentAwareFallbackStrategy) {
      selection = (fallbackStrategy as ContentAwareFallbackStrategy)
          .selectClientsInternal(
        selectionRequest,
        premiumHighQuality: premiumHighQuality,
        visitorDataAvailable: requestVisitorData != null,
      );
    } else {
      selection = fallbackStrategy.selectClients(selectionRequest);
    }
    final attempts = selection.rejected
        .map((rejected) => StreamAttemptDiagnostic(rejected.manifest.client.clientName, rejected.manifest.id, rejected.manifest.client.userAgent, 'selection:${rejected.reasons.join('+')}'))
        .toList();
    final clients = selection.candidates.where((selected) {
      final premiumEntitlement =
          _hasUsablePremiumEntitlement(selected, authenticated, hints.premium);
      final request = selected.manifest?.request;
      final excluded = _isExcluded(selected, excludedClients,
          premiumEntitlement: premiumEntitlement);
      final blockedForFastVideoPath = directAudioOnlyClients &&
          wantVideo &&
          (selected.client.useSignatureTimestamp ||
              _tokenPlan(selected, premiumEntitlement).tokenRequired ||
              request?.signatureCipher == JavaScriptRequirement.REQUIRED ||
              request?.nTransform == JavaScriptRequirement.REQUIRED);
      return !(excluded || blockedForFastVideoPath);
    }).toList();
    logD(
      logger,
      _TAG,
      'player client selection',
      details: {
        'candidateCount': '${clients.length}',
        'rejectedCount': '${selection.rejected.length}',
        'wantVideo': '${hints.wantVideo}',
      },
    );
    logD(
      logger,
      _TAG,
      'player response batch started',
      details: {
        'candidateCount': '${clients.length}',
        'excludedCount': '${excludedClients.length}',
        'directAudioOnly': '$directAudioOnlyClients',
        'wantVideo': '$wantVideo',
      },
    );
    final playableResults = <ClientResult>[];
    final failures = <PlayabilityFailure>[];
    final requestFailures = <Object>[];
    if (tvBearerCredential != null) {
      return _fetchTvBearerResponse(
        videoId: videoId,
        playerConfig: playerConfig,
        hints: hints,
        excludedClients: excludedClients,
        wantVideo: wantVideo,
        requestBudget: effectiveRequestBudget,
        initialSession: requestSession,
        credential: tvBearerCredential,
        attempts: attempts,
        failures: failures,
        requestFailures: requestFailures,
      );
    }
    var requestsConsumedInBatch = 0;
    var forceTokenizedTvHtml5 = false;
    var onlyAccountGateFailures = true;
    var onlyUnavailableFailures = !directAudioOnlyClients &&
        playerConfig.playerUrl.trim().isNotEmpty &&
        (!authenticated || clients.any((it) => it.client.loginSupported));
    var onlyBootstrapIndependentFailures = true;
    for (final declaredClient in clients) {
      if (requestsConsumedInBatch >= maxPlayerRequests ||
          effectiveRequestBudget.remaining <= 0) {
        break;
      }
      if (hints.playbackClientOverrideId == null &&
          effectiveRequestBudget.ageRestricted &&
          declaredClient.manifest?.content.ageRestricted ==
              CapabilitySupport.UNSUPPORTED) {
        continue;
      }
      // A tokenized attempt may have published fresh visitor data. Carry it
      // forward; any other change still cancels.
      final snapshot = innerTube.sessionSnapshot();
      if (snapshot.generation != requestSession.generation) {
        final visitor = snapshot.visitorData;
        if (visitor != null && visitor.trim().isNotEmpty) {
          final updated =
              innerTube.sessionSnapshotWithVisitorData(requestSession, visitor);
          if (updated != null) requestSession = updated;
        }
      }
      final selectedClient = _withPlayerConfigVersion(declaredClient, playerConfig);
      final client = selectedClient.client;
      // A visitor-less automatic legacy probe says nothing about its
      // visitor-backed playback health.
      if (usesAutomaticCatalog &&
          selectedClient.manifest?.id == 'VISIONOS_0_1' &&
          _isBlank(requestVisitorData) &&
          hints.playbackClientOverrideId == null) {
        continue;
      }
      final request = selectedClient.manifest?.request;
      if (request != null &&
              (request.signatureCipher != JavaScriptRequirement.NEVER ||
                  request.nTransform != JavaScriptRequirement.NEVER) ||
          client.useSignatureTimestamp) {
        prepareCipher?.call();
      }
      final premiumEntitlement =
          _hasUsablePremiumEntitlement(selectedClient, authenticated, hints.premium);
      final tokenPlan = _tokenPlan(selectedClient, premiumEntitlement);
      PoTokenResult? cachedPoToken;
      final sessionVisitorData = requestSession.visitorData;
      if (sessionVisitorData != null &&
          sessionVisitorData.trim().isNotEmpty &&
          _canUsePoTokens(selectedClient) &&
          tokenPlan.canMint &&
          !premiumEntitlement &&
          !_profileIds(selectedClient, true)
              .any((profileId) => excludedClients.contains(profileId))) {
        final cookie = selectedClient.manifest?.request.cookies != false
            ? requestSession.cookie
            : null;
        final key = PoTokenRequestKey(videoId, sessionVisitorData, cookie);
        var candidate =
            effectiveRequestBudget.mintedToken(key) ??
                tokenProvider.peekCachedPoToken(videoId, sessionVisitorData, cookie);
        if (candidate != null) {
          effectiveRequestBudget.rememberToken(key, candidate);
          if (!_isTokenUsable(candidate, sessionVisitorData, tokenPlan)) {
            candidate = null;
          }
        }
        cachedPoToken = candidate;
      }
      final untokenizedProfileFailed = _canUsePoTokens(selectedClient) &&
          _profileIds(selectedClient, false)
              .any((it) => excludedClients.contains(it));
      final remainingBeforeAttempt = effectiveRequestBudget.remaining;
      final attemptResult = await _tryPlayer(
        selectedClient: selectedClient,
        videoId: videoId,
        playerConfig: playerConfig,
        hints: hints,
        allowUntokenizedWebPoClient: _allowsUntokenizedPlayback(
          selectedClient,
          authenticated: authenticated,
          premiumEntitlement: premiumEntitlement,
        ),
        premiumEntitlement: premiumEntitlement,
        forcePoToken:
            (hints.playbackClientOverrideId != null &&
                    _canUsePoTokens(selectedClient) &&
                    !premiumEntitlement) ||
                untokenizedProfileFailed ||
                (forceTokenizedTvHtml5 &&
                    client.clientName == YouTubeClient.TVHTML5.clientName),
        useCachedPoToken: cachedPoToken != null,
        preferPoToken: selectedClient.manifest?.id == 'WEB_REMIX_SABR' &&
            !hints.wantVideo &&
            hints.playbackClientOverrideId == null &&
            !premiumEntitlement &&
            !_profileIds(selectedClient, true)
                .any((it) => excludedClients.contains(it)),
        requestSession: requestSession,
        requestBudget: effectiveRequestBudget,
        prefetchedPoToken: prefetchedPoToken,
      );
      requestsConsumedInBatch += remainingBeforeAttempt - effectiveRequestBudget.remaining;
      final attempt = attemptResult.attempt;
      onlyAccountGateFailures = onlyAccountGateFailures &&
          isAccountGateStatus(attemptResult.failure?.status) &&
          attemptResult.requestFailure == null;
      onlyUnavailableFailures = onlyUnavailableFailures &&
          attemptResult.failure?.status == 'ERROR' &&
          attemptResult.requestFailure == null &&
          (!client.isEmbedded || _isNotBlank(playerConfig.encryptedHostFlags));
      onlyBootstrapIndependentFailures = onlyBootstrapIndependentFailures &&
          (isAccountGateStatus(attemptResult.failure?.status) ||
              attemptResult.failure?.status == 'ERROR') &&
          attemptResult.requestFailure == null;
      final healthScope = ClientHealthScope.from(
        effectiveRequestBudget.withKnownAge(hints),
        authenticated,
      );
      final capabilityRestricted = !hints.allowHls &&
          attemptResult.observedResponse != null &&
          _isPlayable(attemptResult.observedResponse!, client, true);
      final manifestId = selectedClient.manifest?.id;
      if (manifestId != null &&
          !(client == YouTubeClient.VISIONOS_0_1 && _isBlank(requestVisitorData))) {
        // Later extraction passes can replay the same outcome; report each
        // one once.
        if (attemptResult.requestFailure != null) {
          if (effectiveRequestBudget.firstHealthReport(manifestId, 'request')) {
            _recordFailure(
              manifestId,
              ClientFailureKind.PLAYER_REQUEST,
              healthScope,
              requestSession.generation,
            );
          }
        } else if (attempt == null &&
            !capabilityRestricted &&
            !attemptResult.tokenUnavailable &&
            !attemptResult.budgetExhausted &&
            !isAccountGateStatus(attemptResult.failure?.status) &&
            attemptResult.failure?.status != 'ERROR' &&
            attemptResult.failure?.status != 'UNPLAYABLE' &&
            attemptResult.failure?.status != 'VIDEO_UNAVAILABLE' &&
            attemptResult.failure?.status != 'LIVE_STREAM_OFFLINE') {
          // Success is left to the host: a playable response can still fail
          // at the CDN, and recording it here would clear that failure's
          // cooldown. Content denials, including generic UNPLAYABLE, do not
          // establish client-wide failure.
          if (effectiveRequestBudget.firstHealthReport(manifestId, 'playability')) {
            _recordFailure(
              manifestId,
              ClientFailureKind.PLAYABILITY,
              healthScope,
              requestSession.generation,
            );
          }
        }
      }
      final outcome = attempt != null
          ? (_transportProbeClientNames.contains(client.clientName)
              ? _responseTransportOutcome(attempt.response)
              : 'playable_response')
          : attemptResult.observedResponse != null &&
                  _transportProbeClientNames.contains(client.clientName)
              ? _responseTransportOutcome(attemptResult.observedResponse!)
              : attemptResult.budgetExhausted
                  ? 'request_budget_exhausted'
                  : attemptResult.tokenUnavailable
                      ? 'po_token_unavailable'
                      : attemptResult.failure?.status != null
                          ? 'playability:${attemptResult.failure!.status}'
                          : attemptResult.requestFailure != null
                              ? 'request:${attemptResult.requestFailure.runtimeType}'
                              : 'no_playable_response';
      attempts.add(StreamAttemptDiagnostic(client.clientName, attempt != null ? _profileId(selectedClient, attempt.usedPoToken) : null, client.userAgent, outcome));
      if (attempt != null) {
        final result = ClientResult(
          clientName: client.clientName,
          profileId: _profileId(selectedClient, attempt.usedPoToken),
          userAgent: client.userAgent,
          response: attempt.response,
          usedPoToken: attempt.usedPoToken,
          streamingDataPoToken: attempt.streamingDataPoToken,
          clientId: int.tryParse(client.clientId) ?? 0,
          clientVersion: client.clientVersion,
          useSabr: client.useSabr,
          visitorData: attempt.receipt.visitorData,
          responseReceivedAtEpochSeconds: attempt.receipt.receivedAtEpochSeconds,
          clockAheadSeconds: attempt.receipt.clockAheadSeconds,
        );
        if (excludedClients.contains(result.profileId)) {
          logD(
            logger,
            _TAG,
            'client response skipped',
            details: {'client': client.clientName, 'profile': result.profileId},
          );
          continue;
        }
        playableResults.add(result);

        if (acceptCipherOnlyResponse &&
            (!wantVideo || _hasUsableVideoTransport(attempt.response, client.useSabr, hints))) {
          final elapsed = epochMillis() - startTime;
          logD(logger, _TAG, 'player response selected',
              details: {'elapsedMs': '$elapsed'});
          return PlayerResponseBatch(
            playableResponses: [result],
        failures: failures,
        requestFailures: requestFailures,
        attempts: attempts,
    );
        }

        final yieldsDirect =
            (hints.allowHls && client.useSabr && offersLiveOnlyAsPlaylist(attempt.response)) ||
                (client.useSabr &&
                    _hasUsableSabrAudio(attempt.response) &&
                    (!wantVideo ||
                        _hasUsableSabrVideo(attempt.response, hints.allowWebmVideo))) ||
                (!client.useSabr &&
                    _hasPlaybackReadyDirectAudioUrl(attempt.response) &&
                    (!wantVideo ||
                        _hasPlaybackReadyDirectVideoUrl(attempt.response, hints.allowWebmVideo)));
        if (yieldsDirect) {
          // For video, prefer a poToken client over a direct non-poToken
          // one: YouTube 403s direct video URLs without a poToken, attached
          // by the extractor after cipher resolution.
          final preferDirect =
              !wantVideo || attempt.usedPoToken || !playableResults.any((it) => it.usedPoToken);
          if (preferDirect) {
            logI(
              logger,
              _TAG,
              'playback-ready client response',
              details: {
                'client': client.clientName,
                'profile': result.profileId,
                'transport': client.useSabr ? 'SABR' : 'Direct',
                'tokenPresent': '${attempt.usedPoToken}',
              },
            );
            List<ClientResult> selectedResults;
            if (acceptCipherOnlyResponse) {
              if (wantVideo) {
                selectedResults = [...playableResults]
                  ..sort((a, b) =>
                      (b.usedPoToken ? 1 : 0) - (a.usedPoToken ? 1 : 0));
              } else {
                selectedResults = List.of(playableResults);
              }
            } else {
              selectedResults = [result];
            }
            final elapsed = epochMillis() - startTime;
            logD(
              logger,
              _TAG,
              'player response batch completed',
              details: {
                'resultCount': '${selectedResults.length}',
                'elapsedMs': '$elapsed',
              },
            );
            return PlayerResponseBatch(
              playableResponses: selectedResults,
              failures: failures,
              requestFailures: requestFailures,
              attempts: attempts,
            );
          }
          logD(
            logger,
            _TAG,
            'client response deferred',
            details: {
              'client': client.clientName,
              'tokenPresent': '${attempt.usedPoToken}',
            },
          );
        }

        logD(
          logger,
          _TAG,
          'client response requires processing',
          details: {
            'client': client.clientName,
            'cipherOnly': '$acceptCipherOnlyResponse',
          },
        );
      } else {
        if (attemptResult.failure != null) failures.add(attemptResult.failure!);
        if (attemptResult.requestFailure != null) {
          requestFailures.add(attemptResult.requestFailure!);
        }
        logW(
          logger,
          _TAG,
          'client response unavailable',
          details: {
            'client': client.clientName,
            'profilePresent': '${!_isBlank(selectedClient.manifest?.id)}',
            'tokenUnavailable': '${attemptResult.tokenUnavailable}',
            'requestFailure': '${attemptResult.requestFailure != null}',
            'failurePresent': '${attemptResult.failure != null}',
          },
        );
        if (client == YouTubeClient.ANDROID_VR_1_43_32 &&
            attemptResult.failure?.status == 'UNPLAYABLE') {
          forceTokenizedTvHtml5 = true;
          logD(logger, _TAG, 'tokenized fallback required',
              details: {'client': client.clientName});
        }
      }
    }

    final elapsed = epochMillis() - startTime;
    if (playableResults.isNotEmpty) {
      // For video, order poToken clients first so the extractor can attach
      // the GVS poToken.
      final orderedResults = wantVideo
          ? ([...playableResults]
            ..sort((a, b) => (b.usedPoToken ? 1 : 0) - (a.usedPoToken ? 1 : 0)))
          : playableResults;
      logD(
        logger,
        _TAG,
        'player response batch completed',
        details: {
          'resultCount': '${orderedResults.length}',
          'elapsedMs': '$elapsed',
        },
      );
      return PlayerResponseBatch(
        playableResponses: orderedResults,
        failures: failures,
        requestFailures: requestFailures,
        attempts: attempts,
      );
    }

    logD(logger, _TAG, 'player response batch completed',
        details: {'resultCount': '0', 'elapsedMs': '$elapsed'});
    return PlayerResponseBatch(
      playableResponses: const [],
        failures: failures,
        requestFailures: requestFailures,
        attempts: attempts,
        onlyAccountGateFailures: onlyAccountGateFailures && failures.isNotEmpty,
      onlyUnavailableFailures: onlyUnavailableFailures && failures.isNotEmpty,
      onlyBootstrapIndependentFailures:
          onlyBootstrapIndependentFailures && failures.isNotEmpty,
    );
  }

  Future<PlayerResponseBatch> _fetchTvBearerResponse({
    required String videoId,
    required PlayerConfig playerConfig,
    required ContentHints hints,
    required Set<String> excludedClients,
    required bool wantVideo,
    required PlayerRequestBudget requestBudget,
    required SessionSnapshot initialSession,
    required TvBearerCredential credential,
    required List<StreamAttemptDiagnostic> attempts,
    required List<PlayabilityFailure> failures,
    required List<Object> requestFailures,
  }) async {
    final manifest =
        PlaybackClientCatalog.findManifest(credential.profileId);
    final usable = manifest != null &&
        manifest.client.clientName == 'TVHTML5' &&
        manifest.client.loginSupported;
    if (!usable) {
      return PlayerResponseBatch(
        playableResponses: const [],
          failures: failures,
          requestFailures: requestFailures,
          attempts: attempts,
      );
    }
    final bearerProfileId = '${manifest!.id}__bearer';
    if (excludedClients.contains(credential.profileId) ||
        excludedClients.contains(manifest.client.clientName) ||
        excludedClients.contains(bearerProfileId) ||
        !credential.isUsableFor(initialSession.generation, minimumLifetime: TV_BEARER_MINIMUM_LIFETIME) ||
        requestBudget.remaining <= 0) {
      return PlayerResponseBatch(playableResponses: const [], failures: failures, requestFailures: requestFailures, attempts: attempts);
    }
    final bearerSession = initialSession.copy(
      visitorData: _isNotBlank(credential.visitorData) ? credential.visitorData : null,
      dataSyncId: null,
      authUser: '0',
      cookie: null,
      sapisid: null,
      useLoginForBrowse: false,
    );
    _ClientAttemptResult attemptResult;
    try {
      attemptResult = await _tryTvBearerPlayer(
        client: manifest.client,
        videoId: videoId,
        playerConfig: playerConfig,
        allowHls: hints.allowHls,
        requestSession: bearerSession,
        requestBudget: requestBudget,
        credential: credential,
      );
    } on ZoozyCancellationException {
      rethrow;
    } on PlayerRequestBudgetExhaustedException {
      attemptResult = _ClientAttemptResult(null, null, budgetExhausted: true);
    } catch (error) {
      attemptResult =
          _ClientAttemptResult(null, null, requestFailure: error);
    }
    final attempt = attemptResult.attempt;
    attempts.add(StreamAttemptDiagnostic(manifest.client.clientName, bearerProfileId, manifest.client.userAgent, attempt != null
          ? 'playable_response'
          : attemptResult.budgetExhausted
              ? 'request_budget_exhausted'
              : attemptResult.requestFailure != null
                  ? 'request:${attemptResult.requestFailure.runtimeType}'
                  : 'no_playable_response'));
    if (attempt == null) {
      if (attemptResult.failure != null) failures.add(attemptResult.failure!);
      if (attemptResult.requestFailure != null) {
        requestFailures.add(attemptResult.requestFailure!);
      }
      return PlayerResponseBatch(playableResponses: const [], failures: failures, requestFailures: requestFailures, attempts: attempts);
    }
    if (wantVideo &&
        !_hasUsableVideoTransport(attempt.response, manifest.client.useSabr, hints)) {
      return PlayerResponseBatch(playableResponses: const [], failures: failures, requestFailures: requestFailures, attempts: attempts);
    }
    return PlayerResponseBatch(
      playableResponses: [
        ClientResult(
          clientName: manifest.client.clientName,
          profileId: bearerProfileId,
          userAgent: manifest.client.userAgent,
          response: attempt.response,
          clientId: int.tryParse(manifest.client.clientId) ?? 0,
          clientVersion: manifest.client.clientVersion,
          bearerAuthenticated: true,
          visitorData: attempt.receipt.visitorData,
          responseReceivedAtEpochSeconds: attempt.receipt.receivedAtEpochSeconds,
          clockAheadSeconds: attempt.receipt.clockAheadSeconds,
        ),
      ],
        failures: failures,
        requestFailures: requestFailures,
        attempts: attempts,
    );
  }

  Future<_ClientAttemptResult> _tryTvBearerPlayer({
    required YouTubeClient client,
    required String videoId,
    required PlayerConfig playerConfig,
    required bool allowHls,
    required SessionSnapshot requestSession,
    required PlayerRequestBudget requestBudget,
    required TvBearerCredential credential,
  }) async {
    final receipt = await _requestPlayer(client, videoId, playerConfig.signatureTimestamp, poToken: null, requestSession: requestSession, encryptedHostFlags: null, requestBudget: requestBudget, bearerToken: credential.bearerValue());
    if (receipt == null) return _ClientAttemptResult(null, null);
    if (_isPlayable(receipt.response, client, allowHls)) {
      return _ClientAttemptResult(
        _ClientAttempt(receipt, usedPoToken: false),
        null,
      );
    }
    return _ClientAttemptResult(null, toFailure(receipt.response.playabilityStatus));
  }

  bool _isTokenUsable(
    PoTokenResult token,
    String visitorData,
    _TokenPlan tokenPlan,
  ) {
    if (token.visitorData != visitorData) return false;
    final playerRequestPoToken = tokenPlan.playerBinding != null
        ? _tokenFor(token, tokenPlan.playerBinding!)
        : null;
    final streamingDataPoToken =
        tokenPlan.gvsBinding != null ? _tokenFor(token, tokenPlan.gvsBinding!) : null;
    final missingRequiredToken =
        (tokenPlan.playerRequired && _isBlank(playerRequestPoToken)) ||
            (tokenPlan.gvsRequired && _isBlank(streamingDataPoToken));
    final noUsableToken =
        _isBlank(playerRequestPoToken) && _isBlank(streamingDataPoToken);
    return !missingRequiredToken && !noUsableToken;
  }

  Future<_ClientAttemptResult> _tryPlayer({
    required SelectedClient selectedClient,
    required String videoId,
    required PlayerConfig playerConfig,
    required ContentHints hints,
    required bool allowUntokenizedWebPoClient,
    required bool premiumEntitlement,
    required bool forcePoToken,
    required bool useCachedPoToken,
    required bool preferPoToken,
    required SessionSnapshot requestSession,
    required PlayerRequestBudget requestBudget,
    PoTokenPrefetch? prefetchedPoToken,
  }) async {
    try {
      final client = selectedClient.client;
      final tokenPlan = _tokenPlan(selectedClient, premiumEntitlement);
      PoTokenRequestKey? knownTokenKey;
      final sessionVisitor = requestSession.visitorData;
      if (sessionVisitor != null && sessionVisitor.trim().isNotEmpty) {
        knownTokenKey = PoTokenRequestKey(
          videoId,
          sessionVisitor,
          selectedClient.manifest?.request.cookies != false
              ? requestSession.cookie
              : null,
        );
      }
      if (tokenPlan.tokenRequired &&
          !allowUntokenizedWebPoClient &&
          knownTokenKey != null &&
          requestBudget.isTokenUnavailable(knownTokenKey)) {
        return _ClientAttemptResult(null, null, tokenUnavailable: true);
      }
      final forceTokenizedRequest = useCachedPoToken ||
          (forcePoToken &&
              (tokenPlan.playerBinding != null ||
                  knownTokenKey == null ||
                  !tokenPlan.gvsRequired));
      if ((forceTokenizedRequest || tokenPlan.playerRequired) && tokenPlan.canMint) {
        logD(logger, _TAG, 'tokenized request selected',
            details: {'client': client.clientName});
        return await _tryTokenizedPlayer(
          selectedClient: selectedClient,
          tokenPlan: tokenPlan,
          videoId: videoId,
          playerConfig: playerConfig,
          allowHls: hints.allowHls,
          requestSession: requestSession,
          fallbackFailure: null,
          existingPlayableResponse: null,
          requestBudget: requestBudget,
          prefetchedPoToken: prefetchedPoToken,
        );
      }

      // A GVS-only token never enters the player request, so mint it while
      // that request is in flight.
      PoTokenRequestKey? overlappedMint;
      if (knownTokenKey != null &&
          tokenPlan.canMint &&
          tokenPlan.gvsRequired &&
          !tokenPlan.playerRequired &&
          !allowUntokenizedWebPoClient &&
          !requestBudget.isTokenUnavailable(knownTokenKey) &&
          prefetchedPoToken?.key != knownTokenKey &&
          requestBudget.mintedToken(knownTokenKey) == null) {
        overlappedMint = knownTokenKey;
      }
      if (overlappedMint != null) {
        final prefetch =
            requestBudget.prefetchToken(overlappedMint!, () {
              return _mintToken(overlappedMint!, tokenPlan);
            });
        return await _tryUntokenizedFirst(
          selectedClient,
          tokenPlan,
          videoId,
          playerConfig,
          hints,
          allowUntokenizedWebPoClient,
          requestSession,
          requestBudget,
          prefetch,
          preferPoToken,
        );
      }
      return await _tryUntokenizedFirst(
        selectedClient,
        tokenPlan,
        videoId,
        playerConfig,
        hints,
        allowUntokenizedWebPoClient,
        requestSession,
        requestBudget,
        prefetchedPoToken,
        preferPoToken,
      );
    } on ZoozyCancellationException {
      rethrow;
    } on PlayerRequestBudgetExhaustedException {
      return _ClientAttemptResult(null, null, budgetExhausted: true);
    } catch (e) {
      logW(
        logger,
        _TAG,
        'player request failed',
        details: {
          'client': selectedClient.client.clientName,
          'profilePresent': '${!_isBlank(selectedClient.manifest?.id)}',
          'exceptionType': '${e.runtimeType}',
        },
      );
      return _ClientAttemptResult(null, null, requestFailure: e);
    }
  }

  Future<_ClientAttemptResult> _tryUntokenizedFirst(
    SelectedClient selectedClient,
    _TokenPlan tokenPlan,
    String videoId,
    PlayerConfig playerConfig,
    ContentHints hints,
    bool allowUntokenizedWebPoClient,
    SessionSnapshot requestSession,
    PlayerRequestBudget requestBudget,
    PoTokenPrefetch? prefetchedPoToken,
    bool preferPoToken,
  ) async {
    final client = selectedClient.client;

    Future<PlayerResponseReceipt?> requestWithoutToken(
      SessionSnapshot session, {
      bool repeat = false,
    }) => _requestPlayer(client, videoId, playerConfig.signatureTimestamp, poToken: null, requestSession: session, encryptedHostFlags: playerConfig.encryptedHostFlags, requestBudget: requestBudget, closeConnection: _worksWithAnyVisitor(selectedClient), repeat: repeat);

    // Fast path: try once without PO token first.
    final initialReceipt = (_worksWithAnyVisitor(selectedClient) &&
            !_isBlank(requestSession.visitorData))
        ? await _requestWithAcceptedVisitor(
            client,
            requestSession,
            requestBudget,
            (session, repeat) => requestWithoutToken(session, repeat: repeat),
          )
        : await requestWithoutToken(requestSession);
    if (initialReceipt == null) return _ClientAttemptResult(null, null);
    final initialResponse = initialReceipt.response;
    final initialPlayable = _isPlayable(initialResponse, client, hints.allowHls);
    final initialFailure = toFailure(initialResponse.playabilityStatus);
    if (initialPlayable) {
      if (!tokenPlan.tokenRequired || allowUntokenizedWebPoClient) {
        if (preferPoToken && tokenPlan.canMint) {
          final tokenized = await _tryTokenizedPlayer(
            selectedClient: selectedClient,
            tokenPlan: tokenPlan,
            videoId: videoId,
            playerConfig: playerConfig,
            allowHls: hints.allowHls,
            requestSession: requestSession,
            fallbackFailure: null,
            existingPlayableResponse: initialReceipt,
            requestBudget: requestBudget,
            prefetchedPoToken: prefetchedPoToken,
          );
          if (tokenized.attempt != null) return tokenized;
        }
        if (tokenPlan.canMint && allowUntokenizedWebPoClient) {
          logD(logger, _TAG, 'untokenized response accepted',
              details: {'client': client.clientName});
        }
        return _ClientAttemptResult(
          _ClientAttempt(initialReceipt, usedPoToken: false),
          null,
        );
      }
      logD(logger, _TAG, 'token required for playback stability',
          details: {'client': client.clientName});
    }

    if (!tokenPlan.canMint) {
      return _ClientAttemptResult(null, initialPlayable ? null : initialFailure, tokenUnavailable: initialPlayable, observedResponse: initialResponse);
    }
    // Restricted and uploaded media can return a non-OK
    // response until the same client is retried with a fresh PO token. Keep
    // the historical fast path for ordinary media, but do not stop this
    // client early for the content classes that commonly require
    // authenticated attestation.
    // A GVS-only token with an unchanged visitor would resend the identical
    // request and replay its cached failure.
    final tokenCanChangeRequest = tokenPlan.playerBinding != null ||
        _isBlank(requestSession.visitorData);
    final retryRestrictedWithPoToken = !initialPlayable &&
        tokenCanChangeRequest &&
        (hints.isUploaded == true ||
            requestBudget.withKnownAge(hints).isAgeRestricted == true);
    if (!initialPlayable && !retryRestrictedWithPoToken) {
      logD(logger, _TAG, 'token fetch skipped',
          details: {'client': client.clientName, 'playable': 'false'});
      return _ClientAttemptResult(
        null,
        initialFailure,
        observedResponse: initialResponse,
      );
    }
    if (retryRestrictedWithPoToken) {
      logD(logger, _TAG, 'token fetch retried',
          details: {'client': client.clientName, 'restrictedContent': 'true'});
    }

    return await _tryTokenizedPlayer(
      selectedClient: selectedClient,
      tokenPlan: tokenPlan,
      videoId: videoId,
      playerConfig: playerConfig,
      allowHls: hints.allowHls,
      requestSession: requestSession,
      fallbackFailure: initialPlayable ? null : initialFailure,
      existingPlayableResponse: initialPlayable ? initialReceipt : null,
      requestBudget: requestBudget,
      prefetchedPoToken: prefetchedPoToken,
    );
  }

  /// YouTube refuses these clients on some connections, for any visitor, so
  /// each request closes its connection and a refused one is repeated on
  /// new ones, see [ConnectionRepeats]. When that does not help, the
  /// visitor is at fault, see [TokenlessVisitors].
  Future<PlayerResponseReceipt?> _requestWithAcceptedVisitor(
    YouTubeClient client,
    SessionSnapshot requestSession,
    PlayerRequestBudget requestBudget,
    Future<PlayerResponseReceipt?> Function(SessionSnapshot session, bool repeat)
        request,
  ) async {
    Future<_RefusalResult> answerFor(String visitor) async {
      final session = requestSession.copy(visitorData: visitor);
      var answer = await _runCatchingVisitorRefusal(() => request(session, false));
      if (_receiptIsConnectionRefusal(answer) &&
          requestBudget.mayRepeat(client, visitor)) {
        var repeats = innerTube.connectionRepeats.limit;
        while (repeats > 0 && _receiptIsConnectionRefusal(answer)) {
          repeats--;
          logD(logger, _TAG, 'player request repeated on a new connection',
              details: {'client': client.clientName});
          requestBudget.allowExtraRequest();
          try {
            answer = await _runCatchingVisitorRefusal(() => request(session, true));
          } on ZoozyCancellationException {
            rethrow;
          } catch (_) {
            return answer;
          }
        }
      }
      if (_receiptIsAccepted(answer)) innerTube.connectionRepeats.markAccepted();
      return answer;
    }

    final sessionVisitor = requestSession.visitorData;
    if (sessionVisitor == null) {
      throw StateError('checkNotNull(requestSession.visitorData)');
    }
    final visitor = tokenlessVisitors.visitorFor(sessionVisitor);
    final answer = await answerFor(visitor);
    final refusal = answer.isFailure
        ? 'bad_request'
        : await _visitorRefusal(client, visitor, answer.getOrNull(), requestBudget);
    if (refusal == null) return answer.getOrThrow();
    logD(logger, _TAG, 'visitor refused',
        details: {'client': client.clientName, 'reason': refusal});
    final wasPlayable = answer.getOrNull() != null;
    PlayerResponseReceipt? replaced;
    try {
      replaced = await tokenlessVisitors.replace<PlayerResponseReceipt>(
        visitor,
        (fresh) async {
          requestBudget.allowExtraRequest();
          final freshAnswer = await answerFor(fresh);
          // A video that played for the refused visitor is available, so a
          // refusal here is not about the video.
          if (wasPlayable && _receiptIsConnectionRefusal(freshAnswer)) return null;
          final receipt = freshAnswer.getOrNull();
          if (receipt == null) return null;
          if (await _visitorRefusal(client, fresh, receipt, requestBudget) != null) {
            return null;
          }
          return receipt;
        },
      );
    } on ZoozyCancellationException {
      rethrow;
    } catch (_) {
      // The first answer still counts, whatever happened to the later
      // requests.
      replaced = null;
    }
    logD(
      logger,
      _TAG,
      'visitor replacement',
      details: {
        'client': client.clientName,
        'replaced': '${replaced != null}',
      },
    );
    return replaced ?? answer.getOrThrow();
  }

  bool _receiptIsConnectionRefusal(_RefusalResult answer) =>
      _playabilityIsConnectionRefusal(answer.getOrNull()?.response.playabilityStatus);

  bool _receiptIsAccepted(_RefusalResult answer) =>
      answer.getOrNull()?.response.playabilityStatus.status == 'OK';

  bool _playabilityIsConnectionRefusal(status) =>
      status == null
          ? false
          : status.status == 'UNPLAYABLE' ||
              (status.status == 'LOGIN_REQUIRED' &&
                  !isConfirmedAgeGate(status.status, status.desktopLegacyAgeGateReason));

  /// YouTube answers some refused visitors with HTTP 400. Every other
  /// failure is not about the visitor.
  Future<_RefusalResult> _runCatchingVisitorRefusal(
    Future<PlayerResponseReceipt?> Function() block,
  ) async {
    try {
      return _RefusalResult.success(await block());
    } on InnerTubeHttpException catch (error) {
      if (error.statusCode != 400) rethrow;
      return _RefusalResult.failure(error);
    }
  }

  /// Why this visitor cannot play with [client], or null when it can or the
  /// answer is about the video.
  Future<String?> _visitorRefusal(
    YouTubeClient client,
    String visitor,
    PlayerResponseReceipt? receipt,
    PlayerRequestBudget requestBudget,
  ) async {
    if (receipt == null) {
      return requestBudget.wasAnsweredEmpty(visitor) ? 'empty_response' : null;
    }
    // Direct media of the automatic clients plays to the end for every
    // visitor, so only SABR needs the check.
    if (!client.useSabr ||
        receipt.response.playabilityStatus.status != 'OK' ||
        !tokenlessVisitors.needsCheck(visitor)) {
      return null;
    }
    String? url;
    final formats = receipt.response.streamingData?.adaptiveFormats ?? const [];
    for (final format in formats) {
      if (format.isAudio &&
          (format.contentLength ?? 0) > TOKEN_FREE_MEDIA_BYTES &&
          _isNotBlank(format.url)) {
        url = format.url;
        break;
      }
    }
    if (url == null) return null;
    final status = await withTimeoutOrNull(
      MEDIA_CHECK_TIMEOUT,
      () => innerTube.mediaByteStatus(url!, TOKEN_FREE_MEDIA_BYTES),
    );
    if (status == 206) {
      // HttpStatusCode.PartialContent
      tokenlessVisitors.markChecked(visitor, true);
      return null;
    }
    if (status == 403) {
      // HttpStatusCode.Forbidden
      return 'media_forbidden';
    }
    tokenlessVisitors.markChecked(visitor, false);
    return null;
  }

  Future<PoTokenResult?> _mintToken(
    PoTokenRequestKey key,
    _TokenPlan tokenPlan,
  ) async {
    if (tokenPlan.acceptedKinds == null) {
      return tokenProvider.getPoToken(key.videoId, key.visitorData, key.cookie);
    }
    return tokenProvider.getPoTokenForKinds(key.videoId, key.visitorData, key.cookie, tokenPlan.acceptedKinds!);
  }

  Future<_ClientAttemptResult> _tryTokenizedPlayer({
    required SelectedClient selectedClient,
    required _TokenPlan tokenPlan,
    required String videoId,
    required PlayerConfig playerConfig,
    required bool allowHls,
    required SessionSnapshot requestSession,
    required PlayabilityFailure? fallbackFailure,
    required PlayerResponseReceipt? existingPlayableResponse,
    required PlayerRequestBudget requestBudget,
    PoTokenPrefetch? prefetchedPoToken,
  }) async {
    final client = selectedClient.client;
    final tokenStart = epochMillis();
    SessionSnapshot tokenRequestSession;
    if (_isBlank(requestSession.visitorData)) {
      if (requestBudget.visitorUnavailable) {
        return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
      }
      logD(logger, _TAG, 'visitor data requested',
          details: {'client': client.clientName});
      String? visitorData;
      try {
        final fetchedVisitorData = await withTimeoutOrNull<Object?>(
          requestBudget.timeLeft(Duration(milliseconds: visitorDataFetchTimeoutMs)),
          () => innerTube.fetchFreshVisitorDataFor(requestSession),
          );
      visitorData = fetchedVisitorData as String?;
      } on TimeoutException {
        visitorData = null;
      }
      if (visitorData == null || visitorData.trim().isEmpty) {
        requestBudget.visitorUnavailable = true;
        logD(logger, _TAG, 'visitor data unavailable',
            details: {'client': client.clientName});
        return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
      }
      final withVisitor = innerTube.sessionSnapshotWithVisitorData(requestSession, visitorData);
        if (withVisitor == null) {
          return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
        }
        tokenRequestSession = withVisitor;
    } else {
      tokenRequestSession = requestSession;
    }
    final visitorData = tokenRequestSession.visitorData!;
    final tokenKey = PoTokenRequestKey(
      videoId,
      visitorData,
      selectedClient.manifest?.request.cookies != false
          ? tokenRequestSession.cookie
          : null,
    );
    if (requestBudget.isTokenUnavailable(tokenKey)) {
      return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
    }
    PoTokenResult? token;
    if (requestBudget.mintedToken(tokenKey) != null) {
      token = requestBudget.mintedToken(tokenKey);
    } else {
      try {
        final fetchedToken = await withTimeoutOrNull<Object?>(
          requestBudget.timeLeft(
            Duration(milliseconds: PO_TOKEN_FETCH_TIMEOUT_MS),
          ),
          () async {
            if (prefetchedPoToken?.key == tokenKey) {
              return await prefetchedPoToken!.result;
            }
            return await requestBudget
                .prefetchToken(tokenKey, () => _mintToken(tokenKey, tokenPlan))
                .result;
          },
        );
        token = fetchedToken as PoTokenResult?;
      } on ZoozyCancellationException {
        rethrow;
      } catch (_) {
        token = null;
      }
      if (token != null) {
        requestBudget.rememberToken(tokenKey, token);
      }
    }
    if (innerTube.sessionSnapshot().generation != tokenRequestSession.generation) {
      throw ZoozyCancellationException('InnerTube session changed');
    }
    final tokenElapsed = epochMillis() - tokenStart;
    logD(
      logger,
      _TAG,
      'token fetch completed',
      details: {
        'client': client.clientName,
        'tokenPresent': '${token != null}',
        'elapsedMs': '$tokenElapsed',
      },
    );
    final playerRequestPoToken = tokenPlan.playerBinding != null
        ? (token != null ? _tokenFor(token, tokenPlan.playerBinding!) : null)
        : null;
    final streamingDataPoToken = tokenPlan.gvsBinding != null
        ? (token != null ? _tokenFor(token, tokenPlan.gvsBinding!) : null)
        : null;
    final missingRequiredToken =
        (tokenPlan.playerRequired && _isBlank(playerRequestPoToken)) ||
            (tokenPlan.gvsRequired && _isBlank(streamingDataPoToken));
    final noUsableToken =
        _isBlank(playerRequestPoToken) && _isBlank(streamingDataPoToken);
    if (token == null) {
      requestBudget.markTokenUnavailable(tokenKey);
      return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
    }
    if (token.visitorData != visitorData || missingRequiredToken || noUsableToken) {
      logW(logger, _TAG, 'token binding rejected',
          details: {'client': client.clientName});
      return _ClientAttemptResult(null, fallbackFailure, tokenUnavailable: true);
    }

    if (existingPlayableResponse != null &&
        _isBlank(playerRequestPoToken) &&
        existingPlayableResponse.visitorData == tokenRequestSession.visitorData) {
      return _ClientAttemptResult(_ClientAttempt(existingPlayableResponse, usedPoToken: true, streamingDataPoToken: streamingDataPoToken), null);
    }

    final tokenizedReceipt = await _requestPlayer(
      client,
      videoId,
      playerConfig.signatureTimestamp,
      poToken: playerRequestPoToken,
      requestSession: tokenRequestSession,
      encryptedHostFlags: playerConfig.encryptedHostFlags,
      requestBudget: requestBudget,
    );
    if (tokenizedReceipt == null) {
      return _ClientAttemptResult(null, fallbackFailure);
    }
    final tokenizedResponse = tokenizedReceipt.response;
    if (_isPlayable(tokenizedResponse, client, allowHls)) {
      return _ClientAttemptResult(
        _ClientAttempt(tokenizedReceipt, usedPoToken: !_isBlank(playerRequestPoToken) || !_isBlank(streamingDataPoToken), streamingDataPoToken: streamingDataPoToken),
        null,
      );
    }
    logD(logger, _TAG, 'tokenized response unavailable',
        details: {'client': client.clientName});
    return _ClientAttemptResult(null, toFailure(tokenizedResponse.playabilityStatus), observedResponse: tokenizedResponse);
  }

  Future<PlayerResponseReceipt?> _requestPlayer(
    YouTubeClient client,
    String videoId,
    int? signatureTimestamp, {
    required String? poToken,
    required SessionSnapshot requestSession,
    required String? encryptedHostFlags,
    required PlayerRequestBudget requestBudget,
    String? bearerToken,
    bool closeConnection = false,
    bool repeat = false,
  }) async {
    // Bearer requests are never remembered so the credential cannot outlive
    // its single use.
    PlayerRequestKey? key;
    if (bearerToken == null) {
      key = PlayerRequestKey(
        client: wireIdentity(client),
        videoId: videoId,
        signatureTimestamp: client.useSignatureTimestamp ? signatureTimestamp : null,
        poToken: poToken,
        requestSession: requestSession,
        encryptedHostFlags: client.isEmbedded ? encryptedHostFlags : null,
      );
    }
    if (key != null && !repeat && requestBudget.hasResponse(key)) {
      logD(logger, _TAG, 'player response reused',
          details: {'client': client.clientName});
      return requestBudget.response(key);
    }
    final failed = key == null ? null : requestBudget.failedRequest(key);
    if (failed != null) {
      logD(logger, _TAG, 'player request failure reused',
          details: {'client': client.clientName});
      throw failed;
    }
    requestBudget.consume();
    final timeout =
        requestBudget.timeLeft(Duration(milliseconds: playerRequestTimeoutMs));
    PlayerResponseReceipt? receipt;
    try {
      receipt = await _requestPlayerWithoutTimeout(
        client: client,
        videoId: videoId,
        signatureTimestamp: signatureTimestamp,
        poToken: poToken,
        requestSession: requestSession,
        encryptedHostFlags: encryptedHostFlags,
        bearerToken: bearerToken,
        closeConnection: closeConnection,
        onMissingStatus: () {
          final visitor = requestSession.visitorData;
          if (visitor != null) requestBudget.markAnsweredEmpty(visitor);
        },
      ).timeout(timeout);
    } on TimeoutException {
      // Running out of the extraction's own time is not this client's
      // fault; don't record it as a failure.
      if (timeout < Duration(milliseconds: playerRequestTimeoutMs)) {
        throw PlayerRequestBudgetExhaustedException();
      }
      final failure = _PlayerRequestTimeoutException(
        client.clientName,
        playerRequestTimeoutMs,
      );
      if (key != null) requestBudget.rememberFailure(key, failure);
      throw failure;
    } on ZoozyCancellationException {
      rethrow;
    } on PlayerRequestBudgetExhaustedException {
      rethrow;
    } catch (error) {
      if (key != null) requestBudget.rememberFailure(key, error);
      rethrow;
    }
    final status = receipt?.response.playabilityStatus;
    if (isConfirmedAgeGate(status?.status, status?.desktopLegacyAgeGateReason)) {
      requestBudget.ageRestricted = true;
    }
    if (key != null) requestBudget.remember(key, receipt);
    return receipt;
  }

  Future<PlayerResponseReceipt?> _requestPlayerWithoutTimeout({
    required YouTubeClient client,
    required String videoId,
    required int? signatureTimestamp,
    required String? poToken,
    required SessionSnapshot requestSession,
    required String? encryptedHostFlags,
    String? bearerToken,
    bool closeConnection = false,
    void Function()? onMissingStatus,
  }) async {
    final startTime = epochMillis();
    int? serverEpochSeconds;
    final String payload;
    if (bearerToken != null) {
      final text = await innerTube.playerWithTvBearerSessionBound(client, videoId, signatureTimestamp, requestSession, bearerToken, onServerTime: (epochSeconds) { serverEpochSeconds = epochSeconds; });
      if (text == null) return null;
      payload = text;
    } else {
      // Non-2xx responses throw InnerTubeHttpException before their bodies
      // are read.
      payload = await innerTube.playerTextWithSessionBound(client, videoId, signatureTimestamp, poToken, requestSession, encryptedHostFlags, MAX_PLAYER_RESPONSE_BYTES, closeConnection: closeConnection, onServerTime: (epochSeconds) { serverEpochSeconds = epochSeconds; });
    }
    final receivedAtEpochSeconds = now() ~/ 1000;
    final response = _parsePlayerResponse(
      payload,
      videoId,
      client,
      startTime,
      onMissingStatus ?? () {},
    );
    if (response == null) return null;
    return PlayerResponseReceipt(
      response: response,
      visitorData: requestSession.visitorData,
      receivedAtEpochSeconds: receivedAtEpochSeconds,
      clockAheadSeconds: serverEpochSeconds != null
          ? receivedAtEpochSeconds - serverEpochSeconds!
          : 0,
    );
  }

  PlayerResponse? _parsePlayerResponse(
    String payload,
    String videoId,
    YouTubeClient client,
    int startTime,
    void Function() onMissingStatus,
  ) {
    switch (PlayerResponseJsonScanner.inspect(payload)) {
      case PlayerJsonInspection.UNBOUNDED:
        return null;
      case PlayerJsonInspection.DRM_DETECTED:
        logW(
          logger,
          _TAG,
          'player response rejected',
          details: {'client': client.clientName, 'reason': 'drm'},
        );
        return null;
      case PlayerJsonInspection.CLEAN:
        break;
    }
    Map<String, Object?>? decodedMap;
    PlayerResponse? response;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        decodedMap = decoded.cast<String, Object?>();
        response = PlayerResponse.fromJson(decodedMap);
      }
    } catch (_) {
      response = null;
    }
    if (response == null) {
      final elapsed = epochMillis() - startTime;
      final details = <String, String>{
        'client': client.clientName,
        'httpStatus': '200',
        'elapsedMs': '$elapsed',
      };
      // Classified from the decode error instead of re-parsing the payload
      // into a second, possibly huge, tree. A missing playabilityStatus key
      // is the kotlinx MissingFieldException case.
      if (decodedMap != null && !decodedMap.containsKey('playabilityStatus')) {
        logD(logger, _TAG, 'player response missing status', details: details);
        onMissingStatus();
      } else {
        logW(logger, _TAG, 'player response decode failed', details: details);
      }
      return null;
    }
    if (!_matchesRequestedVideo(response, videoId)) {
      logW(
        logger,
        _TAG,
        'player response rejected',
        details: {'client': client.clientName, 'reason': 'video_identity'},
      );
      return null;
    }

    final elapsed = epochMillis() - startTime;
    final formatCount = (response.streamingData?.formats?.length ?? 0) +
        (response.streamingData?.adaptiveFormats ?? const []).length;
    Map<String, String> transportDiagnostics = const {};
    if (_transportProbeClientNames.contains(client.clientName)) {
      final adaptiveFormats = response.streamingData?.adaptiveFormats ?? const [];
      final progressiveFormats = response.streamingData?.formats ?? const [];
      transportDiagnostics = {
        'adaptiveFormatCount': '${adaptiveFormats.length}',
        'adaptiveDirectCount':
            '${adaptiveFormats.where((it) => _isNotBlank(it.url)).length}',
        'adaptiveCipherCount':
            '${adaptiveFormats.where((it) => _isNotBlank(it.signatureCipher) || _isNotBlank(it.cipher)).length}',
        'progressiveFormatCount': '${progressiveFormats.length}',
        'progressiveDirectCount':
            '${progressiveFormats.where((it) => _isNotBlank(it.url)).length}',
        'progressiveCipherCount':
            '${progressiveFormats.where((it) => _isNotBlank(it.signatureCipher) || _isNotBlank(it.cipher)).length}',
        'hlsPresent': '${_isNotBlank(response.streamingData?.hlsManifestUrl)}',
        'dashPresent': '${_isNotBlank(response.streamingData?.dashManifestUrl)}',
        'sabrPresent':
            '${_isNotBlank(response.streamingData?.serverAbrStreamingUrl)}',
        'sabrConfigPresent':
            '${_isNotBlank(response.playerConfig?.mediaCommonConfig?.mediaUstreamerRequestConfig?.videoPlaybackUstreamerConfig)}',
      };
    }
    logD(
      logger,
      _TAG,
      'player response decoded',
      details: {
        'client': client.clientName,
        'streamingPresent': '${response.streamingData != null}',
        'formatCount': '$formatCount',
        'elapsedMs': '$elapsed',
        ...transportDiagnostics,
      },
    );
    if (formatCount > MAX_PLAYER_FORMATS) return null;
    return response;
  }

  void _recordFailure(
    String clientId,
    ClientFailureKind kind,
    ClientHealthScope scope,
    int generation,
  ) {
    final monitor = clientHealthMonitor;
    if (monitor is InMemoryClientHealthMonitor) {
      monitor.recordFailureWithGeneration(clientId, kind, scope, generation);
    } else if (innerTube.sessionSnapshot().generation == generation) {
      monitor.recordFailure(clientId, kind, scope);
    }
  }

  bool _matchesRequestedVideo(PlayerResponse response, String videoId) {
    final responseVideoId = response.videoDetails?.videoId;
    if (responseVideoId == null || responseVideoId.trim().isEmpty) return true;
    return responseVideoId == videoId;
  }

  bool _isPlayable(
    PlayerResponse response,
    YouTubeClient client,
    bool allowHls,
  ) {
    final statusOk =
        response.playabilityStatus.status == 'OK' || client.skipPlayerResponseValidation;
    if (!statusOk) return false;
    if (client.useSabr) {
      return _hasUsableSabrAudio(response) ||
          (allowHls && offersLiveOnlyAsPlaylist(response));
    }
    final manifest = PlaybackClientCatalog.findManifest(client);
    if (manifest?.isProgressiveOnly() == true) {
      return _hasPlaybackReadyProgressiveAudio(response);
    }
    return _hasUsableAudioFormat(response) ||
        (allowHls && _isNotBlank(response.streamingData?.hlsManifestUrl));
  }

  bool _hasUsableSabrAudio(PlayerResponse response) =>
      hasSabrBootstrapPrerequisites(response);

  bool _hasUsableSabrVideo(
    PlayerResponse response,
    bool allowWebmVideo,
  ) {
    final streamingData = response.streamingData;
    if (streamingData == null) return false;
    final allFormats = [
      ...(streamingData.formats ?? const []),
      ...streamingData.adaptiveFormats,
    ];
    return allFormats.any((format) {
      return format.width != null &&
          (format.height ?? 0) > 0 &&
          format.itag > 0 &&
          ((int.tryParse(format.lastModified ?? '') ?? 0) > 0) &&
          (allowWebmVideo ||
              !format.mimeType.toLowerCase().contains('webm'));
    });
  }

  bool _hasUsableAudioFormat(PlayerResponse response) {
    final streamingData = response.streamingData;
    if (streamingData == null) return false;
    final allFormats = [
      ...(streamingData.formats ?? const []),
      ...streamingData.adaptiveFormats,
    ];
    return allFormats.any((format) {
      return format.isAudio &&
          (_isNotBlank(format.url) ||
              _isNotBlank(format.signatureCipher) ||
              _isNotBlank(format.cipher));
    });
  }

  bool _hasPlaybackReadyProgressiveAudio(PlayerResponse response) =>
      (response.streamingData?.formats ?? const []).any((format) =>
          carriesProgressiveAudio(format) &&
          format.url != null &&
          !_hasNParameter(format.url!));

  bool _hasUsableVideoTransport(
    PlayerResponse response,
    bool useSabr,
    ContentHints hints,
  ) {
    if (useSabr) {
      return _hasUsableSabrVideo(response, hints.allowWebmVideo) ||
          (hints.allowHls && offersLiveOnlyAsPlaylist(response));
    }
    final streamingData = response.streamingData;
    if (streamingData == null) return false;
    if (hints.allowHls && _isNotBlank(streamingData.hlsManifestUrl)) return true;
    final allFormats = [
      ...(streamingData.formats ?? const []),
      ...streamingData.adaptiveFormats,
    ];
    return allFormats.any((format) {
      return format.width != null &&
          (format.height ?? 0) > 0 &&
          (hints.allowWebmVideo ||
              !format.mimeType.toLowerCase().contains('webm')) &&
          (_isNotBlank(format.url) ||
              _isNotBlank(format.signatureCipher) ||
              _isNotBlank(format.cipher));
    });
  }

  bool _hasPlaybackReadyDirectAudioUrl(PlayerResponse response) {
    final streamingData = response.streamingData;
    if (streamingData == null) return false;
    final allFormats = [
      ...(streamingData.formats ?? const []),
      ...streamingData.adaptiveFormats,
    ];
    return allFormats.any((format) {
      final url = format.url;
      return format.isAudio && _isNotBlank(url) && !_hasNParameter(url!);
    });
  }

  bool _hasPlaybackReadyDirectVideoUrl(
    PlayerResponse response,
    bool allowWebmVideo,
  ) {
    final streamingData = response.streamingData;
    if (streamingData == null) return false;
    final allFormats = [
      ...(streamingData.formats ?? const []),
      ...streamingData.adaptiveFormats,
    ];
    return allFormats.any((format) {
      final url = format.url;
      return format.width != null &&
          (format.height ?? 0) > 0 &&
          (allowWebmVideo ||
              !format.mimeType.toLowerCase().contains('webm')) &&
          _isNotBlank(url) &&
          !_hasNParameter(url!);
    });
  }

  bool _hasNParameter(String url) => _nParameterRegex.hasMatch(url);

  SelectedClient _withPlayerConfigVersion(
    SelectedClient selected,
    PlayerConfig playerConfig,
  ) {
    final liveVersion = playerConfig.clientVersion;
    if (liveVersion == null || liveVersion.trim().isEmpty) return selected;
    if (!_dynamicWebVersionClientNames.contains(selected.client.clientName) ||
        selected.client.clientVersion == liveVersion) {
      return selected;
    }
    return selected.copy(
      client: selected.client.copy(clientVersion: liveVersion),
    );
  }

  bool _isExcluded(
    SelectedClient selected,
    Set<String> excludedClients, {
    required bool premiumEntitlement,
  }) {
    if (excludedClients.contains(selected.client.clientName)) return true;
    final noPoExcluded = _profileIds(selected, false)
        .any((it) => excludedClients.contains(it));
    final poExcluded = _profileIds(selected, true)
        .any((it) => excludedClients.contains(it));
    return (noPoExcluded && poExcluded) ||
        (!_canUsePoTokens(selected) && noPoExcluded) ||
        (_requiresPoTokens(selected, premiumEntitlement) && poExcluded);
  }

  Set<String> _profileIds(SelectedClient selected, bool usedPoToken) {
    final manifest = selected.manifest;
    if (manifest != null) {
      return PlaybackClientCatalog.profileIds(manifest, usedPoToken);
    }
    return {_legacyProfileId(selected.client, usedPoToken)};
  }

  String _profileId(SelectedClient selected, bool usedPoToken) {
    final manifest = selected.manifest;
    if (manifest != null) {
      return '${manifest.id}__${usedPoToken ? 'po' : 'nopo'}';
    }
    return _legacyProfileId(selected.client, usedPoToken);
  }

  /// Sends neither an account nor a PO token, so nothing ties its requests
  /// to the session's visitor.
  bool _worksWithAnyVisitor(SelectedClient selected) =>
      selected.manifest?.isAnonymousAndTokenless() == true;

  bool _canUsePoTokens(SelectedClient selected, [bool premiumEntitlement = false]) =>
      _tokenPlan(selected, premiumEntitlement).canMint;

  bool _requiresPoTokens(SelectedClient selected, bool premiumEntitlement) =>
      _tokenPlan(selected, premiumEntitlement).tokenRequired;

  bool _hasUsablePremiumEntitlement(
    SelectedClient selected,
    bool authenticated,
    bool premium,
  ) =>
      premium && authenticated && selected.client.loginSupported;

  bool _allowsUntokenizedPlayback(
    SelectedClient selected, {
    required bool authenticated,
    required bool premiumEntitlement,
  }) {
    if (selected.reasons.contains('manual override') &&
        !_canUsePoTokens(selected)) {
      return true;
    }
    final manifest = selected.manifest;
    if (manifest != null) {
      return _isSatisfiedByPremium(manifest.poTokens.player, premiumEntitlement) &&
          _isSatisfiedByPremium(manifest.poTokens.gvs, premiumEntitlement);
    }
    return !selected.client.useWebPoTokens || authenticated;
  }

  _TokenPlan _tokenPlan(SelectedClient selected, [bool premiumEntitlement = false]) {
    final declaredManifest = selected.manifest;
    if (declaredManifest == null) {
      return _TokenPlan(
        playerBinding:
            selected.client.useWebPoTokens ? selected.client.poTokenBinding : null,
        gvsBinding:
            selected.client.useWebPoTokens ? PoTokenBinding.VIDEO_ID : null,
        playerRequired: selected.client.requirePoToken,
        gvsRequired: selected.client.useWebPoTokens,
        acceptedKinds: null,
      );
    }

    PoTokenBinding? compatibleBinding(PoTokenRule rule) {
      if (rule.requirement == PoTokenRequirement.NONE) return null;
      if (!rule.providers
          .any((provider) => tokenProvider.capabilities.providers.contains(provider))) {
        return null;
      }
      return rule.binding;
    }

    final gvsBinding = compatibleBinding(declaredManifest.poTokens.gvs);
    return _TokenPlan(
      playerBinding: compatibleBinding(declaredManifest.poTokens.player),
      gvsBinding: gvsBinding,
      playerRequired:
          !_isSatisfiedByPremium(declaredManifest.poTokens.player, premiumEntitlement),
      gvsRequired:
          !_isSatisfiedByPremium(declaredManifest.poTokens.gvs, premiumEntitlement),
      // One mint supplies both tokens, and media servers are the stricter
      // side.
      acceptedKinds: (gvsBinding != null
              ? declaredManifest.poTokens.gvs
              : declaredManifest.poTokens.player)
          .providers,
    );
  }

  bool _isSatisfiedByPremium(PoTokenRule rule, bool premiumEntitlement) =>
      rule.requirement != PoTokenRequirement.REQUIRED ||
      (premiumEntitlement && rule.premiumMayBypass);

  String _tokenFor(PoTokenResult token, PoTokenBinding binding) {
    switch (binding) {
      case PoTokenBinding.VIDEO_ID:
        return token.streamingDataToken;
      case PoTokenBinding.VISITOR_DATA:
        return token.playerRequestToken;
    }
  }

  String _legacyProfileId(YouTubeClient client, bool usedPoToken) {
    final base = StringBuffer()
      ..write(client.clientName)
      ..write('_')
      ..write(client.friendlyName ?? client.clientVersion);
    if (client.isEmbedded) base.write('_embedded');
    final safeBase =
        base.toString().replaceAll(_unsafeProfileCharacters, '_');
    return '${safeBase}_${usedPoToken ? 'po' : 'nopo'}';
  }

  String _responseTransportOutcome(PlayerResponse response) {
    final adaptiveFormats = response.streamingData?.adaptiveFormats ?? const [];
    final progressiveFormats = response.streamingData?.formats ?? const [];
    final buffer = StringBuffer()
      ..write('response_shape:')
      ..write('adaptive_direct=')
      ..write(adaptiveFormats.any((it) => _isNotBlank(it.url)) ? 'present' : 'absent')
      ..write(',adaptive_cipher=')
      ..write(
        adaptiveFormats.any(
                (it) => _isNotBlank(it.signatureCipher) || _isNotBlank(it.cipher))
            ? 'present'
            : 'absent',
      )
      ..write(',progressive_direct=')
      ..write(progressiveFormats.any((it) => _isNotBlank(it.url)) ? 'present' : 'absent')
      ..write(',progressive_cipher=')
      ..write(
        progressiveFormats.any(
                (it) => _isNotBlank(it.signatureCipher) || _isNotBlank(it.cipher))
            ? 'present'
            : 'absent',
      )
      ..write(',hls=')
      ..write(_isNotBlank(response.streamingData?.hlsManifestUrl) ? 'present' : 'absent')
      ..write(',dash=')
      ..write(_isNotBlank(response.streamingData?.dashManifestUrl) ? 'present' : 'absent')
      ..write(',sabr=')
      ..write(_isNotBlank(response.streamingData?.serverAbrStreamingUrl) ? 'present' : 'absent');
    return buffer.toString();
  }
}

class _TokenPlan {
  final PoTokenBinding? playerBinding;
  final PoTokenBinding? gvsBinding;
  final bool playerRequired;
  final bool gvsRequired;

  /// Null when a host strategy selected a client without a manifest, so
  /// nothing limits the kinds.
  final Set<PoTokenProviderKind>? acceptedKinds;

  const _TokenPlan({
    required this.playerBinding,
    required this.gvsBinding,
    required this.playerRequired,
    required this.gvsRequired,
    required this.acceptedKinds,
  });

  bool get canMint => playerBinding != null || gvsBinding != null;

  bool get tokenRequired => playerRequired || gvsRequired;
}

class _ClientAttempt {
  final PlayerResponseReceipt receipt;
  final bool usedPoToken;
  final String? streamingDataPoToken;

  const _ClientAttempt(this.receipt, {required this.usedPoToken, this.streamingDataPoToken});

  PlayerResponse get response => receipt.response;
}

class _ClientAttemptResult {
  final _ClientAttempt? attempt;
  final PlayabilityFailure? failure;
  final Object? requestFailure;
  final bool budgetExhausted;
  final bool tokenUnavailable;
  final PlayerResponse? observedResponse;

  const _ClientAttemptResult(
    this.attempt,
    this.failure, {
    this.requestFailure,
    this.budgetExhausted = false,
    this.tokenUnavailable = false,
    this.observedResponse,
  });
}

class _PlayerRequestTimeoutException implements Exception {
  final String message;

  _PlayerRequestTimeoutException(String clientName, int timeoutMs)
      : message = 'Player request for $clientName exceeded ${timeoutMs}ms';

  @override
  String toString() => message;
}

class _RefusalResult {
  final PlayerResponseReceipt? value;
  final InnerTubeHttpException? failure;

  _RefusalResult.success(this.value) : failure = null;

  _RefusalResult.failure(this.failure) : value = null;

  bool get isFailure => failure != null;

  PlayerResponseReceipt? getOrNull() => isFailure ? null : value;

  PlayerResponseReceipt getOrThrow() {
    if (failure != null) throw failure!;
    return value!;
  }
}

bool _isNotBlank(String? value) => value != null && value.trim().isNotEmpty;

bool _isBlank(String? value) => value == null || value.trim().isEmpty;

/// Drops fields that only steer local transport/token policy, so profiles
/// such as WEB_REMIX and WEB_REMIX_SABR share one identical untokenized
/// request. Each caller still applies its own transport and token checks.
///
/// The Kotlin original writes `client.copy(...)`; this port rebuilds the
/// client directly so the null/`false` overrides cannot be dropped by a
/// `copy` implementation that ignores explicit nulls.
YouTubeClient wireIdentity(YouTubeClient client) => YouTubeClient(
      clientName: client.clientName,
      clientVersion: client.clientVersion,
      clientId: client.clientId,
      userAgent: client.userAgent,
      osName: client.osName,
      osVersion: client.osVersion,
      deviceMake: client.deviceMake,
      deviceModel: client.deviceModel,
      androidSdkVersion: client.androidSdkVersion,
      platform: client.platform,
      buildId: client.buildId,
      cronetVersion: client.cronetVersion,
      packageName: client.packageName,
      friendlyName: null,
      loginSupported: client.loginSupported,
      loginRequired: client.loginRequired,
      useSignatureTimestamp: client.useSignatureTimestamp,
      isEmbedded: client.isEmbedded,
      useWebPoTokens: false,
      requirePoToken: false,
      poTokenBinding: PoTokenBinding.VIDEO_ID,
      includeUserAgentInContext: client.includeUserAgentInContext,
      useSabr: false,
      useMusicPlayerEndpoint: client.useMusicPlayerEndpoint,
      skipPlayerResponseValidation: false,
    );

/// Every input that can change a non-bearer player response.
class PlayerRequestKey {
  final YouTubeClient client;
  final String videoId;
  final int? signatureTimestamp;
  final String? poToken;
  final SessionSnapshot requestSession;
  final String? encryptedHostFlags;

  PlayerRequestKey({
    required this.client,
    required this.videoId,
    required this.signatureTimestamp,
    required this.poToken,
    required this.requestSession,
    required this.encryptedHostFlags,
  });

  @override
  bool operator ==(Object other) =>
      other is PlayerRequestKey &&
      other.client == client &&
      other.videoId == videoId &&
      other.signatureTimestamp == signatureTimestamp &&
      other.poToken == poToken &&
      other.requestSession == requestSession &&
      other.encryptedHostFlags == encryptedHostFlags;

  @override
  int get hashCode =>
      Object.hash(client, videoId, signatureTimestamp, poToken, requestSession,
          encryptedHostFlags);

  @override
  String toString() => 'PlayerRequestKey(client=${client.clientName})';
}

/// Metadata from the request that produced this response, retained across
/// extraction passes.
class PlayerResponseReceipt {
  final PlayerResponse response;
  final String? visitorData;
  final int receivedAtEpochSeconds;

  /// How far this device's clock runs ahead of the server's, negative when
  /// it runs behind.
  final int clockAheadSeconds;

  PlayerResponseReceipt({
    required this.response,
    required this.visitorData,
    required this.receivedAtEpochSeconds,
    this.clockAheadSeconds = 0,
  });

  @override
  String toString() =>
      'PlayerResponseReceipt(receivedAtEpochSeconds=$receivedAtEpochSeconds)';
}

/// Per-extraction player-request budget. It also remembers each response, so
/// the config-free, cached-config, fresh-config and cookie passes of one
/// extraction never resend an identical request. Request failures are not
/// remembered because they are usually transient.
///
/// The Kotlin `AtomicInt`/`TimeSource.Monotonic` state maps to plain fields
/// and `monotonicMillis()` integers on Dart's single event loop.
class PlayerRequestBudget {
  // Per-stage timeouts (player, visitor, token, media probe) otherwise stack
  // across clients and config passes.
  final int _deadlineMs;
  final bool _mayMintTokens;

  PlayerRequestBudget(
    int initial, {
    Duration totalTime = DEFAULT_EXTRACTION_TIME_BUDGET,
    bool mayMintTokens = true,
  })  : _deadlineMs = monotonicMillis() + totalTime.inMilliseconds,
        _mayMintTokens = mayMintTokens,
        _remainingCount = initial {
    if (initial <= 0) {
      throw ArgumentError('Player request budget must be positive');
    }
  }

  /// [limit] clamped to the time left in this extraction; throws once that
  /// time is spent.
  Duration timeLeft(Duration limit) =>
      timeLeftOrNull(limit) ?? (throw PlayerRequestBudgetExhaustedException());

  Duration? timeLeftOrNull(Duration limit) {
    final left = _deadlineMs - monotonicMillis();
    if (left <= 0) return null;
    final leftDuration = Duration(milliseconds: left);
    return limit < leftDuration ? limit : leftDuration;
  }

  Future<T> withinTime<T>(Future<T> Function() block) async {
    final left = timeLeft(_infinite);
    final box =
        await withTimeoutOrNull(left, () async => _Box<T>(await block()));
    if (box == null) throw PlayerRequestBudgetExhaustedException();
    timeLeft(_infinite);
    return box.value;
  }

  static const Duration _infinite = Duration(days: 36500);

  TaskScope? _tokenScope;
  final Map<PoTokenRequestKey, PoTokenPrefetch> _inFlightTokens = {};

  Future<T> withTokenScope<T>(Future<T> Function() block) async {
    if (_tokenScope != null) return block();
    final scope = TaskScope();
    _tokenScope = scope;
    try {
      scope.ensureActive();
      return await block();
    } finally {
      for (final prefetch in _inFlightTokens.values) {
        prefetch.cancel();
      }
      _inFlightTokens.clear();
      _tokenScope = null;
    }
  }

  PoTokenPrefetch prefetchToken(
    PoTokenRequestKey key,
    Future<PoTokenResult?> Function() mint,
  ) =>
      _inFlightTokens.putIfAbsent(key, () {
        final scope = _tokenScope;
        if (scope == null) {
          throw StateError('Token scope is not active');
        }
        return PoTokenPrefetch(key, () async {
          scope.ensureActive();
          try {
            final fetched = await withTimeoutOrNull<Object?>(
              timeLeft(const Duration(seconds: 18)),
              mint,
            );
            return fetched as PoTokenResult?;
          } on ZoozyCancellationException {
            rethrow;
          } catch (_) {
            return null;
          }
        });
      });

  bool ageRestricted = false;

  ContentHints withKnownAge(ContentHints hints) =>
      ageRestricted ? hints.copy(isAgeRestricted: true) : hints;

  final Map<PlayerRequestKey, PlayerResponseReceipt?> _responses = {};
  final Map<PlayerRequestKey, Object> _failedRequests = {};
  final Set<(String, String)> _healthReports = {};
  final Set<String> _visitorsAnsweredEmpty = {};
  final Set<(YouTubeClient, String)> _repeatedRequests = {};
  final Set<PoTokenRequestKey> _unavailableTokens = {};
  final Map<PoTokenRequestKey, PoTokenResult> _mintedTokens = {};

  /// Set once visitor bootstrap fails, so later tokenized clients in this
  /// extraction do not repeat it.
  bool visitorUnavailable = false;

  /// True once per client and visitor, so later passes keep the repeated
  /// answer.
  bool mayRepeat(YouTubeClient client, String visitor) =>
      _repeatedRequests.add((client, visitor));

  /// YouTube answered this visitor without even a playability status.
  bool wasAnsweredEmpty(String visitor) =>
      _visitorsAnsweredEmpty.contains(visitor);

  void markAnsweredEmpty(String visitor) {
    _visitorsAnsweredEmpty.add(visitor);
  }

  bool isTokenUnavailable(PoTokenRequestKey key) =>
      !_mayMintTokens || _unavailableTokens.contains(key);

  /// Extraction-local: a minted token is reused by later clients with the
  /// same video/visitor/cookie binding.
  PoTokenResult? mintedToken(PoTokenRequestKey key) => _mintedTokens[key];

  void rememberToken(PoTokenRequestKey key, PoTokenResult token) {
    _mintedTokens[key] = token;
  }

  void markTokenUnavailable(PoTokenRequestKey key) {
    _unavailableTokens.add(key);
  }

  bool hasResponse(PlayerRequestKey key) => _responses.containsKey(key);

  PlayerResponseReceipt? response(PlayerRequestKey key) => _responses[key];

  void remember(PlayerRequestKey key, PlayerResponseReceipt? response) {
    _responses[key] = response;
  }

  Object? failedRequest(PlayerRequestKey key) => _failedRequests[key];

  void rememberFailure(PlayerRequestKey key, Object failure) {
    _failedRequests[key] = failure;
  }

  /// The Kotlin return type is `StreamResolveException.Reason?`; it is kept
  /// untyped here because the reason enum lives in another module's port.
  Object? terminalFailureReason() {
    if (_failedRequests.isNotEmpty) return null;
    final reasons = _responses.values
        .map((receipt) =>
            receipt == null ? null : terminalReason(toFailure(receipt.response.playabilityStatus)))
        .toList();
    if (reasons.isEmpty) return null;
    final first = reasons.first;
    if (first == null) return null;
    return reasons.every((it) => it == first) ? first : null;
  }

  bool firstHealthReport(String manifestId, String outcome) =>
      _healthReports.add((manifestId, outcome));

  int _remainingCount;

  /// Requests still allowed; zero once the extraction's time is spent, so
  /// later passes stop early.
  int get remaining =>
      monotonicMillis() < _deadlineMs ? _remainingCount : 0;

  void limitRemainingTo(int limit) {
    if (limit < 0) {
      throw ArgumentError('Player request limit must not be negative');
    }
    if (_remainingCount > limit) _remainingCount = limit;
  }

  /// For a repeated request that must not count against the clients still
  /// to try.
  void allowExtraRequest() {
    _remainingCount += 1;
  }

  void consume() {
    timeLeft(_infinite);
    if (_remainingCount <= 0) throw PlayerRequestBudgetExhaustedException();
    _remainingCount -= 1;
  }
}

class PlayerRequestBudgetExhaustedException implements Exception {
  @override
  String toString() => 'PlayerRequestBudgetExhaustedException';
}

class PoTokenRequestKey {
  final String videoId;
  final String visitorData;
  final String? cookie;

  const PoTokenRequestKey(this.videoId, this.visitorData, this.cookie);

  @override
  bool operator ==(Object other) =>
      other is PoTokenRequestKey &&
      other.videoId == videoId &&
      other.visitorData == visitorData &&
      other.cookie == cookie;

  @override
  int get hashCode => Object.hash(videoId, visitorData, cookie);

  @override
  String toString() => 'PoTokenRequestKey(redacted)';
}

/// The Kotlin class wraps a `Deferred<PoTokenResult?>` started lazily inside
/// the budget's token scope; the Dart port lazily starts a future on first
/// access of [result], and [cancel] settles it with a
/// [ZoozyCancellationException] the way `Deferred.cancel` does.
class PoTokenPrefetch {
  final PoTokenRequestKey key;
  final Future<PoTokenResult?> Function() _mint;

  PoTokenPrefetch(this.key, this._mint);

  Completer<PoTokenResult?>? _completer;
  bool _cancelled = false;

  Future<PoTokenResult?> get result {
    final existing = _completer;
    if (existing != null) return existing.future;
    if (_cancelled) {
      return Future<PoTokenResult?>.error(
        ZoozyCancellationException('Po token prefetch cancelled'),
      );
    }
    final completer = Completer<PoTokenResult?>();
    _completer = completer;
    Future.sync(_mint)
        .then(completer.complete)
        .catchError((Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    });
    return completer.future;
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final completer = _completer;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        ZoozyCancellationException('Po token prefetch cancelled'),
      );
    }
  }
}

class _Box<T> {
  final T value;

  const _Box(this.value);
}

const Duration DEFAULT_EXTRACTION_TIME_BUDGET = Duration(seconds: 30);
