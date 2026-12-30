/// Port of `models/body/PlaylistDeleteBody.kt`.
library;

import '../context.dart';

/// data class
class PlaylistDeleteBody {
  final Context context;
  final String playlistId;

  const PlaylistDeleteBody({
    required this.context,
    required this.playlistId,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'playlistId': playlistId,
      };
}
