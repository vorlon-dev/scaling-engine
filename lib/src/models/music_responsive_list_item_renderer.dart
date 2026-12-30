/// Port of `models/MusicResponsiveListItemRenderer.kt`.
library;

import '../json.dart';
import 'runs.dart';

/// data class
class MusicResponsiveListItemRenderer {
  final List<FlexColumn> flexColumns;
  final ThumbnailRenderer? thumbnail;
  final PlaylistItemData? playlistItemData;
  final NavigationEndpoint? navigationEndpoint;

  const MusicResponsiveListItemRenderer({
    required this.flexColumns,
    this.thumbnail,
    this.playlistItemData,
    this.navigationEndpoint,
  });

  factory MusicResponsiveListItemRenderer.fromJson(Map<String, Object?> json) =>
      MusicResponsiveListItemRenderer(
        flexColumns: _flexColumnsOf(json['flexColumns']),
        thumbnail: _thumbnailRendererOf(json['thumbnail']),
        playlistItemData: _playlistItemDataOf(json['playlistItemData']),
        navigationEndpoint: _endpointOf(json['navigationEndpoint']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'flexColumns': flexColumns.map((c) => c.toJson()).toList(),
        if (thumbnail != null) 'thumbnail': thumbnail!.toJson(),
        if (playlistItemData != null)
          'playlistItemData': playlistItemData!.toJson(),
        if (navigationEndpoint != null)
          'navigationEndpoint': navigationEndpoint!.toJson(),
      };

  /// data class

  /// data class
}

/// data class
class ThumbnailRenderer {
  final MusicThumbnailRenderer? musicThumbnailRenderer;

  const ThumbnailRenderer({this.musicThumbnailRenderer});

  factory ThumbnailRenderer.fromJson(Map<String, Object?> json) =>
      ThumbnailRenderer(
        musicThumbnailRenderer: _musicThumbnailOf(json['musicThumbnailRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (musicThumbnailRenderer != null)
          'musicThumbnailRenderer': musicThumbnailRenderer!.toJson(),
      };

  /// data class
}
class FlexColumn {
  final MusicResponsiveListItemFlexColumnRenderer
      musicResponsiveListItemFlexColumnRenderer;

  const FlexColumn({required this.musicResponsiveListItemFlexColumnRenderer});

  factory FlexColumn.fromJson(Map<String, Object?> json) => FlexColumn(
        musicResponsiveListItemFlexColumnRenderer:
            MusicResponsiveListItemFlexColumnRenderer.fromJson(
                jmap(json['musicResponsiveListItemFlexColumnRenderer']) ??
                    const {}),
      );

  Map<String, Object?> toJson() => {
        'musicResponsiveListItemFlexColumnRenderer':
            musicResponsiveListItemFlexColumnRenderer.toJson(),
      };

  /// data class
}

class MusicResponsiveListItemFlexColumnRenderer {
  final Runs? text;

  const MusicResponsiveListItemFlexColumnRenderer({this.text});

  factory MusicResponsiveListItemFlexColumnRenderer.fromJson(
          Map<String, Object?> json) =>
      MusicResponsiveListItemFlexColumnRenderer(
        text: _runsOf(json['text']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (text != null) 'text': text!.toJson(),
      };
}

class PlaylistItemData {
  final String videoId;
  final String? playlistSetVideoId;

  const PlaylistItemData({required this.videoId, this.playlistSetVideoId});

  factory PlaylistItemData.fromJson(Map<String, Object?> json) =>
      PlaylistItemData(
        videoId: jstr(json['videoId']) ?? '',
        playlistSetVideoId: jstr(json['playlistSetVideoId']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'videoId': videoId,
        if (playlistSetVideoId != null)
          'playlistSetVideoId': playlistSetVideoId,
      };
}

class MusicThumbnailRenderer {
  final Thumbnails thumbnail;

  const MusicThumbnailRenderer({required this.thumbnail});

  factory MusicThumbnailRenderer.fromJson(Map<String, Object?> json) =>
      MusicThumbnailRenderer(
        thumbnail: Thumbnails.fromJson(jmap(json['thumbnail']) ?? const {}),
      );

  Map<String, Object?> toJson() => {'thumbnail': thumbnail.toJson()};
}
