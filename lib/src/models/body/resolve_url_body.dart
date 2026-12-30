/// Port of `models/body/ResolveUrlBody.kt`.
library;

import '../context.dart';

/// data class
class ResolveUrlBody {
  final Context context;
  final String url;

  const ResolveUrlBody({required this.context, required this.url});

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'url': url,
      };
}
