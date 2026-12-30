/// Port of `models/DefaultYouTubeLocale.kt` (expect) and its platform
/// actuals (`DefaultYouTubeLocale.native.kt`, `DefaultYouTubeLocale.jvm.kt`).
///
/// The Kotlin original reads the platform locale through `NSLocale` /
/// `java.util.Locale` and maps it with [youTubeLocale]. The pure-Dart core
/// has no platform locale API and must not hardcode a fallback, so the
/// default is a blank locale: YouTube then picks language and region from
/// the network address. Callers can supply a real one, e.g.
/// `youTubeLocale(['en-US'])`.
library;

import 'youtube_locale.dart';

const YouTubeLocale defaultYouTubeLocale = YouTubeLocale(gl: '', hl: '');
