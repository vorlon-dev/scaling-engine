/// Port of `models/body/PerformCommentActionBody.kt`.
library;

import '../context.dart';

/// data class
class PerformCommentActionBody {
  final Context context;
  final List<String> actions;

  const PerformCommentActionBody({
    required this.context,
    required this.actions,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'actions': actions,
      };
}
