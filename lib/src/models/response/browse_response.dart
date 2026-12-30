/// Port of `models/response/BrowseResponse.kt`.
library;

import '../../json.dart';

/// data class
class BrowseResponse {
  final BrowseResponseContents? contents;
  final BrowseResponseContinuationContents? continuationContents;
  final BrowseResponseHeader? header;
  final Map<String, Object?>? microformat;
  final List<Object?>? onResponseReceivedActions;
  final List<Object?>? onResponseReceivedCommands;
  final List<Object?>? onResponseReceivedEndpoints;
  final Map<String, Object?>? background;

  /// Response metadata, excluded from data-class copy, equality and string
  /// output.
  Map<String, Object?>? responseContext;

  BrowseResponse({
    this.contents,
    this.continuationContents,
    this.header,
    this.microformat,
    this.onResponseReceivedActions,
    this.onResponseReceivedCommands,
    this.onResponseReceivedEndpoints,
    this.background,
    this.responseContext,
  });

  factory BrowseResponse.fromJson(Map<String, Object?> json) => BrowseResponse(
        contents: _contentsOf(json['contents']),
        continuationContents: _continuationOf(json['continuationContents']),
        header: _headerOf(json['header']),
        microformat: jmap(json['microformat']),
        onResponseReceivedActions: jlist(json['onResponseReceivedActions']),
        onResponseReceivedCommands: jlist(json['onResponseReceivedCommands']),
        onResponseReceivedEndpoints: jlist(json['onResponseReceivedEndpoints']),
        background: jmap(json['background']),
        responseContext: jmap(json['responseContext']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (contents != null) 'contents': contents!.toJson(),
        if (continuationContents != null)
          'continuationContents': continuationContents!.toJson(),
        if (header != null) 'header': header!.toJson(),
        if (microformat != null) 'microformat': microformat,
        if (onResponseReceivedActions != null)
          'onResponseReceivedActions': onResponseReceivedActions,
        if (onResponseReceivedCommands != null)
          'onResponseReceivedCommands': onResponseReceivedCommands,
        if (onResponseReceivedEndpoints != null)
          'onResponseReceivedEndpoints': onResponseReceivedEndpoints,
        if (background != null) 'background': background,
        if (responseContext != null) 'responseContext': responseContext,
      };

  /// data class

  /// data class

  /// data class
}

BrowseResponse.ContentsContents? _contentsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : BrowseResponse.ContentsContents.fromJson(map);
}

BrowseResponse.ContinuationContentsContinuationContents? _continuationOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : BrowseResponse.ContinuationContentsContinuationContents.fromJson(map);
}

BrowseResponse.HeaderHeader? _headerOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : BrowseResponse.HeaderHeader.fromJson(map);
}
class BrowseResponseContents {
  final Map<String, Object?>? singleColumnBrowseResultsRenderer;
  final Map<String, Object?>? sectionListRenderer;
  final Map<String, Object?>? twoColumnBrowseResultsRenderer;

  const BrowseResponseContents({
    this.singleColumnBrowseResultsRenderer,
    this.sectionListRenderer,
    this.twoColumnBrowseResultsRenderer,
  });

  factory BrowseResponseContents.fromJson(Map<String, Object?> json) => BrowseResponseContents(
        singleColumnBrowseResultsRenderer:
            jmap(json['singleColumnBrowseResultsRenderer']),
        sectionListRenderer: jmap(json['sectionListRenderer']),
        twoColumnBrowseResultsRenderer:
            jmap(json['twoColumnBrowseResultsRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (singleColumnBrowseResultsRenderer != null)
          'singleColumnBrowseResultsRenderer':
              singleColumnBrowseResultsRenderer,
        if (sectionListRenderer != null)
          'sectionListRenderer': sectionListRenderer,
        if (twoColumnBrowseResultsRenderer != null)
          'twoColumnBrowseResultsRenderer': twoColumnBrowseResultsRenderer,
      };
}

class BrowseResponseContinuationContents {
  final Map<String, Object?>? sectionListContinuation;
  final Map<String, Object?>? musicPlaylistShelfContinuation;
  final Map<String, Object?>? gridContinuation;
  final Map<String, Object?>? musicShelfContinuation;

  const BrowseResponseContinuationContents({
    this.sectionListContinuation,
    this.musicPlaylistShelfContinuation,
    this.gridContinuation,
    this.musicShelfContinuation,
  });

  factory BrowseResponseContinuationContents.fromJson(Map<String, Object?> json) =>
      BrowseResponseContinuationContents(
        sectionListContinuation: jmap(json['sectionListContinuation']),
        musicPlaylistShelfContinuation:
            jmap(json['musicPlaylistShelfContinuation']),
        gridContinuation: jmap(json['gridContinuation']),
        musicShelfContinuation: jmap(json['musicShelfContinuation']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (sectionListContinuation != null)
          'sectionListContinuation': sectionListContinuation,
        if (musicPlaylistShelfContinuation != null)
          'musicPlaylistShelfContinuation': musicPlaylistShelfContinuation,
        if (gridContinuation != null) 'gridContinuation': gridContinuation,
        if (musicShelfContinuation != null)
          'musicShelfContinuation': musicShelfContinuation,
      };
}

class BrowseResponseHeader {
  final Map<String, Object?>? musicImmersiveHeaderRenderer;
  final Map<String, Object?>? musicDetailHeaderRenderer;
  final Map<String, Object?>? musicEditablePlaylistDetailHeaderRenderer;
  final Map<String, Object?>? musicResponsiveHeaderRenderer;
  final Map<String, Object?>? musicVisualHeaderRenderer;
  final Map<String, Object?>? musicHeaderRenderer;

  const BrowseResponseHeader({
    this.musicImmersiveHeaderRenderer,
    this.musicDetailHeaderRenderer,
    this.musicEditablePlaylistDetailHeaderRenderer,
    this.musicResponsiveHeaderRenderer,
    this.musicVisualHeaderRenderer,
    this.musicHeaderRenderer,
  });

  factory BrowseResponseHeader.fromJson(Map<String, Object?> json) => BrowseResponseHeader(
        musicImmersiveHeaderRenderer:
            jmap(json['musicImmersiveHeaderRenderer']),
        musicDetailHeaderRenderer: jmap(json['musicDetailHeaderRenderer']),
        musicEditablePlaylistDetailHeaderRenderer:
            jmap(json['musicEditablePlaylistDetailHeaderRenderer']),
        musicResponsiveHeaderRenderer:
            jmap(json['musicResponsiveHeaderRenderer']),
        musicVisualHeaderRenderer: jmap(json['musicVisualHeaderRenderer']),
        musicHeaderRenderer: jmap(json['musicHeaderRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (musicImmersiveHeaderRenderer != null)
          'musicImmersiveHeaderRenderer': musicImmersiveHeaderRenderer,
        if (musicDetailHeaderRenderer != null)
          'musicDetailHeaderRenderer': musicDetailHeaderRenderer,
        if (musicEditablePlaylistDetailHeaderRenderer != null)
          'musicEditablePlaylistDetailHeaderRenderer':
              musicEditablePlaylistDetailHeaderRenderer,
        if (musicResponsiveHeaderRenderer != null)
          'musicResponsiveHeaderRenderer': musicResponsiveHeaderRenderer,
        if (musicVisualHeaderRenderer != null)
          'musicVisualHeaderRenderer': musicVisualHeaderRenderer,
        if (musicHeaderRenderer != null)
          'musicHeaderRenderer': musicHeaderRenderer,
      };
}
