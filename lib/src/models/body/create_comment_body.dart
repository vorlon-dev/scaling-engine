/// Port of `models/body/CreateCommentBody.kt`.
library;

import '../context.dart';

/// data class
class CreateCommentBody {
  final Context context;
  final String commentText;
  final String createCommentParams;

  const CreateCommentBody({
    required this.context,
    required this.commentText,
    required this.createCommentParams,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'commentText': commentText,
        'createCommentParams': createCommentParams,
      };
}
