/// Port of `models/response/ImageUploadResponse.kt`.
library;

import '../../json.dart';

/// data class
class ImageUploadResponse {
  final String encryptedBlobId;

  const ImageUploadResponse({required this.encryptedBlobId});

  factory ImageUploadResponse.fromJson(Map<String, Object?> json) =>
      ImageUploadResponse(encryptedBlobId: jstr(json['encryptedBlobId']) ?? '');

  Map<String, Object?> toJson() => {'encryptedBlobId': encryptedBlobId};
}
