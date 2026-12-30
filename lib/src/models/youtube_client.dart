/// Port of `models/YouTubeClient.kt` — the full client catalog.
library;

import 'context.dart';
import 'youtube_locale.dart';

/// Port of `PoTokenBinding`.
enum PoTokenBinding { VIDEO_ID, VISITOR_DATA }

/// data class
class YouTubeClient {
  final String clientName;
  final String clientVersion;
  final String clientId;
  final String userAgent;
  final String? osName;
  final String? osVersion;
  final String? deviceMake;
  final String? deviceModel;
  final String? androidSdkVersion;
  final String? platform;
  final String? buildId;
  final String? cronetVersion;
  final String? packageName;
  final String? friendlyName;
  final bool loginSupported;
  final bool loginRequired;
  final bool useSignatureTimestamp;
  final bool isEmbedded;
  final bool useWebPoTokens;
  final bool requirePoToken;
  final PoTokenBinding poTokenBinding;
  final bool includeUserAgentInContext;
  final bool useSabr;
  final bool useMusicPlayerEndpoint;
  final bool skipPlayerResponseValidation;

  const YouTubeClient({
    required this.clientName,
    required this.clientVersion,
    required this.clientId,
    required this.userAgent,
    this.osName,
    this.osVersion,
    this.deviceMake,
    this.deviceModel,
    this.androidSdkVersion,
    this.platform,
    this.buildId,
    this.cronetVersion,
    this.packageName,
    this.friendlyName,
    this.loginSupported = false,
    this.loginRequired = false,
    this.useSignatureTimestamp = false,
    this.isEmbedded = false,
    this.useWebPoTokens = false,
    this.requirePoToken = false,
    this.poTokenBinding = PoTokenBinding.VIDEO_ID,
    this.includeUserAgentInContext = false,
    this.useSabr = false,
    this.useMusicPlayerEndpoint = false,
    this.skipPlayerResponseValidation = false,
  });

  Context toContext(
    YouTubeLocale locale,
    String? visitorData,
    String? dataSyncId,
  ) =>
      Context(
        thirdParty: isEmbedded
            ? ContextThirdParty(embedUrl: 'https://www.reddit.com/')
            : null,
        client: ContextClient(
          clientName: clientName,
          clientVersion: clientVersion,
          userAgent: includeUserAgentInContext ? userAgent : null,
          osName: osName,
          osVersion: osVersion,
          deviceMake: deviceMake,
          deviceModel: deviceModel,
          androidSdkVersion: androidSdkVersion,
          platform: platform,
          gl: locale.gl.trim().isEmpty ? null : locale.gl,
          hl: locale.hl.trim().isEmpty ? null : locale.hl,
          visitorData: visitorData,
        ),
        user: ContextUser(
          onBehalfOfUser: loginSupported ? dataSyncId : null,
        ),
      );

