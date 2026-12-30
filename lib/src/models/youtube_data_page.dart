/// Port of `models/YouTubeDataPage.kt`.
library;

import '../json.dart';

/// data class
class YouTubeDataPage<T> {
  final List<T> items;
  final String? continuation;

  const YouTubeDataPage({required this.items, this.continuation});

  factory YouTubeDataPage.fromJson(
    Map<String, Object?> json,
    T Function(Map<String, Object?> json) decode,
  ) =>
      YouTubeDataPage<T>(
        items: (jlist(json['items']) ?? const [])
            .map((e) => jmap(e))
            .whereType<Map<String, Object?>>()
            .map(decode)
            .toList(),
        continuation: jstr(json['continuation']),
      );

  Map<String, Object?> toJson(
          Map<String, Object?> Function(T item) encode) =>
      <String, Object?>{
        'items': items.map(encode).toList(),
        if (continuation != null) 'continuation': continuation,
      };
}
