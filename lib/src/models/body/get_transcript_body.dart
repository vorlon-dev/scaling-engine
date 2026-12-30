/// Port of `models/body/GetTranscriptBody.kt`.
library;

import '../context.dart';

/// data class
class GetTranscriptBody {
  final Context context;
  final String params;

  const GetTranscriptBody({required this.context, required this.params});

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'params': params,
      };
}
