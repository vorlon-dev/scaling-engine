/// Port of `models/body/CreatePlaylistBody.kt`.
library;

import '../context.dart';

/// data class
class CreatePlaylistBody {
  final Context context;
  final String title;
  final String privacyStatus;
  final List<String>? videoIds;

  const CreatePlaylistBody(this.context, this.title, this.privacyStatus,
      [this.videoIds]);

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'title': title,
        'privacyStatus': privacyStatus,
        if (videoIds != null) 'videoIds': videoIds,
      };
}
