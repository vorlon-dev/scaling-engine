/// Port of `models/Context.kt`.
library;

import '../json.dart';

/// data class
class Context {
  final ContextClient client;
  final ContextThirdParty? thirdParty;
  final ContextRequest request;
  final ContextUser user;

  const Context({
    required this.client,
    this.thirdParty,
    this.request = const ContextRequest(),
    this.user = const ContextUser(),
  });

  factory Context.fromJson(Map<String, Object?> json) => Context(
        client: ContextClient.fromJson(jmap(json['client']) ?? const {}),
        thirdParty: _thirdPartyOf(json['thirdParty']),
        request: _requestOf(json['request']) ?? const ContextRequest(),
        user: _userOf(json['user']) ?? const ContextUser(),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'client': client.toJson(),
        if (thirdParty != null) 'thirdParty': thirdParty!.toJson(),
        'request': request.toJson(),
        'user': user.toJson(),
      };

  /// data class

  /// data class

  /// data class

  /// data class
}

List<String> _stringListOf(Object? value) =>
    (jlist(value) ?? const []).map(jstr).whereType<String>().toList();

Context.ThirdPartyThirdParty? _thirdPartyOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Context.ThirdPartyThirdParty.fromJson(map);
}

Context.RequestRequest? _requestOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Context.RequestRequest.fromJson(map);
}

Context.UserUser? _userOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : Context.UserUser.fromJson(map);
}
class ContextClient {
  final String clientName;
  final String clientVersion;
  final String? userAgent;
  final String? osName;
  final String? osVersion;
  final String? deviceMake;
  final String? deviceModel;
  final String? androidSdkVersion;
  final String? platform;

  // InnerTube answers 400 for an empty gl or hl but accepts null, so a
  // blank locale part is sent as null.
  final String? gl;
  final String? hl;
  final String? visitorData;

  const ContextClient({
    required this.clientName,
    required this.clientVersion,
    this.userAgent,
    this.osName,
    this.osVersion,
    this.deviceMake,
    this.deviceModel,
    this.androidSdkVersion,
    this.platform,
    this.gl,
    this.hl,
    this.visitorData,
  });

  factory ContextClient.fromJson(Map<String, Object?> json) => ContextClient(
        clientName: jstr(json['clientName']) ?? '',
        clientVersion: jstr(json['clientVersion']) ?? '',
        userAgent: jstr(json['userAgent']),
        osName: jstr(json['osName']),
        osVersion: jstr(json['osVersion']),
        deviceMake: jstr(json['deviceMake']),
        deviceModel: jstr(json['deviceModel']),
        androidSdkVersion: jstr(json['androidSdkVersion']),
        platform: jstr(json['platform']),
        gl: jstr(json['gl']),
        hl: jstr(json['hl']),
        visitorData: jstr(json['visitorData']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'clientName': clientName,
        'clientVersion': clientVersion,
        if (userAgent != null) 'userAgent': userAgent,
        if (osName != null) 'osName': osName,
        if (osVersion != null) 'osVersion': osVersion,
        if (deviceMake != null) 'deviceMake': deviceMake,
        if (deviceModel != null) 'deviceModel': deviceModel,
        if (androidSdkVersion != null)
          'androidSdkVersion': androidSdkVersion,
        if (platform != null) 'platform': platform,
        if (gl != null) 'gl': gl,
        if (hl != null) 'hl': hl,
        if (visitorData != null) 'visitorData': visitorData,
      };
}

class ContextThirdParty {
  final String embedUrl;

  const ContextThirdParty({required this.embedUrl});

  factory ContextThirdParty.fromJson(Map<String, Object?> json) =>
      ContextThirdParty(embedUrl: jstr(json['embedUrl']) ?? '');

  Map<String, Object?> toJson() => {'embedUrl': embedUrl};
}

class ContextRequest {
  final List<String> internalExperimentFlags;
  final bool useSsl;

  const ContextRequest({
    this.internalExperimentFlags = const [],
    this.useSsl = true,
  });

  factory ContextRequest.fromJson(Map<String, Object?> json) => ContextRequest(
        internalExperimentFlags: _stringListOf(json['internalExperimentFlags']),
        useSsl: jbool(json['useSsl']) ?? true,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'internalExperimentFlags': internalExperimentFlags,
        'useSsl': useSsl,
      };
}

class ContextUser {
  final bool lockedSafetyMode;
  final String? onBehalfOfUser;

  const ContextUser({this.lockedSafetyMode = false, this.onBehalfOfUser});

  factory ContextUser.fromJson(Map<String, Object?> json) => ContextUser(
        lockedSafetyMode: jbool(json['lockedSafetyMode']) ?? false,
        onBehalfOfUser: jstr(json['onBehalfOfUser']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'lockedSafetyMode': lockedSafetyMode,
        if (onBehalfOfUser != null) 'onBehalfOfUser': onBehalfOfUser,
      };
}
