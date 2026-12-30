/// Port of `models/YouTubeLanguages.kt`.
library;

import '../utils/iterable.dart';
import 'youtube_locale.dart';

/// Every language in YouTube's own picker, by its current ISO code.
final Set<String> _LANGUAGES = Set.of(
  ('af am ar as az be bg bn bs ca cs da de el en es et eu fa fi fil fr gl gu '
          'he hi hr hu hy id is it ja ka kk km kn ko ky '
          'lo lt lv mk ml mn mr ms my ne nl no or pa pl pt ro ru si sk sl sq '
          'sr sv sw ta te th tr uk ur uz vi zh zu')
      .split(' '),
);

/// Codes that Java and older Android versions still report, and Norwegian,
/// which YouTube has only one of.
const Map<String, String> _LANGUAGE_ALIASES = {
  'iw': 'he',
  'in': 'id',
  'tl': 'fil',
  'nb': 'no',
  'nn': 'no',
  'mo': 'ro',
};

const Set<String> _REGIONAL_LANGUAGES = {
  'en-GB',
  'en-IN',
  'es-US',
  'fr-CA',
  'pt-PT',
};

final Set<String> _LATIN_AMERICA =
    Set.of('AR BO CL CO CR CU DO EC GT HN MX NI PA PE PR PY SV UY VE 419'
        .split(' '));

/// The language and region to request for a user who prefers [languageTags],
/// best first.
///
/// YouTube answers 400 to a language it does not know, and devices produce
/// plenty of those: English in Poland is `en-PL`, and choosing Celsius in the
/// system settings gives `pl-PL-u-mu-celsius`. A part nothing matches stays
/// blank. InnerTubeX leaves blank parts out of requests, and YouTube then
/// picks one from the network address.
YouTubeLocale youTubeLocale(List<String> languageTags) {
  final tags = languageTags.map(_LanguageTag.new).toList();
  var gl = '';
  var hl = '';
  // Numeric regions such as 150 for Europe are not countries.
  for (final tag in tags) {
    if (tag.region.length == 2) {
      gl = tag.region;
      break;
    }
  }
  for (final tag in tags) {
    final language = tag.youTubeLanguage();
    if (language != null) {
      hl = language;
      break;
    }
  }
  return YouTubeLocale(gl: gl, hl: hl);
}

class _LanguageTag {
  // Everything after a single-character subtag is an extension such as
  // `u-mu-celsius`.
  late final List<String> _subtags;
  late final String _language;
  late final String _script;
  late final String region;

  _LanguageTag(String tag) {
    _subtags = tag
        .substringBefore('@')
        .split(RegExp(r'[-_]'))
        .takeWhile((it) => it.length > 1)
        .toList();
    _language = (_subtags.isEmpty ? '' : _subtags[0]).toLowerCase();
    _script = (_subtags
                .skip(1)
                .firstWhereOrNull((it) => it.length == 4 && _isAsciiLetters(it)) ??
            '')
        .toLowerCase();
    region = (_subtags
            .skip(1)
            .firstWhereOrNull((it) =>
                (it.length == 2 && _isAsciiLetters(it)) ||
                (it.length == 3 && _isAsciiDigits(it))) ??
        '')
        .toUpperCase();
  }

  String? youTubeLanguage() {
    final known = _LANGUAGE_ALIASES[_language] ?? _language;
    if (!_LANGUAGES.contains(known)) return null;
    if (known == 'zh') {
      if (_script == 'hans') return 'zh-CN';
      if (region == 'HK' || region == 'MO') return 'zh-HK';
      if (region == 'TW' || _script == 'hant') return 'zh-TW';
      return 'zh-CN';
    }
    if (known == 'sr' && _script == 'latn') return 'sr-Latn';
    if (known == 'es' && _LATIN_AMERICA.contains(region)) return 'es-419';
    if (_REGIONAL_LANGUAGES.contains('$known-$region')) return '$known-$region';
    return known;
  }
}

bool _isAsciiLetters(String value) =>
    value.isNotEmpty && RegExp(r'^[A-Za-z]+$').hasMatch(value);

bool _isAsciiDigits(String value) =>
    value.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(value);