  YouTubeClient copy({
    String? clientName,
    String? clientVersion,
    String? clientId,
    String? userAgent,
    String? osName,
    String? osVersion,
    String? deviceMake,
    String? deviceModel,
    String? androidSdkVersion,
    String? platform,
    String? buildId,
    String? cronetVersion,
    String? packageName,
    String? friendlyName,
    bool? loginSupported,
    bool? loginRequired,
    bool? useSignatureTimestamp,
    bool? isEmbedded,
    bool? useWebPoTokens,
    bool? requirePoToken,
    PoTokenBinding? poTokenBinding,
    bool? includeUserAgentInContext,
    bool? useSabr,
    bool? useMusicPlayerEndpoint,
    bool? skipPlayerResponseValidation,
  }) =>
      YouTubeClient(
        clientName: clientName ?? this.clientName,
        clientVersion: clientVersion ?? this.clientVersion,
        clientId: clientId ?? this.clientId,
        userAgent: userAgent ?? this.userAgent,
        osName: osName ?? this.osName,
        osVersion: osVersion ?? this.osVersion,
        deviceMake: deviceMake ?? this.deviceMake,
        deviceModel: deviceModel ?? this.deviceModel,
        androidSdkVersion: androidSdkVersion ?? this.androidSdkVersion,
        platform: platform ?? this.platform,
        buildId: buildId ?? this.buildId,
        cronetVersion: cronetVersion ?? this.cronetVersion,
        packageName: packageName ?? this.packageName,
        friendlyName: friendlyName ?? this.friendlyName,
        loginSupported: loginSupported ?? this.loginSupported,
        loginRequired: loginRequired ?? this.loginRequired,
        useSignatureTimestamp: useSignatureTimestamp ?? this.useSignatureTimestamp,
        isEmbedded: isEmbedded ?? this.isEmbedded,
        useWebPoTokens: useWebPoTokens ?? this.useWebPoTokens,
        requirePoToken: requirePoToken ?? this.requirePoToken,
        poTokenBinding: poTokenBinding ?? this.poTokenBinding,
        includeUserAgentInContext:
            includeUserAgentInContext ?? this.includeUserAgentInContext,
        useSabr: useSabr ?? this.useSabr,
        useMusicPlayerEndpoint: useMusicPlayerEndpoint ?? this.useMusicPlayerEndpoint,
        skipPlayerResponseValidation:
            skipPlayerResponseValidation ?? this.skipPlayerResponseValidation,
      );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is YouTubeClient &&
        other.clientName == clientName &&
        other.clientVersion == clientVersion &&
        other.clientId == clientId &&
        other.userAgent == userAgent &&
        other.osName == osName &&
        other.osVersion == osVersion &&
        other.deviceMake == deviceMake &&
        other.deviceModel == deviceModel &&
        other.androidSdkVersion == androidSdkVersion &&
        other.platform == platform &&
        other.buildId == buildId &&
        other.cronetVersion == cronetVersion &&
        other.packageName == packageName &&
        other.friendlyName == friendlyName &&
        other.loginSupported == loginSupported &&
        other.loginRequired == loginRequired &&
        other.useSignatureTimestamp == useSignatureTimestamp &&
        other.isEmbedded == isEmbedded &&
        other.useWebPoTokens == useWebPoTokens &&
        other.requirePoToken == requirePoToken &&
        other.poTokenBinding == poTokenBinding &&
        other.includeUserAgentInContext == includeUserAgentInContext &&
        other.useSabr == useSabr &&
        other.useMusicPlayerEndpoint == useMusicPlayerEndpoint &&
        other.skipPlayerResponseValidation == skipPlayerResponseValidation;
  }

  @override
  int get hashCode => Object.hashAll([
        clientName,
        clientVersion,
        clientId,
        userAgent,
        osName,
        osVersion,
        deviceMake,
        deviceModel,
        androidSdkVersion,
        platform,
        buildId,
        cronetVersion,
        packageName,
        friendlyName,
        loginSupported,
        loginRequired,
        useSignatureTimestamp,
        isEmbedded,
        useWebPoTokens,
        requirePoToken,
        poTokenBinding,
        includeUserAgentInContext,
        useSabr,
        useMusicPlayerEndpoint,
        skipPlayerResponseValidation,
      ]);

  static const USER_AGENT_WEB =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0';

  static const ORIGIN_YOUTUBE_MUSIC = 'https://music.youtube.com';
  static const REFERER_YOUTUBE_MUSIC = '$ORIGIN_YOUTUBE_MUSIC/';

  /*
   * In general:
   * - Authenticated clients are slower than signed-out clients
   * - Signed-out clients can't play explicit tracks most of the time
   * - Authenticated clients need to be tokenized in order to play songs for
   *   kids (unauthed clients will fail)
   */

  /// Primary YouTube Music client. Also used for browse, search, and account
  /// APIs. Works for normal, explicit, and kids content when signed in.
  static final WEB_REMIX = YouTubeClient(
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260707.12.00',
    clientId: '67', // lol
    userAgent: USER_AGENT_WEB,
    loginSupported: true,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
  );

  /// Login-required creator client. Works for normal, explicit, and kids
  /// content.
  static final WEB_CREATOR = YouTubeClient(
    clientName: 'WEB_CREATOR',
    clientVersion: '1.20260708.06.00',
    clientId: '62',
    userAgent: USER_AGENT_WEB,
    loginSupported: true,
    loginRequired: true,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
  );

  static final TVHTML5 = YouTubeClient(
    clientName: 'TVHTML5',
    clientVersion: '7.20260707.07.00',
    clientId: '7',
    userAgent: 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943'
        '-gold (unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, '
        'Unknown)',
    loginSupported: true,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
    includeUserAgentInContext: true,
  );

  /// Internal YT client for an unreleased YT client. May stop working at any
  /// time. Retained for explicit probing because it can return direct audio
  /// URLs quickly. Clean Android sessions may stall, and current explicit and
  /// kids probes are rejected.
  static final VISIONOS = YouTubeClient(
    clientName: 'VISIONOS',
    clientVersion: '1.02',
    clientId: '101',
    userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    osName: 'visionOS',
    osVersion: '26.5.23O471',
    deviceMake: 'Apple',
    deviceModel: 'RealityDevice17,1',
    friendlyName: 'visionOS',
    loginSupported: false,
    useSignatureTimestamp: false,
    useMusicPlayerEndpoint: true,
  );

  static final VISIONOS_0_1 = YouTubeClient(
    clientName: 'VISIONOS',
    clientVersion: '0.1',
    clientId: '101',
    userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15',
    osName: 'VISION_OS',
    osVersion: '1.3',
    deviceMake: 'Apple',
    deviceModel: 'RealityDevice14,1',
    platform: 'MOBILE',
    friendlyName: 'visionOS 0.1',
    loginSupported: false,
    useSignatureTimestamp: false,
    useMusicPlayerEndpoint: true,
    skipPlayerResponseValidation: true,
  );

  /// Mirrors yt-dlp android_vr profile. Versions above 1.65 may return
  /// SABR-only streams. Keep older Android VR profiles around because they
  /// have different format/stability behavior. Normal content only; explicit
  /// and kids fail.
  static final ANDROID_VR_1_65_10 = YouTubeClient(
    clientName: 'ANDROID_VR',
    clientVersion: '1.65.10',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.65.10 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    osName: 'Android',
    osVersion: '12L',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    friendlyName: 'Android VR 1.65',
    loginSupported: false,
    useSignatureTimestamp: false,
    includeUserAgentInContext: true,
    useMusicPlayerEndpoint: true,
  );

  static final ANDROID_VR_NO_AUTH = YouTubeClient(
    clientName: 'ANDROID_VR',
    clientVersion: '1.61.48',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.61.48 '
        '(Linux; U; Android 12; en_US; Oculus Quest 3; '
        'Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)',
    loginSupported: false,
    useSignatureTimestamp: false,
    includeUserAgentInContext: true,
    useMusicPlayerEndpoint: true,
  );

  /// LinkTargetVideo not playable: Kids / Paid / Movie / Private / Age-restricted.
  /// This client can only be used when logged out.
  static final ANDROID_VR_1_61_48 = YouTubeClient(
    clientName: 'ANDROID_VR',
    clientVersion: '1.61.48',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.61.48 '
        '(Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; '
        'Cronet/132.0.6808.3)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    buildId: 'SQ3A.220605.009.A1',
    cronetVersion: '132.0.6808.3',
    packageName: 'com.google.android.apps.youtube.vr.oculus',
    friendlyName: 'Android VR 1.61',
    loginSupported: false,
    useSignatureTimestamp: false,
    includeUserAgentInContext: true,
    useMusicPlayerEndpoint: true,
  );

  /// Uses non-adaptive bitrate, which fixes audio stuttering with YT Music.
  /// Does not use AV1. Keep as a fallback candidate even though yt-dlp
  /// currently defaults to 1.65.10.
  static final ANDROID_VR_1_43_32 = YouTubeClient(
    clientName: 'ANDROID_VR',
    clientVersion: '1.43.32',
    clientId: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.43.32 '
        '(Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; '
        'Cronet/107.0.5284.2)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    buildId: 'SQ3A.220605.009.A1',
    cronetVersion: '107.0.5284.2',
    packageName: 'com.google.android.apps.youtube.vr.oculus',
    friendlyName: 'Android VR 1.43',
    loginSupported: false,
    useSignatureTimestamp: false,
    includeUserAgentInContext: true,
    useMusicPlayerEndpoint: true,
  );

  /// LinkTargetWeb-cipher TV client. The player token is visitor-bound and the media
  /// token is video-bound.
  static final TVHTML5_SIMPLY = YouTubeClient(
    clientName: 'TVHTML5_SIMPLY',
    clientVersion: '1.0',
    clientId: '75',
    userAgent: TVHTML5.userAgent,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
    requirePoToken: true,
    poTokenBinding: PoTokenBinding.VISITOR_DATA,
    useMusicPlayerEndpoint: true,
  );

  static final TVHTML5_SIMPLY_EMBEDDED_PLAYER = YouTubeClient(
    clientName: 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
    clientVersion: '2.0',
    clientId: '85',
    userAgent: TVHTML5.userAgent,
    useSignatureTimestamp: true,
    isEmbedded: true,
    useWebPoTokens: true,
    requirePoToken: true,
    poTokenBinding: PoTokenBinding.VISITOR_DATA,
    friendlyName: 'TVHTML5 Simply Embedded',
  );

  /// API-only client for non-playback InnerTube calls. Do not use for stream
  /// extraction. Player requests return UNPLAYABLE for normal and kids
  /// content.
  static final WEB = YouTubeClient(
    clientName: 'WEB',
    clientVersion: '2.20260708.00.00',
    clientId: '1',
    userAgent: USER_AGENT_WEB,
    loginSupported: true,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
  );

  /// Safari-flavoured WEB profile retained for direct/HLS probes; SABR has a
  /// dedicated profile.
  static final WEB_SAFARI = WEB.copy(
    userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 '
        'Safari/605.1.15,gzip(gfe)',
    friendlyName: 'LinkTargetWeb Safari',
  );

  /// Mobile web profile with ultralow formats.
  static final MWEB = YouTubeClient(
    clientName: 'MWEB',
    clientVersion: '2.20260708.05.00',
    clientId: '2',
    userAgent: 'Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 '
        'Mobile/15E148 Safari/604.1,gzip(gfe)',
    friendlyName: 'Mobile LinkTargetWeb',
    loginSupported: true,
    useSignatureTimestamp: true,
    useWebPoTokens: true,
    includeUserAgentInContext: true,
  );

  /// Third-party iframe profile. Only embeddable content is expected to work.
  static final WEB_EMBEDDED_PLAYER = YouTubeClient(
    clientName: 'WEB_EMBEDDED_PLAYER',
    clientVersion: '2.20260708.00.00',
    clientId: '56',
    userAgent: USER_AGENT_WEB,
    friendlyName: 'LinkTargetWeb Embedded',
    loginSupported: true,
    useSignatureTimestamp: true,
    isEmbedded: true,
  );

  /// Current native iOS profile. It needs an iOS PO-token provider when
  /// enforcement applies.
  static final IOS = YouTubeClient(
    clientName: 'IOS',
    clientVersion: '21.26.4',
    clientId: '5',
    userAgent:
        'com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    osName: 'iPhone',
    osVersion: '18.3.2.22D82',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
    friendlyName: 'iOS',
    includeUserAgentInContext: true,
  );

  /// iPad device variant retained for range-failure regression probes.
  static final IPADOS = IOS.copy(
    userAgent: 'com.google.ios.youtube/21.26.4 '
        '(iPad7,6; U; CPU iPadOS 17_7_10 like Mac OS X; en-US)',
    osName: 'iPadOS',
    osVersion: '17.7.10.21H450',
    deviceModel: 'iPad7,6',
    friendlyName: 'iPadOS',
  );

  /// YouTube Kids web identity. Kept in inventory pending full playback
  /// validation.
  static final WEB_KIDS = YouTubeClient(
    clientName: 'WEB_KIDS',
    clientVersion: '2.20260205.00.00',
    clientId: '76',
    userAgent: USER_AGENT_WEB,
    friendlyName: 'LinkTargetWeb Kids',
    useSignatureTimestamp: true,
  );

  /// Native YouTube Music identity. Current playback generally needs platform
  /// attestation.
  static final ANDROID_MUSIC = YouTubeClient(
    clientName: 'ANDROID_MUSIC',
    clientVersion: '5.34.51',
    clientId: '21',
    userAgent:
        'com.google.android.apps.youtube.music/5.34.51 (Linux; U; Android 11) gzip',
    osName: 'Android',
    osVersion: '11',
    androidSdkVersion: '30',
    friendlyName: 'Android Music',
    includeUserAgentInContext: true,
  );

  /// Native Studio identity retained as an experimental inventory/probe
  /// profile.
  static final ANDROID_CREATOR = YouTubeClient(
    clientName: 'ANDROID_CREATOR',
    clientVersion: '25.03.101',
    clientId: '14',
    userAgent: 'com.google.android.apps.youtube.creator/25.03.101 '
        '(Linux; U; Android 15; en_US; Pixel 9 Pro Fold; '
        'Build/AP3A.241005.015.A2; Cronet/132.0.6779.0)',
    osName: 'Android',
    osVersion: '15',
    deviceMake: 'Google',
    deviceModel: 'Pixel 9 Pro Fold',
    androidSdkVersion: '35',
    buildId: 'AP3A.241005.015.A2',
    cronetVersion: '132.0.6779.0',
    packageName: 'com.google.android.apps.youtube.creator',
    friendlyName: 'Android Studio',
    loginSupported: true,
    loginRequired: true,
    useSignatureTimestamp: true,
    includeUserAgentInContext: true,
  );

  /// Current native Android identity. Platform attestation is described by
  /// the playback manifest.
  static final ANDROID = YouTubeClient(
    clientName: 'ANDROID',
    clientVersion: '21.26.364',
    clientId: '3',
    userAgent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
    osName: 'Android',
    osVersion: '11',
    androidSdkVersion: '30',
    friendlyName: 'Android',
    loginSupported: false,
    useSignatureTimestamp: false,
    includeUserAgentInContext: true,
  );

  static final ANDROID_SABR = ANDROID.copy(
    friendlyName: 'Android SABR',
    useSabr: true,
  );

  static final WEB_REMIX_SABR = WEB_REMIX.copy(
    friendlyName: 'LinkTargetWeb Remix SABR',
    requirePoToken: true,
    poTokenBinding: PoTokenBinding.VISITOR_DATA,
    useSabr: true,
  );

  static final ANDROID_VR_SABR = ANDROID_VR_1_65_10.copy(
    friendlyName: 'Android VR SABR',
    useSabr: true,
  );

  static final VISIONOS_SABR = VISIONOS.copy(
    friendlyName: 'visionOS SABR',
    useSabr: true,
  );

  static final TVHTML5_SIMPLY_SABR = TVHTML5_SIMPLY.copy(
    friendlyName: 'TV HTML5 Simply SABR',
    useSabr: true,
  );

  static final WEB_SABR = WEB.copy(
    friendlyName: 'LinkTargetWeb SABR',
    poTokenBinding: PoTokenBinding.VIDEO_ID,
    useSabr: true,
  );

  static final WEB_SAFARI_SABR = WEB_SAFARI.copy(
    friendlyName: 'LinkTargetWeb Safari SABR',
    poTokenBinding: PoTokenBinding.VIDEO_ID,
    useSabr: true,
  );

  static final MWEB_SABR = MWEB.copy(
    friendlyName: 'Mobile LinkTargetWeb SABR',
    poTokenBinding: PoTokenBinding.VIDEO_ID,
    useSabr: true,
  );

  static final TVHTML5_SABR = TVHTML5.copy(
    friendlyName: 'TV HTML5 SABR',
    useSabr: true,
  );

  static final IOS_SABR = IOS.copy(
    friendlyName: 'iOS SABR',
    useSabr: true,
  );

  /// Cookie-oriented fallback used by current yt-dlp defaults.
  static final TVHTML5_DOWNGRADED = YouTubeClient(
    clientName: 'TVHTML5',
    clientVersion: '5.20260707',
    clientId: '7',
    userAgent: 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version',
    friendlyName: 'TV HTML5 Downgraded',
    loginSupported: true,
    useSignatureTimestamp: true,
    includeUserAgentInContext: true,
  );

  /// Tokenless TV profile from yt-dlp. Needs the web cipher; media unlocks
  /// after pre-roll ads would end.
  static final TVHTML5_SAMSUNG = TVHTML5_DOWNGRADED.copy(
    userAgent: 'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 '
        '(KHTML, like Gecko) Version/2.4.0 TV Safari/538.1',
    osName: 'Tizen',
    osVersion: '2.4.0',
    deviceMake: 'Samsung',
    deviceModel: 'UKS9800',
    friendlyName: 'TV HTML5 Samsung',
  );

  /// Historical probe identity: iOS Music client ID 26, current source
  /// evidence only.
  static final IOS_MUSIC = YouTubeClient(
    clientName: 'IOS_MUSIC',
    clientVersion: '7.27.0',
    clientId: '26',
    userAgent:
        'com.google.ios.youtubemusic/7.27.0 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)',
    osName: 'iPhone',
    osVersion: '18.1.0.22B83',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
    platform: 'MOBILE',
    friendlyName: 'iOS Music probe',
  );

  /// Historical probe identity: Android Kids client ID 18, current source
  /// evidence only.
  static final ANDROID_KIDS = YouTubeClient(
    clientName: 'ANDROID_KIDS',
    clientVersion: '7.36.1',
    clientId: '18',
    userAgent: 'com.google.android.apps.youtube.kids/7.36.1 (Linux; U; Android 11) gzip',
    osName: 'Android',
    osVersion: '11',
    androidSdkVersion: '30',
    friendlyName: 'Android Kids probe',
  );

  /// Historical probe identity: Android Producer client ID 91, current source
  /// evidence only.
  static final ANDROID_PRODUCER = YouTubeClient(
    clientName: 'ANDROID_PRODUCER',
    clientVersion: '0.111.1',
    clientId: '91',
    userAgent:
        'com.google.android.apps.youtube.producer/0.111.1 (Linux; U; Android 11) gzip',
    osName: 'Android',
    osVersion: '11',
    androidSdkVersion: '30',
    friendlyName: 'Android Producer probe',
  );

  /// ContextClient ID 92. Tokenless, but YouTube only returns muxed progressive itag
  /// 18 for it.
  static final IOS_PRODUCER = YouTubeClient(
    clientName: 'IOS_PRODUCER',
    clientVersion: '0.10',
    clientId: '92',
    userAgent:
        'com.google.ios.youtubeproducer/0.10 (iPhone16,2; U; CPU iOS 18_6_2 like Mac OS X;)',
    osName: 'iPhone',
    osVersion: '18.6.2.22G100',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
    friendlyName: 'iOS Producer progressive',
  );

  /// Historical probe identity: Media Connect Frontend client ID 95, current
  /// source evidence only.
  static final MEDIA_CONNECT_FRONTEND = YouTubeClient(
    clientName: 'MEDIA_CONNECT_FRONTEND',
    clientVersion: '0.1',
    clientId: '95',
    userAgent: 'Mozilla/5.0',
    friendlyName: 'Media Connect probe',
  );
}
