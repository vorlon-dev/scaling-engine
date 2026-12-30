/// Port of `models/body/CreateCommentReplyBody.kt`.
library;

import '../context.dart';

/// data class
class CreateCommentReplyBody {
  final Context context;
  final String commentText;
  final String createReplyParams;

  const CreateCommentReplyBody({
    required this.context,
    required this.commentText,
    required this.createReplyParams,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'commentText': commentText,
        'createReplyParams': createReplyParams,
      };
}
