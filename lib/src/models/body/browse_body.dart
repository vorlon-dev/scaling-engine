/// Port of `models/body/BrowseBody.kt`.
library;

import '../context.dart';

/// data class
class BrowseBody {
  final Context context;
  final String? browseId;
  final String? params;
  final String? continuation;

  const BrowseBody({
    required this.context,
    this.browseId,
    this.params,
    this.continuation,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        if (browseId != null) 'browseId': browseId,
        if (params != null) 'params': params,
        if (continuation != null) 'continuation': continuation,
      };
}
