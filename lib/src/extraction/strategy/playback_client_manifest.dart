/// Port of `extraction/strategy/PlaybackClientManifest.kt`.
library;

import '../../extraction_models.dart';
import '../../models/youtube_client.dart';

enum ClientLifecycle {
  STABLE,
  CANARY,
  EXPERIMENTAL,
  UNRELEASED,
  DEPRECATED,
  BROKEN,
}

enum ClientSelectionMode {
  AUTOMATIC,
  MANUAL_ONLY,
  PROBE_ONLY,
  API_ONLY,
  DISABLED,
}

enum AuthenticationPolicy {
  UNSUPPORTED,
  OPTIONAL,
  REQUIRED,
}

enum PlaybackTransport {
  DIRECT,
  SABR,
  HLS,
  DASH,

  /// Muxed audio/video file. Hosts opt in through `ContentHints.allowProgressive`.
  PROGRESSIVE,
}

enum CapabilitySupport {
  SUPPORTED,
  LIMITED,
  UNKNOWN,
  UNSUPPORTED,
}

enum JavaScriptRequirement {
  NEVER,
  RESPONSE_DEPENDENT,
  REQUIRED,
}

enum WebViewRequirement {
  NONE,
  OPTIONAL_TOKEN_MINTING,
  REQUIRED_TOKEN_MINTING,
  FULL_PLAYER,
}

enum PoTokenRequirement {
  NONE,
  OPTIONAL,
  REQUIRED,
}

enum PoTokenProviderKind {
  WEB_BOTGUARD,
  WEBPAGE_ATTESTATION,
  ANDROID_DROIDGUARD,
  IOS_ATTESTATION,
  EXTERNAL,
}

// data class
class PoTokenRule {
  final PoTokenRequirement requirement;
  final PoTokenBinding? binding;
  final Set<PoTokenProviderKind> providers;
  final bool premiumMayBypass;

  PoTokenRule({
    this.requirement = PoTokenRequirement.NONE,
    this.binding,
    Set<PoTokenProviderKind>? providers,
    this.premiumMayBypass = false,
  }) : providers = providers ?? const {} {
    if (requirement != PoTokenRequirement.NONE && binding == null) {
      throw ArgumentError('A PO token rule must declare its content binding');
    }
    if (requirement != PoTokenRequirement.NONE &&
        (providers ?? const <PoTokenProviderKind>[]).isEmpty) {
      throw ArgumentError('A PO token rule must declare at least one compatible provider');
    }
  }
}

// data class
class ClientPoTokenCapabilities {
  final PoTokenRule player;
  final PoTokenRule gvs;
  final PoTokenRule subtitles;

  ClientPoTokenCapabilities({
    PoTokenRule? player,
    PoTokenRule? gvs,
    PoTokenRule? subtitles,
  })  : player = player ?? PoTokenRule(),
        gvs = gvs ?? PoTokenRule(),
        subtitles = subtitles ?? PoTokenRule();
}

// data class
class ClientContentCapabilities {
  final CapabilitySupport normal;
  final CapabilitySupport explicit;
  final CapabilitySupport kids;
  final CapabilitySupport ageRestricted;
  final CapabilitySupport live;
  final CapabilitySupport uploads;

  const ClientContentCapabilities({
    this.normal = CapabilitySupport.SUPPORTED,
    this.explicit = CapabilitySupport.UNKNOWN,
    this.kids = CapabilitySupport.UNKNOWN,
    this.ageRestricted = CapabilitySupport.UNKNOWN,
    this.live = CapabilitySupport.UNKNOWN,
    this.uploads = CapabilitySupport.UNKNOWN,
  });

  ClientContentCapabilities copy({
    CapabilitySupport? normal,
    CapabilitySupport? explicit,
    CapabilitySupport? kids,
    CapabilitySupport? ageRestricted,
    CapabilitySupport? live,
    CapabilitySupport? uploads,
  }) =>
      ClientContentCapabilities(
        normal: normal ?? this.normal,
        explicit: explicit ?? this.explicit,
        kids: kids ?? this.kids,
        ageRestricted: ageRestricted ?? this.ageRestricted,
        live: live ?? this.live,
        uploads: uploads ?? this.uploads,
      );

  CapabilitySupport supportFor(ContentHints hints) {
    if ((hints.isUploaded == true && uploads == CapabilitySupport.UNSUPPORTED) ||
        (hints.isLive == true && live == CapabilitySupport.UNSUPPORTED) ||
        (hints.isAgeRestricted == true && ageRestricted == CapabilitySupport.UNSUPPORTED) ||
        (hints.isKidsContent == true && kids == CapabilitySupport.UNSUPPORTED) ||
        (hints.isExplicit == true && explicit == CapabilitySupport.UNSUPPORTED)) {
      return CapabilitySupport.UNSUPPORTED;
    }
    if (hints.isUploaded == true) return uploads;
    if (hints.isLive == true) return live;
    if (hints.isAgeRestricted == true) return ageRestricted;
    if (hints.isKidsContent == true) return kids;
    if (hints.isExplicit == true) return explicit;
    return normal;
  }
}

