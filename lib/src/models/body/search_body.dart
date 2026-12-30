/// Port of `models/body/SearchBody.kt`.
library;

import '../context.dart';

/// data class
class SearchBody {
  final Context context;
  final String? query;
  final String? params;

  const SearchBody({required this.context, this.query, this.params});

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        if (query != null) 'query': query,
        if (params != null) 'params': params,
      };
}
