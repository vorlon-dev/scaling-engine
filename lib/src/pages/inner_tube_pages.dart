/// Port of `pages/InnerTubePages.kt`.
library;

import 'dart:convert';

import '../http.dart';
import '../innertube.dart';
import '../json.dart';
import '../models/youtube_client.dart';
import '../response_body.dart';
import 'page_models.dart';
import 'page_parser.dart';

const int _maxPageBytes = 4 * 1024 * 1024;

/// YouTube Music search filters, passed as the search `params`.
enum SearchFilter {
  songs('EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D'),
  videos('EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D'),
  albums('EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D'),
  artists('EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D'),
  featuredPlaylists('EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D'),
  communityPlaylists('EgeKAQQoAEABagoQAxAEEAoQCRAF'),
  podcasts('EgWKAQJQAWoKEAkQChAFEAMQBA%3D%3D'),
  episodes('EgWKAQJIAWoKEAkQChAFEAMQBA%3D%3D'),
  profiles('EgWKAQJYAWoSEAUQCRADEAQQEBAVEAoQDhAR');

  final String params;

  const SearchFilter(this.params);
}

/// Any shelf-based browse page. Library pages (`FEmusic_library_*`,
/// `FEmusic_liked_*`) need [setLogin].
extension InnerTubePages on InnerTube {
  Future<BrowsePage> browsePage(
    String browseId, {
    String? params,
    bool setLogin = false,
  }) =>
      _parse(PageParser.browsePage,
          request: () => browse(YouTubeClient.WEB_REMIX,
              browseId: browseId, params: params, setLogin: setLogin));

  /// Pass a chip's [BrowseLink.params] to open that chip.
  Future<BrowsePage> home({String? params}) =>
      browsePage('FEmusic_home', params: params);

  Future<BrowsePage> charts({String? params}) =>
      browsePage('FEmusic_charts', params: params);

  Future<BrowsePage> moodsAndGenres() =>
      browsePage('FEmusic_moods_and_genres');

  Future<BrowsePage> moreSections(
    PageContinuation continuation, {
    bool setLogin = false,
  }) =>
      _parse(PageParser.browsePage, continuation: continuation,
          request: () => browseWithVisitorData(YouTubeClient.WEB_REMIX,
              continuation: continuation.token,
              setLogin: setLogin,
              requestVisitorData: continuation.visitorData));

  Future<ArtistPage?> artistPage(String browseId) => _parse(
      (root) => PageParser.artistPage(root, browseId),
      request: () => browse(YouTubeClient.WEB_REMIX, browseId: browseId));

  Future<AlbumPage?> albumPage(String browseId) => _parse(
      (root) => PageParser.albumPage(root, browseId),
      request: () => browse(YouTubeClient.WEB_REMIX, browseId: browseId));

  /// Takes the ID with or without the `VL` prefix. Private playlists need
  /// [setLogin].
  Future<PlaylistPage?> playlistPage(
    String playlistId, {
    bool setLogin = false,
  }) {
    final browseId =
        playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    return _parse((root) => PageParser.playlistPage(root, browseId),
        request: () => browse(YouTubeClient.WEB_REMIX,
            browseId: browseId, setLogin: setLogin));
  }

  Future<PodcastPage?> podcastPage(
    String browseId, {
    bool setLogin = false,
  }) =>
      _parse((root) => PageParser.podcastPage(root, browseId),
          request: () => browse(YouTubeClient.WEB_REMIX,
              browseId: browseId, setLogin: setLogin));

  Future<ItemsPage<YTItem>> moreItems(
    PageContinuation continuation, {
    bool setLogin = false,
  }) =>
      _parse(PageParser.itemsPage, continuation: continuation,
          request: () => browseWithVisitorData(YouTubeClient.WEB_REMIX,
              continuation: continuation.token,
              setLogin: setLogin,
              requestVisitorData: continuation.visitorData));

  Future<ItemsPage<EpisodeItem>> moreEpisodes(
    PageContinuation continuation, {
    bool setLogin = false,
  }) async {
    final page = await moreItems(continuation, setLogin: setLogin);
    return ItemsPage(
        page.items.whereType<EpisodeItem>().toList(), page.continuation);
  }

  Future<SearchPage> searchPage(
    String query, {
    SearchFilter? filter,
  }) =>
      _parse(PageParser.searchPage,
          request: () => search(YouTubeClient.WEB_REMIX,
              query: query, params: filter?.params));