// data class
class ClientRequestCapabilities {
  final bool signatureTimestamp;
  final JavaScriptRequirement signatureCipher;
  final JavaScriptRequirement nTransform;
  final WebViewRequirement webView;
  final bool cookies;
  final bool embedded;
  final bool encryptedHostFlags;

  const ClientRequestCapabilities({
    this.signatureTimestamp = false,
    this.signatureCipher = JavaScriptRequirement.NEVER,
    this.nTransform = JavaScriptRequirement.NEVER,
    this.webView = WebViewRequirement.NONE,
    this.cookies = false,
    this.embedded = false,
    this.encryptedHostFlags = false,
  });

  ClientRequestCapabilities copy({
    bool? signatureTimestamp,
    JavaScriptRequirement? signatureCipher,
    JavaScriptRequirement? nTransform,
    WebViewRequirement? webView,
    bool? cookies,
    bool? embedded,
    bool? encryptedHostFlags,
  }) =>
      ClientRequestCapabilities(
        signatureTimestamp: signatureTimestamp ?? this.signatureTimestamp,
        signatureCipher: signatureCipher ?? this.signatureCipher,
        nTransform: nTransform ?? this.nTransform,
        webView: webView ?? this.webView,
        cookies: cookies ?? this.cookies,
        embedded: embedded ?? this.embedded,
        encryptedHostFlags: encryptedHostFlags ?? this.encryptedHostFlags,
      );
}

// data class
class PlaybackClientManifest {
  final String id;
  final String displayName;
  final YouTubeClient client;
  final ClientLifecycle lifecycle;
  final ClientSelectionMode selectionMode;
  final AuthenticationPolicy authentication;
  final Set<PlaybackTransport> transports;
  final ClientPoTokenCapabilities poTokens;
  final ClientRequestCapabilities request;
  final ClientContentCapabilities content;
  final ClientContentCapabilities benchmarkContent;
  final int priority;
  final Set<String> evidence;
  final String? notes;

  PlaybackClientManifest({
    required this.id,
    required this.displayName,
    required this.client,
    required this.lifecycle,
    required this.selectionMode,
    required this.authentication,
    required this.transports,
    ClientPoTokenCapabilities? poTokens,
    this.request = const ClientRequestCapabilities(),
    this.content = const ClientContentCapabilities(),
    ClientContentCapabilities? benchmarkContent,
    required this.priority,
    this.evidence = const {},
    this.notes,
  })  : poTokens = poTokens ?? ClientPoTokenCapabilities(),
        benchmarkContent = benchmarkContent ?? content {
    if (!RegExp(r'[A-Z0-9_]+').hasMatch(id)) {
      throw ArgumentError('Client manifest ID must be stable and uppercase: $id');
    }
    if (transports.isEmpty && selectionMode != ClientSelectionMode.API_ONLY) {
      throw ArgumentError('Playback client $id must declare at least one transport');
    }
    if (transports.contains(PlaybackTransport.SABR) != client.useSabr) {
      throw ArgumentError('Client $id disagrees with its SABR request profile');
    }
    if ((authentication != AuthenticationPolicy.UNSUPPORTED) != client.loginSupported) {
      throw ArgumentError('Client $id disagrees with its login request profile');
    }
    if ((authentication == AuthenticationPolicy.REQUIRED) != client.loginRequired) {
      throw ArgumentError('Client $id disagrees with its required-login request profile');
    }
    if (request.signatureTimestamp != client.useSignatureTimestamp) {
      throw ArgumentError('Client $id disagrees with its signature timestamp request profile');
    }
    if (request.embedded != client.isEmbedded) {
      throw ArgumentError('Client $id disagrees with its embedded request profile');
    }
    if (request.encryptedHostFlags && !request.embedded) {
      throw ArgumentError('Client $id requests encrypted host flags without an embedded player context');
    }
  }

  bool get isAutomatic => selectionMode == ClientSelectionMode.AUTOMATIC;

  bool get isPlaybackClient => selectionMode != ClientSelectionMode.API_ONLY;

  bool isProgressiveOnly() =>
      transports.length == 1 && transports.contains(PlaybackTransport.PROGRESSIVE);

  bool isAnonymousAndTokenless() =>
      authentication == AuthenticationPolicy.UNSUPPORTED &&
      !request.cookies &&
      poTokens.player.requirement == PoTokenRequirement.NONE &&
      poTokens.gvs.requirement == PoTokenRequirement.NONE;

  /// Plays from a player response alone, without the watch page or the player script.
  bool isConfigFree() =>
      isAnonymousAndTokenless() &&
      !request.signatureTimestamp &&
      !request.embedded &&
      request.signatureCipher == JavaScriptRequirement.NEVER &&
      request.nTransform == JavaScriptRequirement.NEVER;

  bool supportsProvider(Set<PoTokenProviderKind> kinds) {
    final requiredRules = [poTokens.player, poTokens.gvs]
        .where((rule) => rule.requirement == PoTokenRequirement.REQUIRED)
        .toList();
    return requiredRules.every(
      (rule) => rule.providers.any((provider) => kinds.contains(provider)),
    );
  }
}
