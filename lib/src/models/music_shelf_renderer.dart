/// Port of `models/MusicShelfRenderer.kt`.
library;

import '../json.dart';
import 'music_responsive_list_item_renderer.dart';

/// data class
class MusicShelfRenderer {
  final Runs? title;
  final List<MusicShelfContent>? contents;

  const MusicShelfRenderer({this.title, this.contents});

  factory MusicShelfRenderer.fromJson(Map<String, Object?> json) =>
      MusicShelfRenderer(
        title: _runsOf(json['title']),
        contents: _contentsOf(json['contents']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (title != null) 'title': title!.toJson(),
        if (contents != null)
          'contents': contents!.map((c) => c.toJson()).toList(),
      };

  /// data class
}
class MusicShelfContent {
  final MusicResponsiveListItemRenderer? musicResponsiveListItemRenderer;

  const MusicShelfContent({this.musicResponsiveListItemRenderer});

  factory MusicShelfContent.fromJson(Map<String, Object?> json) => MusicShelfContent(
        musicResponsiveListItemRenderer: _itemOf(
            json['musicResponsiveListItemRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (musicResponsiveListItemRenderer != null)
          'musicResponsiveListItemRenderer':
              musicResponsiveListItemRenderer!.toJson(),
      };
}
