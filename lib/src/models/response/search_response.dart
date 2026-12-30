/// Port of `models/response/SearchResponse.kt`.
library;

import '../../json.dart';

/// data class
class SearchResponse {
  final BrowseResponseContents? contents;
  final BrowseResponseContinuationContents? continuationContents;

  const SearchResponse({this.contents, this.continuationContents});

  factory SearchResponse.fromJson(Map<String, Object?> json) => SearchResponse(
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

SearchResponse.ContentsContents? _contentsOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : SearchResponse.ContentsContents.fromJson(map);
}

SearchResponse.ContinuationContentsContinuationContents? _continuationOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : SearchResponse.ContinuationContentsContinuationContents.fromJson(map);
}
class BrowseResponseContents {
  final Map<String, Object?>? tabbedSearchResultsRenderer;
  final Map<String, Object?>? sectionListRenderer;

  const BrowseResponseContents({
    this.tabbedSearchResultsRenderer,
    this.sectionListRenderer,
  });

  factory BrowseResponseContents.fromJson(Map<String, Object?> json) => BrowseResponseContents(
        tabbedSearchResultsRenderer:
            jmap(json['tabbedSearchResultsRenderer']),
        sectionListRenderer: jmap(json['sectionListRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (tabbedSearchResultsRenderer != null)
          'tabbedSearchResultsRenderer': tabbedSearchResultsRenderer,
        if (sectionListRenderer != null)
          'sectionListRenderer': sectionListRenderer,
      };
}

class BrowseResponseContinuationContents {
  final Map<String, Object?>? musicShelfContinuation;

  const BrowseResponseContinuationContents({this.musicShelfContinuation});

  factory BrowseResponseContinuationContents.fromJson(Map<String, Object?> json) =>
      BrowseResponseContinuationContents(
        musicShelfContinuation: jmap(json['musicShelfContinuation']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (musicShelfContinuation != null)
          'musicShelfContinuation': musicShelfContinuation,
      };
}
