/// Port of `models/body/GetQueueBody.kt`.
library;

import '../context.dart';

/// data class
class GetQueueBody {
  final Context context;
  final List<String>? videoIds;
  final String? playlistId;

  const GetQueueBody({
    required this.context,
    this.videoIds,
    this.playlistId,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        if (videoIds != null) 'videoIds': videoIds,
        if (playlistId != null) 'playlistId': playlistId,
      };
}
