/// Port of `models/body/SubscribeBody.kt`.
library;

import '../context.dart';

/// data class
class SubscribeBody {
  final Context context;
  final List<String> channelIds;
  final String? params;

  const SubscribeBody(this.context, this.channelIds, [this.params]);

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'channelIds': channelIds,
        if (params != null) 'params': params,
      };
}
