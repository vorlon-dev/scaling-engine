/// Port of `models/AccountInfo.kt`.
library;

import '../json.dart';

/// data class
class AccountInfo {
  final String name;
  final String? email;
  final String? channelHandle;
  final String? thumbnailUrl;

  const AccountInfo({
    required this.name,
    this.email,
    this.channelHandle,
    this.thumbnailUrl,
  });

  factory AccountInfo.fromJson(Map<String, Object?> json) => AccountInfo(
        name: jstr(json['name']) ?? '',
        email: jstr(json['email']),
        channelHandle: jstr(json['channelHandle']),
        thumbnailUrl: jstr(json['thumbnailUrl']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        if (email != null) 'email': email,
        if (channelHandle != null) 'channelHandle': channelHandle,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      };
}
