# Zoozy

Zoozy is a pure-Dart port of [InnerTubeX](https://github.com/MetrolistGroup/innertubex)
(MetrolistGroup), a client for YouTube's InnerTube APIs. Every module of the
Kotlin Multiplatform original — requests, parsed YouTube and YouTube Music
pages, player ciphers, PO token minting, stream extraction and SABR/UMP
streaming — was converted to Dart logic, keeping class, field and method names
1:1 with the source so the two codebases can be read side by side.

## What it does

- Standard InnerTube operations: browse, search, player, next, account,
  playlists, lyrics, transcripts, notifications, captions, uploads.
- Parsed YouTube and YouTube Music pages, comments and feeds.
- Stream extraction with the playback-client director, fallback strategies
  and client health tracking.
- PO token plumbing and the page-bound token provider/minter seam.
- Player cipher deobfuscation (QuackJS seam preserved as an interface).
- SABR/UMP audio and video streaming protocol with seekable sources.
- Bounded remote bodies, strict media URL validation, isolated sessions.

## Using it

The core is pure Dart (no dependencies, no `dart:io`): the transport is
injected. `package:zoozy/io.dart` ships a `dart:io` implementation for the
VM and Flutter mobile/desktop. Flutter web users provide their own
`ZoozyHttpClient`.

```dart
import 'package:zoozy/zoozy.dart';
import 'package:zoozy/io.dart';

void main() async {
  final tube = Zoozy(IoZoozyHttpClient());

  // Search YouTube Music and parse the results page.
  final response = await tube.search(YouTubeClient.WEB_REMIX,
      query: 'radiohead');
  final page = SearchResults.parse(response);
  for (final item in page.items) {
    print(item);
  }

  tube.close();
}
```

`Zoozy` is a typedef for `InnerTube` — the port keeps the original class
names; Zoozy is the package's friendly name.

## Layout

| Dart | Ported from (Kotlin) |
| --- | --- |
| `lib/src/innertube.dart` | `InnerTube.kt` — the API client |
| `lib/src/models/**` | `models/**` — clients, locale, bodies, responses |
| `lib/src/youtube/**` | `youtube/**` — feed/channel/comment/player parsers |
| `lib/src/pages/**` | `pages/**` — YouTube Music page parser |
| `lib/src/extraction/**` | `extraction/**` — stream extraction, director, strategies, PO tokens |
| `lib/src/cipher/**` | `cipher/**` — player cipher deobfuscation |
| `lib/src/sabr/**` | `sabr/**` — SABR/UMP streaming protocol |
| `lib/src/http.dart` | Ktor `HttpClient` abstraction (`ZoozyHttpClient`) |
| `lib/src/json.dart` | `JsonPath.kt` + kotlinx JSON helpers |
| `lib/src/utils/**` | `utils/**`, SHA-1, URL parser, Mutex/StateFlow |
| `lib/io.dart` | nativeMain `expect/actual` HTTP + SHA-1 implementations |

## Differences from the Kotlin original

- **Transport**: Ktor's `HttpClient` is replaced by the `ZoozyHttpClient`
  interface (buffered `send`, streaming `openStream`, `noRedirects` views);
  `lib/io.dart` implements it over `dart:io`.
- **Concurrency**: Kotlin coroutines/`Mutex`/`StateFlow`/structured
  cancellation map to `Future`/`async`, the foundation `Mutex`, `StateFlow`,
  and cooperative `CancellationToken`/`TaskScope` (see
  `lib/src/utils/concurrency.dart`). Session-bound request cancellation is
  cooperative: generation changes are checked between retries and at
  completion, rather than interrupting in-flight sockets.
- **Player cipher JS runtime**: the Kotlin/Native QuackJS evaluation seam
  (`CipherDispatcher`) is preserved as an interface; the native JS runtime is
  not portable to Dart and must be provided by the host.
- **Serialization**: kotlinx-serialization `@Serializable` classes are
  hand-written `toJson()`/`fromJson()` ports with identical wire formats
  (nulls omitted, defaults included, unknown keys ignored when decoding).
- **Nested classes**: Dart has none, so Kotlin nested classes (e.g.
  `InnerTube.SessionSnapshot`) became top-level classes.
- The Android/iOS/native harness app is not part of the library and was not
  ported; see `example/` for a Dart CLI equivalent of the basics.

## License

GPL-3.0, inherited from InnerTubeX. See [LICENSE](LICENSE).
