/// Port of `extraction/strategy/ContentAwareFallbackStrategy.kt`.
library;

import '../../extraction_models.dart';
import '../../inner_tube_extractor.dart';
import '../../models/youtube_client.dart';
import '../../utils/iterable.dart';
import 'client_fallback_strategy.dart';
import 'client_health_tracker.dart';
import 'playback_client_catalog.dart';
import 'playback_client_manifest.dart';

class ContentAwareFallbackStrategy extends ClientFallbackStrategy {
  final ClientHealthMonitor healthMonitor;

  /// The Kotlin constructor also takes a `catalog: PlaybackClientCatalog`
  /// defaulting to the `PlaybackClientCatalog` object; the Dart port makes
  /// every catalog member static, so the parameter has no instance to carry
  /// and the static catalog is used directly.
  ContentAwareFallbackStrategy({
    ClientHealthMonitor? healthMonitor,
  }) : healthMonitor = healthMonitor ?? ClientHealthMonitor.NONE;

  /// Resolves only clients that are usable with conservative, signed-out
  /// runtime capabilities. Call [selectClients] when authentication, token
  /// providers, or platform runtimes are available.
  @override
  List<YouTubeClient> resolveClients(ContentHints hints) =>
      selectClients(
        ClientSelectionRequest(
          hints: hints,
          authenticated: false,
          premium: hints.premium,
          javaScriptRuntimeAvailable: false,
          webViewAvailable: false,
        ),
      )
          .candidates
          .map((selected) => selected.client)
          .toList();

  @override
  ClientSelectionResult selectClients(ClientSelectionRequest request) =>
      selectClientsInternal(request, premiumHighQuality: false);

  bool includesVisitorBackedLegacy(Set<String> excludedClients) {
    final option = PlaybackClientCatalog.find('VISIONOS_0_1');
    if (option == null) return false;
    final manifest = option.manifest;
    return manifest.selectionMode == ClientSelectionMode.PROBE_ONLY &&
        !_isManifestExcluded(manifest, excludedClients, const {},
            premiumEntitlement: false);
  }

  ClientSelectionResult selectClientsInternal(
    ClientSelectionRequest request, {
    required bool premiumHighQuality,
    bool visitorDataAvailable = false,
  }) {
    final rejected = <RejectedClient>[];
    final overrideId = request.hints.playbackClientOverrideId;
    if (overrideId != null) {
      final option = PlaybackClientCatalog.find(overrideId);
      if (option == null) {
        return const ClientSelectionResult(candidates: []);
      }
      final rejectionReasons = _hardRejectionReasons(
        option.manifest,
        request,
        checkContentSupport: false,
      );
      if (!_isManifestExcluded(
        option.manifest,
        request.excludedClients,
        request.availablePoTokenProviders,
        premiumEntitlement: _hasUsablePremiumEntitlement(option.manifest, request),
      )) {
        return ClientSelectionResult(
          candidates: [
            SelectedClient(
              client: option.client,
              manifest: option.manifest,
              score: 0x7FFFFFFFFFFFFFFF,
              reasons: [
                'manual override',
                ...rejectionReasons.map((it) => 'ignored: $it'),
              ],
            ),
          ],
        );
      }
      return ClientSelectionResult(
        candidates: const [],
        rejected: [
          RejectedClient(
            option.manifest,
            rejectionReasons.isEmpty
                ? const ['manual override recently failed']
                : rejectionReasons,
          ),
        ],
      );
    }

    final candidates = <SelectedClient>[];
    final healthDemoted = <String>{};
    final visitorBackedOption = PlaybackClientCatalog.find('VISIONOS_0_1');
    final visitorBackedLegacy = visitorDataAvailable &&
            visitorBackedOption != null &&
            visitorBackedOption.manifest.selectionMode ==
                ClientSelectionMode.PROBE_ONLY
        ? visitorBackedOption.manifest
        : null;
    for (final manifest
        in [...PlaybackClientCatalog.automaticManifests, if (visitorBackedLegacy != null) visitorBackedLegacy]) {
      if (_isManifestExcluded(
        manifest,
        request.excludedClients,
        request.availablePoTokenProviders,
        premiumEntitlement: _hasUsablePremiumEntitlement(manifest, request),
      )) {
        continue;
      }
      final rejectionReasons = _hardRejectionReasons(manifest, request);
      if (rejectionReasons.isNotEmpty) {
        rejected.add(RejectedClient(manifest, rejectionReasons));
        continue;
      }

      final scored = _score(manifest, request);
      final score = scored.score;
      final reasons = scored.reasons;
      final health = scored.health;
      if (health <= _healthDemotionThreshold) healthDemoted.add(manifest.id);
      candidates.add(SelectedClient(
        client: manifest.client,
        manifest: manifest,
        score: score,
        reasons: reasons,
      ));
    }

    final orderedCandidates = [...candidates]..sort((a, b) {
        int compareBy(SelectedClient it) {
          switch (request.transportPreference) {
            case PlaybackTransportPreference.AUTO:
              // Repeatedly failing clients go behind every healthy transport
              // instead of only losing points.
              if (healthDemoted.contains(it.manifest?.id)) return 4;
              // Muxed progressive audio is the lowest quality; keep it as
              // the last healthy fallback.
              if (it.manifest?.isProgressiveOnly() == true) return 3;
              // Tokenless gated SABR stops at ~50s with
              // ATTESTATION_REQUIRED (live 2026-10-21); keep token-backed
              // direct audio first.
              if (it.client.useSabr) return 2;
              if (request.hints.isKidsContent == true &&
                  _kidsClients.contains(it.client)) {
                return 0;
              }
              return 1;
            case PlaybackTransportPreference.SABR:
              if (it.client.useSabr) return 0;
              if (it.manifest?.isProgressiveOnly() == true) return 2;
              return 1;
            default:
              return 0;
          }
        }

        final primary = compareBy(a).compareTo(compareBy(b));
        if (primary != 0) return primary;

        // Only Premium gains quality from cookies; cookie-less clients start
        // video several times faster.
        int premiumRank(SelectedClient it) =>
            request.authenticated &&
                    request.premium &&
                    (premiumHighQuality || request.hints.wantVideo) &&
                    request.hints.isKidsContent != true &&
                    it.manifest?.authentication == AuthenticationPolicy.UNSUPPORTED
                ? 1
                : 0;

        final secondary = premiumRank(a).compareTo(premiumRank(b));
        if (secondary != 0) return secondary;

        final tertiary = b.score.compareTo(a.score);
        if (tertiary != 0) return tertiary;

        final ida = a.manifest?.id;
        final idb = b.manifest?.id;
        if (ida == idb) return 0;
        if (ida == null) return -1;
        if (idb == null) return 1;
        return ida.compareTo(idb);
      });
    return ClientSelectionResult(
      candidates: orderedCandidates,
      rejected: rejected
          .distinctBy((it) => it.manifest.id)
          .toList()
        ..sort((a, b) => a.manifest.id.compareTo(b.manifest.id)),
    );
  }

