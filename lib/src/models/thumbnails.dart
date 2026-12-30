/// Port of `models/Thumbnails.kt`.
library;

import '../json.dart';

/// data class
class Thumbnails {
  final List<Thumbnail> thumbnails;

  const Thumbnails({required this.thumbnails});

  factory Thumbnails.fromJson(Map<String, Object?> json) => Thumbnails(
        thumbnails: _thumbnailsOf(json['thumbnails']),
      );

  Map<String, Object?> toJson() =>
      {'thumbnails': thumbnails.map((t) => t.toJson()).toList()};
}

/// data class
class Thumbnail {
  final String url;
  final int? width;
  final int? height;

  const Thumbnail({required this.url, this.width, this.height});

  factory Thumbnail.fromJson(Map<String, Object?> json) => Thumbnail(
        url: jstr(json['url']) ?? '',
        width: jint(json['width']),
        height: jint(json['height']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'url': url,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
      };
}

List<Thumbnail> _thumbnailsOf(Object? value) {
  final list = jlist(value) ?? const [];
  return list
      .map((e) => jmap(e))
      .whereType<Map<String, Object?>>()
      .map(Thumbnail.fromJson)
      .toList();
}
