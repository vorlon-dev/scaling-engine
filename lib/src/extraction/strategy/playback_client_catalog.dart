/// Port of `extraction/strategy/PlaybackClientCatalog.kt`.
library;

import '../../models/youtube_client.dart';
import '../../utils/iterable.dart';
import 'playback_client_manifest.dart';

// data class
class PlaybackClientOption {
  final String id;
  final String displayName;
  final YouTubeClient client;
  final PlaybackClientManifest manifest;

  const PlaybackClientOption({
    required this.id,
    required this.displayName,
    required this.client,
    required this.manifest,
  });
}

/// Ported from the Kotlin `object PlaybackClientCatalog`; every member is
/// static and the manifest list is built lazily on first access.
class PlaybackClientCatalog {
  PlaybackClientCatalog._();

  static const String AUTOMATIC_ID = 'AUTO';
  static const String SABR_FIRST_ID = 'SABR_FIRST';

  static const String _SOURCE_PLAYBACK_MATRIX = 'Playback live matrix';
  static const String _SOURCE_ANDROID_BENCHMARK =
      'Android playback benchmark (2026-08-13)';
  static const String _SOURCE_ANDROID_SABR_BENCHMARK =
      'Android SABR benchmark (2026-08-20)';
  static const String _SOURCE_DEVICE_CLIENT_BENCHMARK =
      'Android device client benchmark (2026-10-14)';
  static const String _SOURCE_YTDLP = 'yt-dlp client inventory';
  static const String _SOURCE_YOUTUBE_JS = 'YouTube.js client constants';
  static const String _SOURCE_HISTORICAL_CLIENTS =
      'YouTube-Internal-Clients survey (2022)';
  static const String _SOURCE_PYTUBEFIX = 'pytubefix innertube.py (b6521f09)';
  static const String _SOURCE_CLIENT_ID_SURVEY =
      'InnerTube client ID survey (2026-11-19)';
  static const String _SOURCE_DEVICE_BENCHMARK_NOVEMBER =
      'Android device client benchmark (2026-11-19)';
  static const String _SOURCE_SENTRY_14_0_1 =
      'Sentry playback failures, release 14.0.1';

  static const Set<PoTokenProviderKind> _webProviders = {
    PoTokenProviderKind.WEB_BOTGUARD,
    PoTokenProviderKind.WEBPAGE_ATTESTATION,
    PoTokenProviderKind.EXTERNAL,
  };

  /// YouTube's media servers refuse `WEB_BOTGUARD` tokens, which are minted
  /// outside a real browser page.
  static const Set<PoTokenProviderKind> _pageBoundProviders = {
    PoTokenProviderKind.WEBPAGE_ATTESTATION,
    PoTokenProviderKind.EXTERNAL,
  };
  static const Set<PoTokenProviderKind> _androidProviders = {
    PoTokenProviderKind.ANDROID_DROIDGUARD,
    PoTokenProviderKind.EXTERNAL,
  };
  static const Set<PoTokenProviderKind> _iosProviders = {
    PoTokenProviderKind.IOS_ATTESTATION,
    PoTokenProviderKind.EXTERNAL,
  };

