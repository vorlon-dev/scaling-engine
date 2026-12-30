/// Port of `models/body/EditPlaylistBody.kt` including the `TranscriptAction` object.
library;

import '../context.dart';
import '../playlist_privacy.dart';

/// data class
class EditPlaylistBody {
  final Context context;
  final String playlistId;
  final List<Map<String, Object?>> actions;

  const EditPlaylistBody(this.context, this.playlistId, this.actions);

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'playlistId': playlistId,
        'actions': actions,
      };
}

/// Port of the `TranscriptAction` object: playlist edit actions as raw JSON objects.
class TranscriptAction {
  TranscriptAction._();

  static Map<String, Object?> addVideoAction(String addedVideoId) =>
      <String, Object?>{
        'action': 'ACTION_ADD_VIDEO',
        'addedVideoId': addedVideoId,
      };

  static Map<String, Object?> addPlaylistAction(String addedFullListId) =>
      <String, Object?>{
        'action': 'ACTION_ADD_PLAYLIST',
        'addedFullListId': addedFullListId,
      };

  static Map<String, Object?> moveVideoAction({
    required String setVideoId,
    String? movedSetVideoIdSuccessor,
  }) =>
      <String, Object?>{
        'action': 'ACTION_MOVE_VIDEO_BEFORE',
        'setVideoId': setVideoId,
        if (movedSetVideoIdSuccessor != null)
          'movedSetVideoIdSuccessor': movedSetVideoIdSuccessor,
      };

  static Map<String, Object?> removeVideoAction({
    required String setVideoId,
    required String removedVideoId,
  }) =>
      <String, Object?>{
        'action': 'ACTION_REMOVE_VIDEO',
        'setVideoId': setVideoId,
        'removedVideoId': removedVideoId,
      };

  static Map<String, Object?> renamePlaylistAction(String playlistName) =>
      <String, Object?>{
        'action': 'ACTION_SET_PLAYLIST_NAME',
        'playlistName': playlistName,
      };

  static Map<String, Object?> setPlaylistDescriptionAction(
          String playlistDescription) =>
      <String, Object?>{
        'action': 'ACTION_SET_PLAYLIST_DESCRIPTION',
        'playlistDescription': playlistDescription,
      };

  static Map<String, Object?> setPlaylistPrivacyAction(
          PlaylistPrivacy privacy) =>
      <String, Object?>{
        'action': 'ACTION_SET_PLAYLIST_PRIVACY',
        'playlistPrivacy': privacy.name,
      };

  static Map<String, Object?> createCollaborationInviteAction() =>
      <String, Object?>{
        'action': 'ACTION_CREATE_COLLABORATION_INVITE_LINK',
      };

  static Map<String, Object?> stopCollaborationAction() =>
      <String, Object?>{
        'action': 'ACTION_SET_CLOSED_TO_CONTRIBUTIONS',
        'closedToContributions': true,
      };

  static Map<String, Object?> joinCollaborationAction(String token) =>
      <String, Object?>{
        'action': 'ACTION_JOIN_COLLABORATION',
        'joinCollaborationToken': token,
      };

  static Map<String, Object?> setCustomThumbnailAction(
          String encryptedBlobId) =>
      <String, Object?>{
        'action': 'ACTION_SET_CUSTOM_THUMBNAIL',
        'addedCustomThumbnail': <String, Object?>{
          'playlistScottyEncryptedBlobId': encryptedBlobId,
        },
      };

  static Map<String, Object?> removeCustomThumbnailAction() =>
      <String, Object?>{
        'action': 'ACTION_REMOVE_CUSTOM_THUMBNAIL',
      };
}
