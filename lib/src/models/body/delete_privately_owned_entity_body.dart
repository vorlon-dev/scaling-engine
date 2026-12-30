/// Port of `models/body/DeletePrivatelyOwnedEntityBody.kt`.
library;

import '../context.dart';

/// data class
class DeletePrivatelyOwnedEntityBody {
  final Context context;
  final String entityId;

  const DeletePrivatelyOwnedEntityBody({
    required this.context,
    required this.entityId,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        'entityId': entityId,
      };
}
