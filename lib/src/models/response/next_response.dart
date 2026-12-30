/// Port of `models/response/NextResponse.kt`.
library;

import '../../json.dart';

/// data class
class NextResponse {
  final BrowseResponseContents? contents;
  final BrowseResponseContinuationContents? continuationContents;

  const NextResponse({this.contents, this.continuationContents});

  factory NextResponse.fromJson(Map<String, Object?> json) => NextResponse(
        contents: _contentsOf(json['contents']),
        continuationContents: _continuationOf(json['continuationContents']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (contents != null) 'contents': contents!.toJson(),
        if (continuationContents != null)
          'continuationContents': continuationContents!.toJson(),
      };

  /// data class

  /// data class
}

NextResponse.ContentsContents? _contentsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : NextResponse.ContentsContents.fromJson(map);
}

NextResponse.ContinuationContentsContinuationContents? _continuationOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : NextResponse.ContinuationContentsContinuationContents.fromJson(map);
}
class BrowseResponseContents {
  final Map<String, Object?>? singleColumnMusicWatchNextResultsRenderer;
  final Map<String, Object?>? twoColumnWatchNextResults;

  const BrowseResponseContents({
    this.singleColumnMusicWatchNextResultsRenderer,
    this.twoColumnWatchNextResults,
  });

  factory BrowseResponseContents.fromJson(Map<String, Object?> json) => BrowseResponseContents(
        singleColumnMusicWatchNextResultsRenderer:
            jmap(json['singleColumnMusicWatchNextResultsRenderer']),
        twoColumnWatchNextResults: jmap(json['twoColumnWatchNextResults']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (singleColumnMusicWatchNextResultsRenderer != null)
          'singleColumnMusicWatchNextResultsRenderer':
              singleColumnMusicWatchNextResultsRenderer,
        if (twoColumnWatchNextResults != null)
          'twoColumnWatchNextResults': twoColumnWatchNextResults,
      };
}

class BrowseResponseContinuationContents {
  final Map<String, Object?>? playlistPanelContinuation;

  const BrowseResponseContinuationContents({this.playlistPanelContinuation});

  factory BrowseResponseContinuationContents.fromJson(Map<String, Object?> json) =>
      BrowseResponseContinuationContents(
        playlistPanelContinuation: jmap(json['playlistPanelContinuation']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (playlistPanelContinuation != null)
          'playlistPanelContinuation': playlistPanelContinuation,
      };
}
