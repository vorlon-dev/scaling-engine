/// Port of `models/YouTubeLocale.kt`.
library;

import '../json.dart';

/// data class
class YouTubeLocale {
  final String gl;
  final String hl;

  const YouTubeLocale({required this.gl, required this.hl});

  factory YouTubeLocale.fromJson(Map<String, Object?> json) => YouTubeLocale(
        gl: jstr(json['gl']) ?? '',
        hl: jstr(json['hl']) ?? '',
      );

  Map<String, Object?> toJson() => {'gl': gl, 'hl': hl};

  String acceptLanguageHeader() {
    // A blank language leaves the choice to YouTube; "-PL" would not be a
    // valid tag.
    if (hl.trim().isEmpty) return '*';
    final languageTag = hl.replaceAll('_', '-');
    final regionalTag = languageTag.contains('-') || gl.isEmpty
        ? languageTag
        : '$languageTag-$gl';
    final fallback = languageTag.substringBefore('-');
    return regionalTag == fallback
        ? regionalTag
        : '$regionalTag,$fallback;q=0.9';
  }
}
