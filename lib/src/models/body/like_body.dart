/// Port of `models/body/LikeBody.kt` (with `Target` flattened to
/// `LikeBodyTarget`, as the Dart callers spell it).
library;

import '../context.dart';

/// data class
class LikeBody {
  final Context context;
  final LikeBodyTarget target;

  const LikeBody(this.context, this.target);

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'target': target.toJson(),
      };
}

/// Port of `LikeBody.Target`.
/// data class
class LikeBodyTarget {
  final String? videoId;
  final String? playlistId;

  const LikeBodyTarget({this.videoId, this.playlistId});

  static LikeBodyTarget video(String id) => LikeBodyTarget(videoId: id);

  static LikeBodyTarget playlist(String id) => LikeBodyTarget(playlistId: id);

  Map<String, Object?> toJson() => <String, Object?>{
        if (videoId != null) 'videoId': videoId,
        if (playlistId != null) 'playlistId': playlistId,
      };
}
