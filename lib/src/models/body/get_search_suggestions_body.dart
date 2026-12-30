/// Port of `models/body/GetSearchSuggestionsBody.kt`.
library;

import '../context.dart';

/// data class
class GetSearchSuggestionsBody {
  final Context context;
  final String input;

  const GetSearchSuggestionsBody({
    required this.context,
    required this.input,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'input': input,
      };
}