  Future<ItemsPage<YTItem>> moreSearchResults(PageContinuation continuation) =>
      _parse(PageParser.itemsPage, continuation: continuation,
          request: () => searchWithVisitorData(YouTubeClient.WEB_REMIX,
              continuation: continuation.token,
              requestVisitorData: continuation.visitorData));

  Future<WatchQueue> watchQueue({
    String? videoId,
    String? playlistId,
    String? params,
  }) {
    if (videoId == null && playlistId == null) {
      throw ArgumentError('A video or playlist ID is required');
    }
    return _parse(PageParser.watchQueue,
        request: () => next(YouTubeClient.WEB_REMIX,
            videoId: videoId, playlistId: playlistId, params: params));
  }

  Future<ItemsPage<SongItem>> moreQueue(
    PageContinuation continuation, {
    String? playlistId,
  }) async {
    final page = await _parse(PageParser.watchQueue, continuation: continuation,
        request: () => nextWithVisitorData(YouTubeClient.WEB_REMIX,
            playlistId: playlistId,
            continuation: continuation.token,
            requestVisitorData: continuation.visitorData));
    return page.items;
  }

  /// [browseId] is a [WatchQueue.lyricsBrowseId]. Returns null when the song
  /// has no lyrics.
  Future<Lyrics?> lyrics(String browseId) => _parse(PageParser.lyrics,
      request: () => browse(YouTubeClient.WEB_REMIX, browseId: browseId));

  Future<Lyrics?> lyricsForVideo(String videoId) async {
    final watch = await this.watchQueue(videoId: videoId);
    final browseId = watch.lyricsBrowseId;
    return browseId == null ? null : lyrics(browseId);
  }

  /// Returns null when the song only has plain [lyrics]. Only the iOS app
  /// gets timed lyrics.
  Future<SyncedLyrics?> syncedLyrics(String browseId) =>
      _parse(PageParser.syncedLyrics,
          request: () => browse(YouTubeClient.IOS_MUSIC, browseId: browseId));

  Future<SyncedLyrics?> syncedLyricsForVideo(String videoId) async {
    final watch = await this.watchQueue(videoId: videoId);
    final browseId = watch.lyricsBrowseId;
    return browseId == null ? null : syncedLyrics(browseId);
  }
}

/// Emits every page until the list ends. YouTube sometimes repeats the last
/// token instead of ending a list, so a repeated token also stops it.
///
/// ```
/// await for (final items in continuationFlow(page.items,
///     next: innerTube.moreItems)) { show(items); }
/// ```
Stream<List<T>> continuationFlow<T>(
  ItemsPage<T> first, {
  int maxPages = 100,
  required Future<ItemsPage<T>> Function(PageContinuation continuation) next,
}) async* {
  if (maxPages <= 0) throw ArgumentError('maxPages must be positive');
  final seen = <String>{};
  var page = first;
  var pages = 1;
  while (true) {
    yield page.items;
    final token = page.continuation;
    if (token == null) break;
    if (!seen.add(token.token) || pages >= maxPages) break;
    page = await next(token);
    pages++;
  }
}

// Keep a continuation response on its original visitor when YouTube omits
// responseContext.
Future<T> _parse<T>(
  InnerTube innerTube,
  T Function(Map<String, Object?> root) block, {
  PageContinuation? continuation,
  required Future<ZoozyHttpResponse> Function() request,
}) async {
  if (continuation == null) await innerTube.fetchFreshVisitorData();
  final response = await request();
  final root = _bodyAsJsonObjectLimited(response);
  final context = jmap(root['responseContext']);
  final visitor = _blankToNull(jstr(context?['visitorData'])) ??
      continuation?.visitorData;
  final contextWithVisitor = <String, Object?>{
    ...?context,
    if (visitor != null) 'visitorData': visitor,
  };
  return block(<String, Object?>{
    ...root,
    'responseContext': contextWithVisitor,
  });
}

Map<String, Object?> _bodyAsJsonObjectLimited(ZoozyHttpResponse response) {
  final text = bufferedBodyAsTextLimited(response, _maxPageBytes);
  final decoded = jsonDecode(text);
  final map = jmap(decoded);
  if (map == null) {
    throw const FormatException('Invalid response JSON');
  }
  return map;
}

String? _blankToNull(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