  static final Set<YouTubeClient> _kidsClients = {
    YouTubeClient.ANDROID_KIDS,
    YouTubeClient.WEB_KIDS,
  };

  List<String> _hardRejectionReasons(
    PlaybackClientManifest manifest,
    ClientSelectionRequest request, {
    bool checkContentSupport = true,
  }) {
    final reasons = <String>[];
    void add(String reason) => reasons.add(reason);

    if (manifest.lifecycle == ClientLifecycle.BROKEN) {
      add('client marked broken');
    }
    if (manifest.authentication == AuthenticationPolicy.REQUIRED &&
        !request.authenticated) {
      add('login required');
    }
    if (request.hints.isUploaded == true && !request.authenticated) {
      add('uploads require login');
    }

    final contentSupport = manifest.content.supportFor(request.hints);
    if (checkContentSupport && contentSupport == CapabilitySupport.UNSUPPORTED) {
      add('content type unsupported');
    }
    if (checkContentSupport &&
        manifest.id == 'VISIONOS_0_1' &&
        (request.hints.wantVideo || contentSupport != CapabilitySupport.SUPPORTED)) {
      add('legacy direct playback verified for normal and explicit audio only');
    }
    if (request.hints.wantVideo &&
        !manifest.transports
            .any((it) => it == PlaybackTransport.DIRECT || it == PlaybackTransport.SABR)) {
      add('transport cannot satisfy video request');
    }

    if (!manifest.transports.any((transport) {
      switch (transport) {
        case PlaybackTransport.SABR:
          return request.hints.allowSabr;
        case PlaybackTransport.HLS:
          return request.hints.allowHls;
        case PlaybackTransport.DIRECT:
        case PlaybackTransport.DASH:
          return request.hints.allowBoundedRange ||
              !requiresBoundedMediaRange(manifest.client.clientName);
        case PlaybackTransport.PROGRESSIVE:
          return request.hints.allowProgressive && !request.hints.wantVideo;
      }
    })) {
      add('available transports disabled');
    }

    if (!request.javaScriptRuntimeAvailable &&
        manifest.request.signatureCipher == JavaScriptRequirement.REQUIRED) {
      add('signature transform unavailable');
    }
    if (!request.javaScriptRuntimeAvailable &&
        manifest.request.nTransform == JavaScriptRequirement.REQUIRED) {
      add('n-transform unavailable');
    }
    if (manifest.request.webView == WebViewRequirement.FULL_PLAYER &&
        !request.webViewAvailable) {
      add('full WebView runtime unavailable');
    }

    final missingTokenRules = [
      ['player', manifest.poTokens.player],
      ['GVS', manifest.poTokens.gvs],
    ]
        .where((entry) {
          final rule = entry[1] as PoTokenRule;
          return rule.requirement == PoTokenRequirement.REQUIRED &&
              !(_hasUsablePremiumEntitlement(manifest, request) &&
                  rule.premiumMayBypass) &&
              !rule.providers.any((it) => request.availablePoTokenProviders.contains(it));
        })
        .map((entry) => entry[0] as String)
        .toList();
    if (missingTokenRules.isNotEmpty) {
      add('${missingTokenRules.join('+')} PO-token provider unavailable');
    }

    if (request.fastPathOnly) {
      // Otherwise the only config- and token-free client would win every
      // fast path.
      if (manifest.isProgressiveOnly()) {
        add('progressive fallback excluded from fast path');
      }
      if (manifest.request.signatureTimestamp) {
        add('watch config excluded from fast path');
      }
      final requiresToken = [manifest.poTokens.player, manifest.poTokens.gvs].any((it) =>
          it.requirement == PoTokenRequirement.REQUIRED &&
          !(_hasUsablePremiumEntitlement(manifest, request) && it.premiumMayBypass));
      if (requiresToken) add('token generation excluded from fast path');
      if (manifest.request.signatureCipher == JavaScriptRequirement.REQUIRED) {
        add('signature transform excluded from fast path');
      }
      if (manifest.request.nTransform == JavaScriptRequirement.REQUIRED) {
        add('n-transform excluded from fast path');
      }
    }
    return reasons;
  }

