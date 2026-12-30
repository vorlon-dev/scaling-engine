/// Port of `models/response/GetSearchSuggestionsResponse.kt`.
library;

import '../../json.dart';

/// data class
class GetSearchSuggestionsResponse {
  final List<Map<String, Object?>>? contents;

  const GetSearchSuggestionsResponse({this.contents});

  factory GetSearchSuggestionsResponse.fromJson(Map<String, Object?> json) {
    final raw = jlist(json['contents']);
    if (raw == null) return const GetSearchSuggestionsResponse();
    return GetSearchSuggestionsResponse(
      contents:
          raw.map((e) => jmap(e)).whereType<Map<String, Object?>>().toList(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        if (contents != null) 'contents': contents,
      };
}
