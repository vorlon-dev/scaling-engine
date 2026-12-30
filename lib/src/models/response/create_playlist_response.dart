/// Port of `models/response/CreatePlaylistResponse.kt`.
library;

import '../../json.dart';

/// data class
class CreatePlaylistResponse {
  final String playlistId;

  const CreatePlaylistResponse({required this.playlistId});

  factory CreatePlaylistResponse.fromJson(Map<String, Object?> json) =>
      CreatePlaylistResponse(playlistId: jstr(json['playlistId']) ?? '');

  Map<String, Object?> toJson() => {'playlistId': playlistId};
}