  bool _isOptionExcluded(
    PlaybackClientOption option,
    Set<String> excludedClients,
    Set<PoTokenProviderKind> availablePoTokenProviders, {
    required bool premiumEntitlement,
  }) =>
      _isManifestExcluded(
        option.manifest,
        excludedClients,
        availablePoTokenProviders,
        premiumEntitlement: premiumEntitlement,
      );

  bool _isManifestExcluded(
    PlaybackClientManifest manifest,
    Set<String> excludedClients,
    Set<PoTokenProviderKind> availablePoTokenProviders, {
    required bool premiumEntitlement,
  }) {
    if (excludedClients.contains(manifest.client.clientName)) return true;
    if (excludedClients.contains(manifest.id)) return true;
    final noPoExcluded = PlaybackClientCatalog.profileIds(manifest, false)
        .any((it) => excludedClients.contains(it));
    final poExcluded = PlaybackClientCatalog.profileIds(manifest, true)
        .any((it) => excludedClients.contains(it));
    final tokenRules = [manifest.poTokens.player, manifest.poTokens.gvs];
    final canUsePoTokens = tokenRules.any((rule) =>
        rule.requirement != PoTokenRequirement.NONE &&
        rule.providers.any((it) => availablePoTokenProviders.contains(it)));
    final requiresPoTokens = tokenRules.any((it) =>
        it.requirement == PoTokenRequirement.REQUIRED &&
        !(premiumEntitlement && it.premiumMayBypass));
    return (noPoExcluded && poExcluded) ||
        (!canUsePoTokens && noPoExcluded) ||
        (requiresPoTokens && poExcluded);
  }

  bool _hasUsablePremiumEntitlement(
    PlaybackClientManifest manifest,
    ClientSelectionRequest request,
  ) =>
      request.premium && request.authenticated && manifest.client.loginSupported;