  // Current Web enforcement is GVS-only. A video-bound GVS token must not be
  // reused by the player request.
  static final PoTokenRule _webPlayerNotRequired = PoTokenRule();
  static final PoTokenRule _webPlayerOptional = PoTokenRule(requirement: PoTokenRequirement.OPTIONAL, binding: PoTokenBinding.VIDEO_ID, providers: _webProviders,
  );
  static final PoTokenRule _webSessionPlayerRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VISITOR_DATA, providers: _webProviders,
  );
  static final PoTokenRule _webGvsRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VIDEO_ID, providers: _pageBoundProviders,
    premiumMayBypass: true,
  );
  static final PoTokenRule _webGvsOptional = PoTokenRule(requirement: PoTokenRequirement.OPTIONAL, binding: PoTokenBinding.VIDEO_ID, providers: _pageBoundProviders,
  );
  static final PoTokenRule _webSabrSessionPlayerRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VISITOR_DATA, providers: _pageBoundProviders,
  );
  static final PoTokenRule _pageBoundGvsRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VIDEO_ID, providers: _pageBoundProviders,
  );
  static final PoTokenRule _androidPlayerOptional = PoTokenRule(requirement: PoTokenRequirement.OPTIONAL, binding: PoTokenBinding.VISITOR_DATA, providers: _androidProviders,
  );
  static final PoTokenRule _androidGvsOptional = PoTokenRule(requirement: PoTokenRequirement.OPTIONAL, binding: PoTokenBinding.VIDEO_ID, providers: _androidProviders,
  );
  static final PoTokenRule _androidPlayerRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VISITOR_DATA, providers: _androidProviders,
  );
  static final PoTokenRule _androidGvsRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VIDEO_ID, providers: _androidProviders,
  );
  static final PoTokenRule _iosPlayerOptional = PoTokenRule(requirement: PoTokenRequirement.OPTIONAL, binding: PoTokenBinding.VISITOR_DATA, providers: _iosProviders,
  );
  static final PoTokenRule _iosGvsRequired = PoTokenRule(requirement: PoTokenRequirement.REQUIRED, binding: PoTokenBinding.VIDEO_ID, providers: _iosProviders,
  );

  static const ClientRequestCapabilities _webRequest = ClientRequestCapabilities(
    signatureTimestamp: true,
    signatureCipher: JavaScriptRequirement.RESPONSE_DEPENDENT,
    nTransform: JavaScriptRequirement.RESPONSE_DEPENDENT,
    webView: WebViewRequirement.OPTIONAL_TOKEN_MINTING,
    cookies: true,
  );

  static const ClientContentCapabilities _normalWebContent =
      ClientContentCapabilities(
    explicit: CapabilitySupport.SUPPORTED,
    kids: CapabilitySupport.SUPPORTED,
    ageRestricted: CapabilitySupport.LIMITED,
    live: CapabilitySupport.SUPPORTED,
    uploads: CapabilitySupport.SUPPORTED,
  );
  static final ClientContentCapabilities _validatedRestrictedWebContent =
      _normalWebContent.copy(ageRestricted: CapabilitySupport.SUPPORTED);
  static const ClientContentCapabilities _validatedProbeWebContent =
      ClientContentCapabilities(
    explicit: CapabilitySupport.SUPPORTED,
    kids: CapabilitySupport.SUPPORTED,
    ageRestricted: CapabilitySupport.SUPPORTED,
    uploads: CapabilitySupport.SUPPORTED,
  );

  static late final List<PlaybackClientManifest> manifests = _buildManifests();

  static List<PlaybackClientManifest> _buildManifests() {
    final list = <PlaybackClientManifest>[
      _manifest(
        id: 'VISIONOS',
        client: YouTubeClient.VISIONOS,
        displayName: 'visionOS 1.02',
        lifecycle: ClientLifecycle.UNRELEASED,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 100,
        transports: const {PlaybackTransport.DIRECT},
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.LIMITED,
          kids: CapabilitySupport.UNSUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          live: CapabilitySupport.UNKNOWN,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Passed normal playback with backward and forward seeks on an '
            'authenticated device, but clean Android sessions can stall '
            'before receiving media. Internal/unreleased; made-for-kids and '
            'age-restricted media were rejected.',
      ),
      _manifest(
        id: 'VISIONOS_0_1',
        client: YouTubeClient.VISIONOS_0_1,
        displayName: 'visionOS 0.1',
        lifecycle: ClientLifecycle.DEPRECATED,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 100,
        transports: const {PlaybackTransport.DIRECT},
        content: _normalSongsOnlyContent()
            .copy(explicit: CapabilitySupport.SUPPORTED),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_DEVICE_CLIENT_BENCHMARK,
        },
        notes:
            'September 2026 capture: two anonymous normal audio requests '
            'without visitorData were UNPLAYABLE; the same requests with '
            'watch-config visitorData returned direct audio (one complete '
            'file, one initial range). October 2026 device benchmark: fastest '
            'client for normal and non-age-gated explicit audio, signed in '
            'and out, with 90-second playback and bidirectional seeks; '
            'age-gated and account-restricted explicit media fail in under a '
            'second. Public selection stays probe-only without visitor '
            'context; internal automatic extraction tries visitor-backed '
            'audio only. Some visitors always get HTTP 400 or an empty '
            'response (2 of 48 in December 2026), so those are replaced. '
            'Complete files download without a PO token. Other content '
            'remains unverified.',
      ),
      _manifest(
        id: 'ANDROID_VR_1_65_10',
        client: YouTubeClient.ANDROID_VR_1_65_10,
        displayName: 'Android VR 1.65.10',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 40,
        transports: const {PlaybackTransport.DIRECT},
        content: _vrContent(),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            '2026-11-06 anonymous tokenless probes resolved normal audio, '
            'but the first 512 KiB range returned HTTP 206 and the next '
            'returned HTTP 403 in cold and warm runs. Kept for explicit '
            'benchmark probing only.',
      ),
      _manifest(
        id: 'ANDROID_VR_1_43_32',
        client: YouTubeClient.ANDROID_VR_1_43_32,
        displayName: 'Android VR 1.43.32',
        lifecycle: ClientLifecycle.DEPRECATED,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 82,
        transports: const {PlaybackTransport.DIRECT},
        content: _vrContent(),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
        },
        notes:
            'Player requests resolve, but sustained media reaches the same '
            'later-range authorization boundary as other Android VR '
            'profiles. Retained for benchmark comparison only.',
      ),
      _manifest(
        id: 'ANDROID_VR_NO_AUTH',
        client: YouTubeClient.ANDROID_VR_NO_AUTH,
        displayName: 'Android VR 1.61.48 (minimal)',
        lifecycle: ClientLifecycle.DEPRECATED,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 60,
        transports: const {PlaybackTransport.DIRECT},
        content: _restrictedFallbackVrContent(),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
        },
        notes:
            'Player requests resolve, but sustained media reaches a '
            'later-range authorization boundary. Retained for benchmark '
            'comparison only.',
      ),
      _manifest(
        id: 'ANDROID_VR_1_61_48',
        client: YouTubeClient.ANDROID_VR_1_61_48,
        displayName: 'Android VR 1.61.48',
        lifecycle: ClientLifecycle.DEPRECATED,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 64,
        transports: const {PlaybackTransport.DIRECT},
        content: _restrictedFallbackVrContent(),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
        },
        notes:
            'Player requests resolve, but sustained media reaches a '
            'later-range authorization boundary. Retained for benchmark '
            'comparison only.',
      ),
      /*
       * Disabled after the 2026-08-13 Android playback benchmark passed 0/3 cases.
       *
      _manifest(
        id = "TVHTML5",
        client = YouTubeClient.TVHTML5,
        displayName = "TV HTML5",
        lifecycle = ClientLifecycle.STABLE,
        selectionMode = ClientSelectionMode.AUTOMATIC,
        priority = 75,
        authentication = AuthenticationPolicy.UNSUPPORTED,
        transports = setOf(PlaybackTransport.DIRECT, PlaybackTransport.HLS),
        poTokens = ClientPoTokenCapabilities(player = webPlayerNotRequired, gvs = webGvsOptional),
        request = webRequest,
        content = normalWebContent,
        evidence = setOf(SOURCE_ANDROID_BENCHMARK, SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP, SOURCE_YOUTUBE_JS),
        notes = "Player responses contained no direct or HLS audio usable by this profile.",
      ),
       */
      _manifest(
        id: 'TVHTML5_DOWNGRADED',
        client: YouTubeClient.TVHTML5_DOWNGRADED,
        displayName: 'TV HTML5 Downgraded',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 70,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        request: const ClientRequestCapabilities(
          signatureTimestamp: true,
          cookies: true,
          nTransform: JavaScriptRequirement.RESPONSE_DEPENDENT,
        ),
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.UNKNOWN,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.SUPPORTED,
        ),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Matches the current yt-dlp profile but YouTube returned '
            'UNPLAYABLE in August 2026 probes. Retained for explicit '
            'compatibility testing only.',
      ),
      _manifest(
        id: 'TVHTML5_SAMSUNG',
        client: YouTubeClient.TVHTML5_SAMSUNG,
        displayName: 'TV HTML5 Samsung',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.MANUAL_ONLY,
        priority: 72,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT},
        request: const ClientRequestCapabilities(
          signatureTimestamp: true,
          signatureCipher: JavaScriptRequirement.RESPONSE_DEPENDENT,
          nTransform: JavaScriptRequirement.RESPONSE_DEPENDENT,
          cookies: true,
        ),
        content: _unverifiedProbeContent().copy(
          normal: CapabilitySupport.SUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
        ),
        evidence: const {_SOURCE_YTDLP},
        notes:
            'Tokenless direct audio passed anonymous normal and '
            'made-for-kids samples and 90-second playback with seeks '
            '(November 2026). Media is forbidden until pre-roll ads would '
            'end, 6-30 seconds after the player response, so extraction '
            'waits. Manual only: too slow to start automatically.',
      ),
      _manifest(
        id: 'WEB_REMIX',
        client: YouTubeClient.WEB_REMIX,
        displayName: 'Web Remix',
        lifecycle: ClientLifecycle.STABLE,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 70,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest,
        content: _validatedRestrictedWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            'Passed normal, made-for-kids, and age-restricted playback with '
            'backward and forward seeks.',
      ),
      _manifest(
        id: 'WEB_CREATOR',
        client: YouTubeClient.WEB_CREATOR,
        displayName: 'Web Creator',
        lifecycle: ClientLifecycle.STABLE,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 55,
        authentication: AuthenticationPolicy.REQUIRED,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest,
        content: _validatedRestrictedWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            'Passed normal, made-for-kids, and age-restricted playback with '
            'backward and forward seeks. Requires a signed-in account.',
      ),
      _manifest(
        id: 'TVHTML5_SIMPLY',
        client: YouTubeClient.TVHTML5_SIMPLY,
        displayName: 'TV HTML5 Simply',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 42,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webSessionPlayerRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
          cookies: false,
        ),
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.UNSUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          live: CapabilitySupport.UNKNOWN,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        benchmarkContent: const ClientContentCapabilities(
          explicit: CapabilitySupport.LIMITED,
          kids: CapabilitySupport.SUPPORTED,
        ),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            'The two-token HLS path passed both normal samples, both '
            'made-for-kids samples, and one explicit sample with sustained '
            'playback and bidirectional seeks.',
      ),
      /*
       * Disabled after the 2026-08-13 Android playback benchmark passed 0/3 cases.
       *
      _manifest(
        id = "WEB_SAFARI",
        client = YouTubeClient.WEB_SAFARI,
        displayName = "Web Safari",
        lifecycle = ClientLifecycle.EXPERIMENTAL,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 48,
        authentication = AuthenticationPolicy.OPTIONAL,
        transports = setOf(PlaybackTransport.DIRECT, PlaybackTransport.HLS),
        poTokens = ClientPoTokenCapabilities(player = webPlayerNotRequired, gvs = webGvsRequired),
        request = webRequest,
        content = globallyUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP),
        notes = "Current player responses may contain only SABR-capable data and no direct URL or HLS stream. " +
            "Use WEB_SAFARI_SABR for the validated transport path.",
      ),
       */
      _manifest(
        id: 'WEB_EMBEDDED_PLAYER',
        client: YouTubeClient.WEB_EMBEDDED_PLAYER,
        displayName: 'Web Embedded',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 65,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        request: _webRequest.copy(
          embedded: true,
          encryptedHostFlags: true,
          webView: WebViewRequirement.NONE,
        ),
        content: const ClientContentCapabilities(
          normal: CapabilitySupport.UNSUPPORTED,
          explicit: CapabilitySupport.UNKNOWN,
          kids: CapabilitySupport.UNSUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          live: CapabilitySupport.UNSUPPORTED,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        benchmarkContent: const ClientContentCapabilities(
          normal: CapabilitySupport.UNSUPPORTED,
          explicit: CapabilitySupport.UNSUPPORTED,
          kids: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            '2026-11-06 anonymous tokenless probes returned '
            'NO_PLAYABLE_STREAM for normal and made-for-kids videos in cold '
            'and warm runs with per-video encryptedHostFlags. '
            'Age-restricted playback remains unsupported. Kept for explicit '
            'probing only.',
      ),
      /*
       * Disabled after the normal case timed out and the other two cases failed to resolve.
       *
      _manifest(
        id = "VISIONOS_SABR",
        client = YouTubeClient.VISIONOS_SABR,
        displayName = "visionOS 1.02 (SABR)",
        lifecycle = ClientLifecycle.UNRELEASED,
        selectionMode = ClientSelectionMode.AUTOMATIC,
        priority = 78,
        transports = setOf(PlaybackTransport.SABR),
        content = normalSongsOnlyContent(),
        evidence = setOf(SOURCE_ANDROID_BENCHMARK, SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP),
        notes = "Normal playback never became ready; the other benchmark content was rejected.",
      ),
       */
      _manifest(
        id: 'ANDROID_VR_SABR',
        client: YouTubeClient.ANDROID_VR_SABR,
        displayName: 'Android VR 1.65.10 (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 68,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _androidPlayerOptional,
          gvs: _androidGvsRequired,
        ),
        content: _normalSongsOnlyContent(),
        benchmarkContent: _globallyUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Passed 0 of 6 current benchmark cases. Normal responses '
            'reached media but did not advance; explicit and made-for-kids '
            'samples were rejected or failed media without DroidGuard.',
      ),
      /*
       * Disabled after all three cases hit SABR attestation errors and fell back to another profile.
       *
      _manifest(
        id = "TVHTML5_SABR",
        client = YouTubeClient.TVHTML5_SABR,
        displayName = "TV HTML5 (SABR)",
        lifecycle = ClientLifecycle.EXPERIMENTAL,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 58,
        authentication = AuthenticationPolicy.OPTIONAL,
        transports = setOf(PlaybackTransport.SABR),
        poTokens = ClientPoTokenCapabilities(player = webPlayerNotRequired, gvs = webGvsOptional),
        request = webRequest,
        content = normalWebContent,
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP),
        notes = "Probe-only until full playback, protection, and seek behavior are benchmarked.",
      ),
       */
      _manifest(
        id: 'WEB_REMIX_SABR',
        client: YouTubeClient.WEB_REMIX_SABR,
        displayName: 'Web Remix (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 52,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsOptional,
        ),
        request: _webRequest,
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.UNKNOWN,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.SUPPORTED,
          uploads: CapabilitySupport.SUPPORTED,
        ),
        benchmarkContent: const ClientContentCapabilities(
          explicit: CapabilitySupport.SUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
        ),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
        },
        notes:
            'Passed all 6 current normal, explicit, and made-for-kids cases '
            'with 90-second playback, bidirectional seeks, and complete '
            'telemetry without a PO token.',
      ),
      _manifest(
        id: 'WEB_SABR',
        client: YouTubeClient.WEB_SABR,
        displayName: 'Web (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 44,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _pageBoundGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
        ),
        content: _validatedProbeWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Page-bound GVS tokens passed all 6 current normal, explicit, and '
            'made-for-kids cases with 90-second playback, bidirectional '
            'seeks, and complete telemetry.',
      ),
      _manifest(
        id: 'TVHTML5_SIMPLY_SABR',
        client: YouTubeClient.TVHTML5_SIMPLY_SABR,
        displayName: 'TV HTML5 Simply (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 36,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webSabrSessionPlayerRequired,
          gvs: _pageBoundGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
          cookies: false,
        ),
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.UNSUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        benchmarkContent: const ClientContentCapabilities(
          explicit: CapabilitySupport.LIMITED,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
        },
        notes:
            'Passed both normal and both made-for-kids samples with '
            '90-second playback, bidirectional seeks, and complete '
            'telemetry. One of two explicit samples passed; explicit content '
            'remains excluded from automatic selection.',
      ),
      /*
       * Disabled after the 2026-08-13 Android playback benchmark passed 0/3 cases.
       *
      _manifest(
        id = "ANDROID",
        client = YouTubeClient.ANDROID,
        displayName = "Android 21.26.364",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 40,
        transports = setOf(PlaybackTransport.DIRECT, PlaybackTransport.HLS),
        poTokens = ClientPoTokenCapabilities(player = androidPlayerOptional, gvs = androidGvsRequired),
        content = nativeDirectUnusableContent(),
        evidence = setOf(SOURCE_ANDROID_BENCHMARK, SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP, SOURCE_YOUTUBE_JS),
        notes = "Normal and made-for-kids requests return SABR-only metadata without direct URLs, while " +
            "age-restricted media requires login. This direct profile is not currently usable.",
      ),
       *
       * Disabled after SABR attestation errors prevented both resolvable cases from staying on this profile.
       *
      _manifest(
        id = "ANDROID_SABR",
        client = YouTubeClient.ANDROID_SABR,
        displayName = "Android 21.26.364 (SABR)",
        lifecycle = ClientLifecycle.CANARY,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 30,
        transports = setOf(PlaybackTransport.SABR),
        poTokens = ClientPoTokenCapabilities(player = androidPlayerOptional, gvs = androidGvsRequired),
        content = ClientContentCapabilities(explicit = CapabilitySupport.UNKNOWN, kids = CapabilitySupport.UNKNOWN),
        evidence = setOf(SOURCE_ANDROID_BENCHMARK, SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP),
        notes = "Not automatic until a DroidGuard-compatible provider is available.",
      ),
       */
      _manifest(
        id: 'MWEB',
        client: YouTubeClient.MWEB,
        displayName: 'Mobile Web',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 38,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _pageBoundGvsRequired,
        ),
        request: _webRequest,
        content: _validatedProbeWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            'Page-bound GVS tokens passed normal, made-for-kids, and '
            'age-restricted playback. Fresh tokenized URLs can return several '
            'transient HTTP 403 responses before becoming usable.',
      ),
      _manifest(
        id: 'MWEB_SABR',
        client: YouTubeClient.MWEB_SABR,
        displayName: 'Mobile Web (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 32,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _pageBoundGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
        ),
        content: _validatedProbeWebContent,
        benchmarkContent:
            _validatedProbeWebContent.copy(explicit: CapabilitySupport.LIMITED),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_DEVICE_BENCHMARK_NOVEMBER,
          _SOURCE_SENTRY_14_0_1,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Probe-only since November 2026: a signed-in device benchmark '
            'failed 3 of 4 recorded cases with media HTTP 4xx and no '
            'playback advancement, and it was the most common final profile '
            'of exhausted stream retries in release 14.0.1. Earlier '
            'benchmarks passed 5 of 6 cases.',
      ),
      _manifest(
        id: 'WEB_SAFARI_SABR',
        client: YouTubeClient.WEB_SAFARI_SABR,
        displayName: 'Web Safari (SABR)',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 28,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _pageBoundGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
        ),
        content: _validatedProbeWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_DEVICE_BENCHMARK_NOVEMBER,
          _SOURCE_SENTRY_14_0_1,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
        },
        notes:
            'Probe-only since November 2026: a signed-in device benchmark '
            'failed 4 of 5 cases with media HTTP 4xx and no playback '
            'advancement, and it was the second most common final profile of '
            'exhausted stream retries in release 14.0.1. Earlier benchmarks '
            'passed all 6 cases.',
      ),
      /*
       * Disabled after the 2026-08-13 Android playback benchmark passed 0/3 cases.
       *
      _manifest(
        id = "IOS",
        client = YouTubeClient.IOS,
        displayName = "iOS 21.26.4",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 35,
        transports = setOf(PlaybackTransport.DIRECT, PlaybackTransport.HLS),
        poTokens = ClientPoTokenCapabilities(player = iosPlayerOptional, gvs = iosGvsRequired),
        content = nativeDirectUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YTDLP, SOURCE_YOUTUBE_JS),
        notes = "Normal and made-for-kids requests return SABR-only metadata without direct URLs. " +
            "Age-restricted media requires login; no iOS attestation provider is available.",
      ),
       *
       * Disabled after both resolvable cases raised reload-player errors and switched to another profile.
       *
      _manifest(
        id = "IOS_SABR",
        client = YouTubeClient.IOS_SABR,
        displayName = "iOS 21.26.4 (SABR)",
        lifecycle = ClientLifecycle.CANARY,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 25,
        transports = setOf(PlaybackTransport.SABR),
        poTokens = ClientPoTokenCapabilities(player = iosPlayerOptional, gvs = iosGvsRequired),
        content = ClientContentCapabilities(),
        evidence = setOf(SOURCE_YTDLP),
      ),
       *
       * Disabled after the 2026-08-13 Android playback benchmark passed 0/3 cases.
       *
      _manifest(
        id = "IPADOS",
        client = YouTubeClient.IPADOS,
        displayName = "iPadOS 17.7.10",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 0,
        transports = setOf(PlaybackTransport.DIRECT, PlaybackTransport.HLS),
        poTokens = ClientPoTokenCapabilities(player = iosPlayerOptional, gvs = iosGvsRequired),
        content = nativeDirectUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX),
        notes = "Current normal and made-for-kids responses are SABR-only without direct URLs; age-restricted " +
            "media requires login. Historical direct probes failed sequential GVS ranges around 1 MiB.",
      ),
       *
       * Disabled after YouTube returned an unsupported-application error for all three cases.
       *
      _manifest(
        id = "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
        client = YouTubeClient.TVHTML5_SIMPLY_EMBEDDED_PLAYER,
        displayName = "TV HTML5 Simply Embedded",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.MANUAL_ONLY,
        priority = 15,
        transports = setOf(PlaybackTransport.DIRECT),
        poTokens = ClientPoTokenCapabilities(player = webSessionPlayerRequired, gvs = webGvsRequired),
        request = webRequest.copy(
            webView = WebViewRequirement.REQUIRED_TOKEN_MINTING,
            cookies = false,
            embedded = true,
        ),
        content = globallyUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YOUTUBE_JS),
        notes = "YouTube reports this application and device as no longer supported.",
      ),
       */
      _manifest(
        id: 'WEB_KIDS',
        client: YouTubeClient.WEB_KIDS,
        displayName: 'Web Kids',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 55,
        transports: const {PlaybackTransport.DIRECT},
        request: _webRequest.copy(cookies: false),
        content: const ClientContentCapabilities(
          normal: CapabilitySupport.UNSUPPORTED,
          explicit: CapabilitySupport.UNSUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          live: CapabilitySupport.UNSUPPORTED,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {_SOURCE_ANDROID_BENCHMARK, _SOURCE_YOUTUBE_JS},
        notes:
            'Made-for-kids playback passed 70 seconds plus backward and '
            'forward seeks; normal and age-restricted playback are '
            'unavailable.',
      ),
      _manifest(
        id: 'TVHTML5',
        client: YouTubeClient.TVHTML5,
        displayName: 'TV HTML5',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsOptional,
        ),
        request: _webRequest,
        content: _normalWebContent,
        evidence: const {_SOURCE_ANDROID_BENCHMARK, _SOURCE_YTDLP},
        notes:
            'Previous probes returned no direct or HLS audio; retained for '
            'benchmark regression checks.',
      ),
      _manifest(
        id: 'WEB_SAFARI',
        client: YouTubeClient.WEB_SAFARI,
        displayName: 'Web Safari',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest,
        content: _globallyUnusableContent(),
        evidence: const {_SOURCE_ANDROID_BENCHMARK, _SOURCE_YTDLP},
        notes:
            'Previous responses exposed SABR-only media; retained to detect '
            'direct-stream regressions.',
      ),
      _manifest(
        id: 'VISIONOS_SABR',
        client: YouTubeClient.VISIONOS_SABR,
        displayName: 'visionOS 1.02 (SABR)',
        lifecycle: ClientLifecycle.UNRELEASED,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 0,
        transports: const {PlaybackTransport.SABR},
        content: _normalSongsOnlyContent()
            .copy(explicit: CapabilitySupport.SUPPORTED),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_PLAYBACK_MATRIX,
          _SOURCE_YTDLP,
          _SOURCE_DEVICE_CLIENT_BENCHMARK,
        },
        notes:
            'Passed both normal samples and one non-age-gated explicit '
            'audio sample with 90-second playback and bidirectional seeks. '
            'October 2026 device benchmark: fastest SABR client for audio and '
            'for 1080p normal and 2160p explicit video, signed in and out. '
            'Kids, age-gated, and account-restricted media were rejected '
            'quickly.',
      ),
      _manifest(
        id: 'TVHTML5_SABR',
        client: YouTubeClient.TVHTML5_SABR,
        displayName: 'TV HTML5 (SABR)',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsOptional,
        ),
        request: _webRequest,
        content: _normalWebContent,
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_YTDLP,
        },
        notes:
            'Passed 0 of 6 current cases; every player request was rejected. '
            'Retained for regression checks.',
      ),
      _manifest(
        id: 'ANDROID',
        client: YouTubeClient.ANDROID,
        displayName: 'Android 21.26.364',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _androidPlayerOptional,
          gvs: _androidGvsRequired,
        ),
        content: _nativeDirectUnusableContent(),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_YTDLP,
          _SOURCE_YOUTUBE_JS,
        },
        notes:
            'Previous responses exposed SABR-only media and require '
            'unavailable DroidGuard attestation.',
      ),
      _manifest(
        id: 'ANDROID_SABR',
        client: YouTubeClient.ANDROID_SABR,
        displayName: 'Android 21.26.364 (SABR)',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _androidPlayerOptional,
          gvs: _androidGvsRequired,
        ),
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.UNKNOWN,
          kids: CapabilitySupport.UNKNOWN,
        ),
        benchmarkContent: _globallyUnusableContent()
            .copy(normal: CapabilitySupport.LIMITED),
        evidence: const {
          _SOURCE_ANDROID_BENCHMARK,
          _SOURCE_ANDROID_SABR_BENCHMARK,
          _SOURCE_YTDLP,
        },
        notes:
            'Passed 1 of 2 normal cases but failed the other 5 current '
            'cases. No DroidGuard-compatible token provider is available, so '
            'this remains probe-only.',
      ),
      _manifest(
        id: 'IOS',
        client: YouTubeClient.IOS,
        displayName: 'iOS 21.26.4',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _iosPlayerOptional,
          gvs: _iosGvsRequired,
        ),
        content: _nativeDirectUnusableContent(),
        evidence: const {_SOURCE_YTDLP, _SOURCE_YOUTUBE_JS},
        notes:
            'Previous responses exposed SABR-only media and require '
            'unavailable iOS attestation.',
      ),
      _manifest(
        id: 'IOS_SABR',
        client: YouTubeClient.IOS_SABR,
        displayName: 'iOS 21.26.4 (SABR)',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.SABR},
        poTokens: ClientPoTokenCapabilities(
          player: _iosPlayerOptional,
          gvs: _iosGvsRequired,
        ),
        content: const ClientContentCapabilities(),
        evidence: const {_SOURCE_ANDROID_SABR_BENCHMARK, _SOURCE_YTDLP},
        notes:
            'Passed 0 of 6 current cases. No iOS-compatible token provider '
            'is available.',
      ),
      _manifest(
        id: 'IPADOS',
        client: YouTubeClient.IPADOS,
        displayName: 'iPadOS 17.7.10',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT, PlaybackTransport.HLS},
        poTokens: ClientPoTokenCapabilities(
          player: _iosPlayerOptional,
          gvs: _iosGvsRequired,
        ),
        content: _nativeDirectUnusableContent(),
        evidence: const {_SOURCE_PLAYBACK_MATRIX},
        notes:
            'Previous responses exposed SABR-only media and require '
            'unavailable iOS attestation.',
      ),
      _manifest(
        id: 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
        client: YouTubeClient.TVHTML5_SIMPLY_EMBEDDED_PLAYER,
        displayName: 'TV HTML5 Simply Embedded',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT},
        poTokens: ClientPoTokenCapabilities(
          player: _webSessionPlayerRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest.copy(
          webView: WebViewRequirement.REQUIRED_TOKEN_MINTING,
          cookies: false,
          embedded: true,
        ),
        content: _globallyUnusableContent(),
        evidence: const {_SOURCE_YOUTUBE_JS},
        notes:
            'YouTube previously reported this application and device as '
            'unsupported.',
      ),
      _manifest(
        id: 'ANDROID_MUSIC',
        client: YouTubeClient.ANDROID_MUSIC,
        displayName: 'Android Music 5.34.51',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT},
        poTokens: ClientPoTokenCapabilities(
          player: _androidPlayerRequired,
          gvs: _androidGvsRequired,
        ),
        content: _globallyUnusableContent(),
        evidence: const {_SOURCE_YOUTUBE_JS},
        notes: 'Previous player requests returned HTTP 400 FAILED_PRECONDITION.',
      ),
      _manifest(
        id: 'ANDROID_CREATOR',
        client: YouTubeClient.ANDROID_CREATOR,
        displayName: 'Android Studio 25.03.101',
        lifecycle: ClientLifecycle.BROKEN,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        authentication: AuthenticationPolicy.REQUIRED,
        transports: const {PlaybackTransport.DIRECT},
        content: _globallyUnusableContent(),
        evidence: const {_SOURCE_YOUTUBE_JS},
        notes: 'Previous player requests returned HTTP 400 INVALID_ARGUMENT.',
      ),
      /*
       * Disabled after every player request returned HTTP 400 FAILED_PRECONDITION.
       *
      _manifest(
        id = "ANDROID_MUSIC",
        client = YouTubeClient.ANDROID_MUSIC,
        displayName = "Android Music 5.34.51",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 5,
        transports = setOf(PlaybackTransport.DIRECT),
        poTokens = ClientPoTokenCapabilities(player = androidPlayerRequired, gvs = androidGvsRequired),
        content = globallyUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YOUTUBE_JS),
        notes = "Current player requests return HTTP 400 FAILED_PRECONDITION for every benchmark probe.",
      ),
       *
       * Disabled after every player request returned HTTP 400 INVALID_ARGUMENT.
       *
      _manifest(
        id = "ANDROID_CREATOR",
        client = YouTubeClient.ANDROID_CREATOR,
        displayName = "Android Studio 25.03.101",
        lifecycle = ClientLifecycle.BROKEN,
        selectionMode = ClientSelectionMode.PROBE_ONLY,
        priority = 0,
        authentication = AuthenticationPolicy.REQUIRED,
        transports = setOf(PlaybackTransport.DIRECT),
        content = globallyUnusableContent(),
        evidence = setOf(SOURCE_PLAYBACK_MATRIX, SOURCE_YOUTUBE_JS),
        notes = "Both 25.03.101 and the YouTube.js 22.43.101 identity return HTTP 400.",
      ),
       */
      _manifest(
        id: 'IOS_MUSIC',
        client: YouTubeClient.IOS_MUSIC,
        displayName: 'iOS Music probe',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT},
        content: _unverifiedProbeContent(),
        evidence: const {_SOURCE_PYTUBEFIX, _SOURCE_HISTORICAL_CLIENTS},
        notes:
            'Historical iOS Music identity and app fields; playback and '
            'transport support are unverified.',
      ),
      _manifest(
        id: 'ANDROID_KIDS',
        client: YouTubeClient.ANDROID_KIDS,
        displayName: 'Android Kids',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 60,
        transports: const {PlaybackTransport.DIRECT},
        content: const ClientContentCapabilities(
          normal: CapabilitySupport.UNSUPPORTED,
          explicit: CapabilitySupport.UNSUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
          ageRestricted: CapabilitySupport.UNSUPPORTED,
          live: CapabilitySupport.UNSUPPORTED,
          uploads: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {
          _SOURCE_PYTUBEFIX,
          _SOURCE_HISTORICAL_CLIENTS,
          _SOURCE_DEVICE_CLIENT_BENCHMARK,
        },
        notes:
            'Fastest made-for-kids client in the October 2026 device '
            'benchmark, signed in and out, with 90-second playback and '
            'bidirectional seeks and no token or cipher work; normal and '
            'explicit media are rejected.',
      ),
      _manifest(
        id: 'ANDROID_PRODUCER',
        client: YouTubeClient.ANDROID_PRODUCER,
        displayName: 'Android Producer probe',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT},
        content: _unverifiedProbeContent(),
        evidence: const {_SOURCE_PYTUBEFIX},
        notes:
            'Android Producer identity and app fields from the pinned '
            'source; playback is unverified.',
      ),
      _manifest(
        id: 'MEDIA_CONNECT_FRONTEND',
        client: YouTubeClient.MEDIA_CONNECT_FRONTEND,
        displayName: 'Media Connect Frontend probe',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.PROBE_ONLY,
        priority: 0,
        transports: const {PlaybackTransport.DIRECT},
        content: _unverifiedProbeContent(),
        evidence: const {_SOURCE_PYTUBEFIX, _SOURCE_HISTORICAL_CLIENTS},
        notes:
            'Historical Media Connect identity and app fields; playback and '
            'transport support are unverified.',
      ),
      _manifest(
        id: 'IOS_PRODUCER',
        client: YouTubeClient.IOS_PRODUCER,
        displayName: 'iOS Producer progressive',
        lifecycle: ClientLifecycle.EXPERIMENTAL,
        selectionMode: ClientSelectionMode.AUTOMATIC,
        priority: 0,
        transports: const {PlaybackTransport.PROGRESSIVE},
        content: const ClientContentCapabilities(
          explicit: CapabilitySupport.SUPPORTED,
          kids: CapabilitySupport.SUPPORTED,
          live: CapabilitySupport.UNSUPPORTED,
        ),
        evidence: const {_SOURCE_CLIENT_ID_SURVEY, _SOURCE_DEVICE_BENCHMARK_NOVEMBER},
        notes:
            'Anonymous tokenless requests return direct, unciphered itag 18 '
            '(360p video with low-quality AAC) for normal, explicit and '
            'made-for-kids media; full files downloaded without throttling. '
            'No adaptive, HLS or SABR formats for any accepted version '
            '(0.10-0.99). Live replays are unplayable. A signed-in device '
            'benchmark passed 4 of 5 recorded cases with 90-second playback '
            'and seeks. Automatic only as the last fallback for hosts that '
            'allow progressive audio.',
      ),
      _manifest(
        id: 'WEB',
        client: YouTubeClient.WEB,
        displayName: 'Web API',
        lifecycle: ClientLifecycle.STABLE,
        selectionMode: ClientSelectionMode.API_ONLY,
        priority: 0,
        authentication: AuthenticationPolicy.OPTIONAL,
        transports: const {},
        poTokens: ClientPoTokenCapabilities(
          player: _webPlayerNotRequired,
          gvs: _webGvsRequired,
        ),
        request: _webRequest,
        content: _normalWebContent,
        evidence: const {_SOURCE_YTDLP, _SOURCE_YOUTUBE_JS},
        notes:
            'Used for metadata/transcript calls. Playback uses the explicit '
            'WEB_SABR profile.',
      ),
    ];
    _validateInventory(list);
    return list;
  }

  static late final List<PlaybackClientOption> options = manifests
      .where((it) =>
          it.selectionMode != ClientSelectionMode.DISABLED &&
          it.selectionMode != ClientSelectionMode.API_ONLY)
      .map((it) =>
          PlaybackClientOption(id: it.id, displayName: it.displayName, client: it.client, manifest: it))
      .toList();

  static late final List<PlaybackClientOption> benchmarkOptions = manifests
      .where((it) => it.selectionMode != ClientSelectionMode.API_ONLY)
      .map((it) =>
          PlaybackClientOption(id: it.id, displayName: it.displayName, client: it.client, manifest: it))
      .toList();

  static late final List<PlaybackClientOption> devtoolsOverrideOptions =
      options
          .where((it) => it.manifest.selectionMode != ClientSelectionMode.PROBE_ONLY)
          .toList();

  static late final List<PlaybackClientManifest> automaticManifests =
      manifests.where((manifest) => manifest.isAutomatic).toList();

  static PlaybackClientOption? find(String id) {
    for (final option in options) {
      if (option.id == id) return option;
    }
    return null;
  }

  static PlaybackClientOption? findBenchmark(String id) {
    for (final option in benchmarkOptions) {
      if (option.id == id) return option;
    }
    return null;
  }

  static PlaybackClientOption? findDevtoolsOverride(String id) {
    for (final option in devtoolsOverrideOptions) {
      if (option.id == id) return option;
    }
    return null;
  }

  static bool isDevtoolsOverrideAllowed(String id) =>
      findDevtoolsOverride(id) != null;

  static bool isDevtoolsSelectionAllowed(String id) =>
      id == AUTOMATIC_ID || id == SABR_FIRST_ID || isDevtoolsOverrideAllowed(id);

  /// Kotlin has two overloads: `findManifest(id: String)` and
  /// `findManifest(client: YouTubeClient)`. Dart cannot overload, so this
  /// method takes either a manifest id or a client.
  static PlaybackClientManifest? findManifest(Object idOrClient) {
    for (final manifest in manifests) {
      if (idOrClient is String) {
        if (manifest.id == idOrClient) return manifest;
      } else if (manifest.client == idOrClient) {
        return manifest;
      }
    }
    return null;
  }

  static String? manifestIdFromProfileId(String? profileId) {
    if (profileId == null) return null;
    final candidate = profileId.substringBefore('__');
    for (final manifest in manifests) {
      if (manifest.id == candidate) return candidate;
    }
    return null;
  }

  static Set<String> profileIds(
    PlaybackClientManifest manifest,
    bool usedPoToken,
  ) =>
      {
        '${manifest.id}__${usedPoToken ? 'po' : 'nopo'}',
        _legacyProfileId(manifest.client, usedPoToken),
      };

  static String _legacyProfileId(YouTubeClient client, bool usedPoToken) {
    final base = StringBuffer()
      ..write(client.clientName)
      ..write('_')
      ..write(client.friendlyName ?? client.clientVersion);
    if (client.isEmbedded) base.write('_embedded');
    final safeBase =
        base.toString().replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return '${safeBase}_${usedPoToken ? 'po' : 'nopo'}';
  }

  static PlaybackClientManifest _manifest({
    required String id,
    required YouTubeClient client,
    required String displayName,
    required ClientLifecycle lifecycle,
    required ClientSelectionMode selectionMode,
    AuthenticationPolicy authentication = AuthenticationPolicy.UNSUPPORTED,
    required Set<PlaybackTransport> transports,
    ClientPoTokenCapabilities? poTokens,
    ClientRequestCapabilities? request,
    required ClientContentCapabilities content,
    ClientContentCapabilities? benchmarkContent,
    required int priority,
    Set<String> evidence = const {},
    String? notes,
  }) =>
      PlaybackClientManifest(
        id: id,
        displayName: displayName,
        client: client,
        lifecycle: lifecycle,
        selectionMode: selectionMode,
        authentication: authentication,
        transports: transports,
        poTokens: poTokens ?? ClientPoTokenCapabilities(),
        request: request ??
            ClientRequestCapabilities(
              signatureTimestamp: client.useSignatureTimestamp,
              embedded: client.isEmbedded,
            ),
        content: content,
        benchmarkContent: benchmarkContent ??
            (lifecycle == ClientLifecycle.BROKEN
                ? _globallyUnusableContent()
                : content),
        priority: priority,
        evidence: evidence,
        notes: notes,
      );

  static ClientContentCapabilities _restrictedFallbackVrContent() =>
      const ClientContentCapabilities(
        explicit: CapabilitySupport.UNKNOWN,
        kids: CapabilitySupport.UNSUPPORTED,
        ageRestricted: CapabilitySupport.UNKNOWN,
        live: CapabilitySupport.LIMITED,
        uploads: CapabilitySupport.UNKNOWN,
      );

  static ClientContentCapabilities _vrContent() =>
      const ClientContentCapabilities(
        explicit: CapabilitySupport.UNSUPPORTED,
        kids: CapabilitySupport.UNSUPPORTED,
        ageRestricted: CapabilitySupport.UNSUPPORTED,
        live: CapabilitySupport.LIMITED,
        uploads: CapabilitySupport.UNSUPPORTED,
      );

  static ClientContentCapabilities _normalSongsOnlyContent() =>
      const ClientContentCapabilities(
        explicit: CapabilitySupport.UNSUPPORTED,
        kids: CapabilitySupport.UNSUPPORTED,
        ageRestricted: CapabilitySupport.UNSUPPORTED,
        live: CapabilitySupport.UNSUPPORTED,
        uploads: CapabilitySupport.UNSUPPORTED,
      );

  static ClientContentCapabilities _nativeDirectUnusableContent() =>
      const ClientContentCapabilities(
        normal: CapabilitySupport.UNSUPPORTED,
        kids: CapabilitySupport.UNSUPPORTED,
        ageRestricted: CapabilitySupport.UNSUPPORTED,
      );

  static ClientContentCapabilities _unverifiedProbeContent() =>
      const ClientContentCapabilities(
        normal: CapabilitySupport.UNKNOWN,
        explicit: CapabilitySupport.UNKNOWN,
        kids: CapabilitySupport.UNKNOWN,
        ageRestricted: CapabilitySupport.UNKNOWN,
        live: CapabilitySupport.UNKNOWN,
        uploads: CapabilitySupport.UNKNOWN,
      );

  static ClientContentCapabilities _globallyUnusableContent() =>
      const ClientContentCapabilities(
        normal: CapabilitySupport.UNSUPPORTED,
        explicit: CapabilitySupport.UNSUPPORTED,
        kids: CapabilitySupport.UNSUPPORTED,
        ageRestricted: CapabilitySupport.UNSUPPORTED,
        live: CapabilitySupport.UNSUPPORTED,
        uploads: CapabilitySupport.UNSUPPORTED,
      );

  static void _validateInventory(List<PlaybackClientManifest> manifests) {
    final ids = manifests.map((it) => it.id).toList();
    if (Set.of(ids).length != manifests.length) {
      throw ArgumentError('Playback client manifest IDs must be unique');
    }
    final clients = manifests.map((it) => it.client).toList();
    if (Set.of(clients).length != manifests.length) {
      throw ArgumentError(
          'Every manifest must have a distinguishable YouTubeClient request profile');
    }
  }
}