  _Scored _score(
    PlaybackClientManifest manifest,
    ClientSelectionRequest request,
  ) {
    var score = manifest.priority;
    final reasons = <String>['base=${manifest.priority}'];

    void adjust(int value, String reason) {
      score += value;
      reasons.add('$reason=${value >= 0 ? '+' : ''}$value');
    }

    switch (manifest.content.supportFor(request.hints)) {
      case CapabilitySupport.SUPPORTED:
        adjust(25, 'content');
      case CapabilitySupport.LIMITED:
        adjust(-12, 'content-limited');
      case CapabilitySupport.UNKNOWN:
        adjust(-4, 'content-unknown');
      case CapabilitySupport.UNSUPPORTED:
        break;
    }
    // Prefer sustained audio playback over Web SABR responses that stall on
    // attestation. Keep the existing video ordering: these probes only
    // decoded audio.
    if (manifest.id == 'VISIONOS_SABR' && !request.hints.wantVideo) {
      adjust(80, 'sabr-audio-playback');
    }

    // Sustained Remix audio passed the explicit probes; keep video scoring
    // unchanged.
    if (manifest.id == 'WEB_REMIX_SABR' && !request.hints.wantVideo) {
      adjust(30, 'remix-sabr-audio-playback');
    }

    final restrictedContent = request.hints.isExplicit == true ||
        request.hints.isKidsContent == true ||
        request.hints.isAgeRestricted == true ||
        request.hints.isUploaded == true;
    if (restrictedContent &&
        manifest.authentication == AuthenticationPolicy.OPTIONAL) {
      if (request.authenticated) {
        adjust(18, 'authenticated');
      } else {
        adjust(-18, 'signed-out');
      }
    }
    if (manifest.authentication == AuthenticationPolicy.REQUIRED) {
      adjust(8, 'auth-specialist');
    }

    switch (request.transportPreference) {
      case PlaybackTransportPreference.AUTO:
        if (manifest.transports.contains(PlaybackTransport.DIRECT)) {
          adjust(10, 'direct-fast-path');
        }
      case PlaybackTransportPreference.DIRECT:
        adjust(
          manifest.transports.contains(PlaybackTransport.DIRECT) ? 30 : -30,
          'direct-preference',
        );
      case PlaybackTransportPreference.SABR:
        adjust(
          manifest.transports.contains(PlaybackTransport.SABR) ? 30 : -30,
          'sabr-preference',
        );
      case PlaybackTransportPreference.HLS:
        adjust(
          manifest.transports.contains(PlaybackTransport.HLS) ? 30 : -30,
          'hls-preference',
        );
    }

    if (request.hints.wantVideo) {
      if (!manifest.client.useSabr &&
          (manifest.client.clientName == 'WEB_REMIX' ||
              manifest.client.clientName == 'WEB_CREATOR')) {
        adjust(-40, 'web-remix-or-creator-video-demoted');
      } else if (manifest.id == 'WEB_REMIX_SABR' &&
          request.hints.isExplicit == true) {
        adjust(10, 'remix-sabr-explicit-video');
      } else if (manifest.client.clientName.startsWith('TVHTML5') ||
          manifest.client.clientName.startsWith('VISIONOS') ||
          manifest.client.clientName.startsWith('ANDROID_VR') ||
          manifest.client.clientName.startsWith('IOS')) {
        adjust(35, 'video-dedicated-client-preferred');
      }
    }

    switch (manifest.lifecycle) {
      case ClientLifecycle.STABLE:
        break;
      case ClientLifecycle.CANARY:
        adjust(-15, 'canary');
      case ClientLifecycle.EXPERIMENTAL:
        adjust(-10, 'experimental');
      case ClientLifecycle.UNRELEASED:
        adjust(-5, 'unreleased');
      case ClientLifecycle.DEPRECATED:
        adjust(-20, 'deprecated');
      case ClientLifecycle.BROKEN:
        adjust(-100, 'broken');
    }

    final tokenRules = [manifest.poTokens.player, manifest.poTokens.gvs];
    final requiredTokenCount = tokenRules
        .where((it) => it.requirement == PoTokenRequirement.REQUIRED)
        .length;
    final optionalTokenCount = tokenRules
        .where((it) => it.requirement == PoTokenRequirement.OPTIONAL)
        .length;
    if (requiredTokenCount > 0) {
      adjust(-12 * requiredTokenCount, 'required-token');
    }
    if (optionalTokenCount > 0) {
      adjust(-4 * optionalTokenCount, 'optional-token');
    }

    if (manifest.request.nTransform == JavaScriptRequirement.RESPONSE_DEPENDENT) {
      adjust(-4, 'possible-n-transform');
    }
    if (manifest.request.signatureCipher == JavaScriptRequirement.RESPONSE_DEPENDENT) {
      adjust(-3, 'possible-cipher');
    }
    switch (manifest.request.webView) {
      case WebViewRequirement.NONE:
        break;
      case WebViewRequirement.OPTIONAL_TOKEN_MINTING:
        adjust(-2, 'optional-web-runtime');
      case WebViewRequirement.REQUIRED_TOKEN_MINTING:
        adjust(-8, 'token-web-runtime');
      case WebViewRequirement.FULL_PLAYER:
        adjust(-25, 'full-webview');
    }

    final healthAdjustment = healthMonitor.scoreAdjustment(
      manifest.id,
      ClientHealthScope.from(request.hints, request.authenticated),
    );
    if (healthAdjustment != 0) adjust(healthAdjustment, 'runtime-health');
    return _Scored(score, reasons, healthAdjustment);
  }
}

class _Scored {
  final int score;
  final List<String> reasons;
  final int health;

  const _Scored(this.score, this.reasons, this.health);
}

/// About three consecutive failures, or any cooldown, in the default and
/// host trackers.
const int _healthDemotionThreshold = -50;
