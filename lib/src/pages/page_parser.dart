/// Port of `pages/PageParser.kt` — the YouTube Music page parser.
///
/// Shelves are looked up by renderer name anywhere in the response, so a
/// shelf moving to another tab or column doesn't break parsing.
library;

import '../json.dart';
import '../utils/iterable.dart';
import 'page_models.dart';

const Map<String, Object?> _SEPARATOR = {'text': ' • '};

final RegExp _YEAR = RegExp(r'\d{4}');
final RegExp _CLOCK = RegExp(r'\d{1,3}(?::\d{2}){1,2}');

const Set<String> _SHELVES = {
  'musicCarouselShelfRenderer',
  'musicImmersiveCarouselShelfRenderer',
  'musicShelfRenderer',
  'musicPlaylistShelfRenderer',
  'musicCardShelfRenderer',
  'gridRenderer',
  'musicShelfContinuation',
  'musicPlaylistShelfContinuation',
  'gridContinuation',
};

const Set<String> _LIST_SHELVES = {'musicPlaylistShelfRenderer', 'musicShelfRenderer'};

const Set<String> _SKIPPED_KEYS = {
  'responseContext',
  'frameworkUpdates',
  'microformat',
  'menu',
  'trackingParams',
};

const List<String> _PLAYLIST_PREFIXES = ['VL', 'PL', 'RD', 'OLAK5uy_'];

const Set<String> _HEADERS = {
  'musicImmersiveHeaderRenderer',
  'musicVisualHeaderRenderer',
  'musicDetailHeaderRenderer',
  'musicResponsiveHeaderRenderer',
  'musicHeaderRenderer',
};

class PageParser {
  PageParser._();

  static BrowsePage browsePage(Map<String, Object?> root) {
    final sectionList = jmap(at(root, ['continuationContents', 'sectionListContinuation'])) ??
        _findObject(root, 'sectionListRenderer');
    return BrowsePage(
      title: _text(_header(root)?['title']),
      chips: _findObjects(root, const {'chipCloudChipRenderer'})
          .map((shelf) => _browseLink(shelf.$2))
          .whereType<BrowseLink>()
          .toList(),
      sections: _sections(root),
      continuation: _cursor(_continuationIn(sectionList), root),
    );
  }

  static ArtistPage? artistPage(Map<String, Object?> root, String browseId) {
    final headerObj = _header(root);
    if (headerObj == null) return null;
    final title = _text(headerObj['title']);
    if (title == null) return null;
    final self = [ArtistRef(title, browseId)];
    return ArtistPage(
      artist: ArtistItem(
          id: browseId, title: title, thumbnail: _thumbnailOf(headerObj)),
      description: _descriptionOf(headerObj) ??
          _text(_findObject(root, 'musicDescriptionShelfRenderer')?['description']),
      subscriberCountText:
          _text(_findObject(headerObj, 'subscribeButtonRenderer')?['subscriberCountText']) ??
              _text(headerObj['monthlyListenerCount']),
      // Album cards on an artist's own page leave the artist out.
      sections: _sections(root)
          .map((section) => section.copy(
                items: section.items
                    .map((it) => it is AlbumItem && it.artists.isEmpty
                        ? it.copy(artists: self)
                        : it)
                    .toList(),
              ))
          .toList(),
    );
  }

  static AlbumPage? albumPage(Map<String, Object?> root, String browseId) {
    final headerObj = _header(root);
    if (headerObj == null) return null;
    final title = _text(headerObj['title']);
    if (title == null) return null;
    final artists =
        _metadata(_runs(headerObj['straplineTextOne']), artistFallback: true)
            .artists;
    final subtitle = _runs(headerObj['subtitle']);
    final playlistId =
        _findString(_findObject(headerObj, 'playNavigationEndpoint'), 'playlistId') ??
            _s(_findObject(headerObj, 'watchPlaylistEndpoint'), 'playlistId') ??
            _afterList(_findString(root['microformat'], 'urlCanonical'));
    final album = AlbumItem(
      id: browseId,
      title: title,
      thumbnail: _thumbnailOf(headerObj),
      artists: artists,
      year: _metadata(subtitle).year,
      playlistId: playlistId,
      explicit: _hasExplicitBadge(headerObj),
    );
    final shelves = _shelves(root);
    final main = shelves.firstWhereOrNull((s) => _LIST_SHELVES.contains(s.$1));
    final mainSection = main == null ? null : _section(main, root);
    final songs = (mainSection?.items ?? const <YTItem>[])
        .whereType<SongItem>()
        .map((song) => song.copy(
              thumbnail: song.thumbnail ?? album.thumbnail,
              artists: song.artists.isEmpty ? artists : song.artists,
              album: song.album ?? AlbumRef(title, browseId),
            ))
        .toList();
    return AlbumPage(
      album: album,
      type: _s(subtitle.isEmpty ? null : subtitle.first, 'text')?.trim(),
      description: _descriptionOf(headerObj),
      songs: songs,
      sections: shelves
          .where((s) => !identical(s, main))
          .map((s) => _section(s, root))
          .where((s) => s.items.isNotEmpty || s.continuation != null)
          .toList(),
      songsContinuation: mainSection?.continuation,
    );
  }

  static PlaylistPage? playlistPage(Map<String, Object?> root, String browseId) {
    final headerObj = _header(root);
    if (headerObj == null) return null;
    final title = _text(headerObj['title']);
    if (title == null) return null;
    final shelves = _shelves(root);
    final mainShelf = shelves.firstWhereOrNull((s) => _LIST_SHELVES.contains(s.$1));
    final main = mainShelf == null ? null : _section(mainShelf, root);
    final author =
        _metadata(_runs(headerObj['straplineTextOne']), artistFallback: true)
            .artists;
    return PlaylistPage(
      playlist: PlaylistItem(
        id: browseId,
        title: title,
        thumbnail: _thumbnailOf(headerObj),
        author: author.isEmpty ? null : author.first,
        subtitle: _text(headerObj['subtitle']),
      ),
      description: _descriptionOf(headerObj),
      countText: _text(headerObj['secondSubtitle']),
      items: ItemsPage(main?.items ?? const <YTItem>[], main?.continuation),
      sections: shelves
          .where((s) => !identical(s, mainShelf))
          .map((s) => _section(s, root))
          .where((s) => s.items.isNotEmpty || s.continuation != null)
          .toList(),
    );
  }

  static PodcastPage? podcastPage(Map<String, Object?> root, String browseId) {
    final headerObj = _header(root);
    if (headerObj == null) return null;
    final title = _text(headerObj['title']);
    if (title == null) return null;
    final linked = _linkedRefs(_runs(headerObj['straplineTextOne']));
    final strapText = _text(headerObj['straplineTextOne']);
    final author = (linked.isEmpty ? null : linked.first) ??
        (strapText != null ? ArtistRef(strapText, null) : null);
    final mainShelf = _shelves(root).firstWhereOrNull((s) => _LIST_SHELVES.contains(s.$1));
    final main = mainShelf == null ? null : _section(mainShelf, root);
    return PodcastPage(
      podcast: PodcastItem(
          id: browseId, title: title, thumbnail: _thumbnailOf(headerObj), author: author),
      description: _descriptionOf(headerObj),
      episodes: ItemsPage(
        (main?.items ?? const <YTItem>[])
            .whereType<EpisodeItem>()
            .map((it) =>
                it.copy(podcastId: it.podcastId ?? browseId, author: it.author ?? author))
            .toList(),
        main?.continuation,
      ),
    );
  }

  static SearchPage searchPage(Map<String, Object?> root) {
    final shelves = _shelves(root)
        .map((shelf) => shelf.$1 == 'musicCardShelfRenderer'
            ? _linkedArtistsOnly(_section(shelf, root))
            : _section(shelf, root))
        .toList();
    // Unfiltered results come as one itemSectionRenderer per row.
    final rows = _findObjects(root, const {'itemSectionRenderer'}).expand((renderer) {
      final contents = jlist(renderer.$2['contents']) ?? const <Object?>[];
      return contents.map((it) => _item(jmap(it))).whereType<YTItem>();
    }).toList();
    final sections = [...shelves, _linkedArtistsOnly(Section(null, rows))]
        .where((s) => s.items.isNotEmpty)
        .toList();
    PageContinuation? continuation;
    if (rows.isEmpty && shelves.length == 1) {
      continuation = shelves.first.continuation;
    }
    return SearchPage(sections, continuation);
  }

  // Unfiltered rows start with an unlinked type label ("Song • 5:38"), so a
  // plain-text artist there is a guess.
  static Section _linkedArtistsOnly(Section section) => section.copy(
        items: section.items
            .map((item) => item is SongItem && item.artists.every((a) => a.id == null)
                ? item.copy(artists: const [])
                : item)
            .toList(),
      );

  static ItemsPage<YTItem> itemsPage(Map<String, Object?> root) {
    final append = _findObject(root['onResponseReceivedActions'],
        'appendContinuationItemsAction');
    final items = jlist(append?['continuationItems']);
    if (items != null) {
      return ItemsPage(
        items.map((e) => _item(jmap(e))).whereType<YTItem>().toList(),
        _cursor(_continuationAtEnd(items), root),
      );
    }
    final shelfList = _shelves(root);
    if (shelfList.isEmpty) return const ItemsPage<YTItem>([], null);
    final shelf = _section(shelfList.first, root);
    return ItemsPage(shelf.items, shelf.continuation);
  }

  static WatchQueue watchQueue(Map<String, Object?> root) {
    final panel = jmap(at(root, ['continuationContents', 'playlistPanelContinuation'])) ??
        _findObject(root, 'playlistPanelRenderer');
    final contents = jlist(panel?['contents']) ?? const <Object?>[];
    int? currentIndex;
    final songs = <SongItem>[];
    for (final raw in contents) {
      final song = _item(jmap(raw));
      if (song is! SongItem) continue;
      if (currentIndex == null &&
          _findObject(raw, 'playlistPanelVideoRenderer')?['selected'] == true) {
        currentIndex = songs.length;
      }
      songs.add(song);
    }
    return WatchQueue(
      items: ItemsPage(songs, _cursor(_continuationIn(panel), root)),
      currentIndex: currentIndex,
      lyricsBrowseId: _tabBrowseId(root, 'MPLY'),
      relatedBrowseId: _tabBrowseId(root, 'MPTR'),
    );
  }

  static Lyrics? lyrics(Map<String, Object?> root) {
    final shelf = _findObject(root, 'musicDescriptionShelfRenderer');
    if (shelf == null) return null;
    final text = _text(shelf['description']);
    return text == null ? null : Lyrics(text);
  }

  static SyncedLyrics? syncedLyrics(Map<String, Object?> root) {
    final data = jmap(_findObject(root, 'timedLyricsModel')?['lyricsData']);
    if (data == null) return null;
    final lines = <LyricLine>[];
    for (final line in jlist(data['timedLyricsData']) ?? const <Object?>[]) {
      final lineMap = jmap(line);
      if (lineMap == null) continue;
      final cue = jmap(lineMap['cueRange']);
      final text = _s(lineMap, 'lyricLine');
      final start = jint(cue?['startTimeMilliseconds']);
      final end = jint(cue?['endTimeMilliseconds']);
      if (text == null || start == null || end == null) continue;
      lines.add(LyricLine(text, start, end));
    }
    return lines.isEmpty ? null : SyncedLyrics(lines);
  }

  // Songs without lyrics still get a lyrics tab, marked unselectable.
  static String? _tabBrowseId(Map<String, Object?> root, String prefix) {
    for (final tab in _findObjects(root, const {'tabRenderer'})) {
      final endpoint = jmap(tab.$2['endpoint']);
      final id = _browseId(endpoint);
      if (id != null &&
          id.startsWith(prefix) &&
          tab.$2['unselectable'] != true) {
        return id;
      }
    }
    return null;
  }

  static List<Section> _sections(Map<String, Object?> root) =>
      _shelves(root)
          .map((shelf) => _section(shelf, root))
          .where((s) => s.items.isNotEmpty || s.continuation != null)
          .toList();

  static List<(String, Map<String, Object?>)> _shelves(Object? root) =>
      _findObjects(root, _SHELVES, skipped: _SKIPPED_KEYS);

  static Section _section(
      (String, Map<String, Object?>) shelf, Map<String, Object?> root) {
    final key = shelf.$1;
    final renderer = shelf.$2;
    final headerObj = _o(renderer, 'header');
    // A top result card has its own title, so check the header first.
    final foundTitle = headerObj == null ? null : _findElement(headerObj, 'title');
    final titleElement = foundTitle ?? renderer['title'];
    final title = _text(titleElement);
    final moreContentButton = _findObject(headerObj, 'moreContentButton');
    final titleRuns = _runs(titleElement);
    final moreEndpoint = _findObject(moreContentButton, 'navigationEndpoint') ??
        _o(renderer, 'bottomEndpoint') ??
        (titleRuns.isEmpty ? null : _o(titleRuns.first, 'navigationEndpoint'));
    final more = _browseId(moreEndpoint) != null
        ? BrowseLink(_browseId(moreEndpoint)!, title ?? '',
            params: _browseParams(moreEndpoint))
        : null;
    final contents = jlist(renderer['contents'] ?? renderer['items']) ?? const [];
    final items = contents.map((it) => _item(jmap(it))).whereType<YTItem>().toList();
    return Section(
      title: title,
      items: key == 'musicCardShelfRenderer'
          ? ([_listItem(renderer)] + items).whereType<YTItem>().toList()
          : items,
      more: more,
      continuation: _cursor(_continuationIn(renderer), root),
    );
  }

  static String? _continuationIn(Object? container) {
    if (container == null) return null;
    final map = jmap(container);
    final continuations = jlist(map?['continuations']);
    if (continuations != null) {
      for (final entry in continuations) {
        final entryMap = jmap(entry);
        final data = jmap(entryMap?['nextContinuationData']) ??
            jmap(entryMap?['nextRadioContinuationData']);
        final token = _s(data, 'continuation');
        if (token != null && token.trim().isNotEmpty) return token;
      }
    }
    return _continuationAtEnd(jlist(map?['contents'] ?? map?['items']));
  }

  static PageContinuation? _cursor(String? token, Map<String, Object?> root) =>
      token == null
          ? null
          : PageContinuation(token, _blankToNull(_s(_o(root, 'responseContext'), 'visitorData')));

  static String? _continuationAtEnd(List<Object?>? items) {
    if (items == null || items.isEmpty) return null;
    final renderer = jmap(jmap(items.last)?['continuationItemRenderer']);
    final token = _findString(renderer, 'token');
    return token != null && token.trim().isNotEmpty ? token : null;
  }

  static YTItem? _item(Object? raw) {
    final map = jmap(raw);
    if (map == null) return null;
    final navButton = jmap(map['musicNavigationButtonRenderer']);
    if (navButton != null) return _browseLink(navButton);
    final multiRow = jmap(map['musicMultiRowListItemRenderer']);
    if (multiRow != null) return _episode(multiRow);
    final panelVideo = jmap(map['playlistPanelVideoRenderer']);
    if (panelVideo != null) return _listItem(panelVideo, queue: true);
    final wrapper = jmap(map['playlistPanelVideoWrapperRenderer']);
    final wrapped = _o(_o(wrapper, 'primaryRenderer'), 'playlistPanelVideoRenderer');
    if (wrapped != null) return _listItem(wrapped, queue: true);
    final renderer = jmap(map['musicResponsiveListItemRenderer']) ??
        jmap(map['musicTwoRowItemRenderer']);
    if (renderer == null) return null;
    return _listItem(renderer);
  }

  static YTItem? _listItem(Map<String, Object?> renderer, {bool queue = false}) {
    final columns = (jlist(renderer['flexColumns']) ?? const <Object?>[])
        .map<Object?>((c) =>
            jmap(jmap(c)?['musicResponsiveListItemFlexColumnRenderer'])?['text'])
        .toList();
    final titleElement = columns.isEmpty ? null : columns[0];
    final title = _text(titleElement);
    if (title == null) return null;
    final titleRuns = _runs(titleElement);
    final titleEndpoint = titleRuns.isEmpty
        ? null
        : _o(titleRuns.first, 'navigationEndpoint');
    final endpoint = _o(renderer, 'navigationEndpoint') ??
        _o(renderer, 'onTap') ??
        titleEndpoint;
    final playEndpoint =
        _findObject(renderer['overlay'] ?? renderer['thumbnailOverlay'], 'playNavigationEndpoint');
    final metadataRuns = columns.length > 1
        ? _flattenIndexed(columns.skip(1).toList())
        : _runsOrFallback(renderer);
    final thumbnail = _thumbnailOf(renderer);
    final browseId = _browseId(endpoint);
    final pageType = _pageType(endpoint);
    final musicVideoType = [endpoint, titleEndpoint, playEndpoint]
        .map((it) => _findString(it, 'musicVideoType'))
        .firstWhereOrNull((it) => it != null);
    final videoId = _s(renderer, 'videoId') ??
        _s(_o(renderer, 'playlistItemData'), 'videoId') ??
        _s(_watch(endpoint), 'videoId') ??
        _s(_watch(titleEndpoint), 'videoId') ??
        _s(_watch(playEndpoint), 'videoId');

    if (videoId != null && (queue || !_isAlbum(browseId, pageType))) {
      final meta = _metadata(metadataRuns, artistFallback: true);
      final duration = _clockOf(_text(renderer['lengthText'])) ??
          meta.duration ??
          _fixedColumnDuration(renderer);
      final setVideoId = _s(_o(renderer, 'playlistItemData'), 'playlistSetVideoId') ??
          _s(renderer, 'playlistSetVideoId') ??
          _s(_watch(endpoint), 'playlistSetVideoId');
      if (!queue &&
          (musicVideoType == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE' ||
              _isEpisode(browseId, pageType) ||
              meta.podcast != null)) {
        return EpisodeItem(
          id: videoId,
          title: title,
          thumbnail: thumbnail,
          author: meta.podcast ?? (meta.artists.isEmpty ? null : meta.artists.first),
          podcastId: meta.podcast?.id,
          durationSeconds: duration,
          playlistSetVideoId: setVideoId,
        );
      }
      return SongItem(
        id: videoId,
        title: title,
        thumbnail: thumbnail,
        artists: meta.artists,
        album: meta.album,
        durationSeconds: duration,
        explicit: _hasExplicitBadge(renderer),
        playlistSetVideoId: setVideoId,
        musicVideoType: musicVideoType,
      );
    }

    if (browseId == null) return null;
    final meta = _metadata(metadataRuns);
    final subtitle =
        _joinRuns(metadataRuns).trim().isEmpty ? null : _joinRuns(metadataRuns);
    if (_isEpisode(browseId, pageType)) {
      final first = meta.artists.isEmpty ? null : meta.artists.first;
      return EpisodeItem(
        id: browseId.removePrefix('MPED'),
        title: title,
        thumbnail: thumbnail,
        author: meta.podcast ?? first,
        podcastId: meta.podcast?.id,
      );
    }
    if (_isPodcastShow(browseId, pageType)) {
      return PodcastItem(
          id: browseId,
          title: title,
          thumbnail: thumbnail,
          author: meta.artists.isEmpty ? null : meta.artists.first);
    }
    if (_isArtist(browseId, pageType)) {
      return ArtistItem(id: browseId, title: title, thumbnail: thumbnail, subtitle: subtitle);
    }
    if (_isAlbum(browseId, pageType)) {
      return AlbumItem(
        id: browseId,
        title: title,
        thumbnail: thumbnail,
        artists: meta.artists,
        year: meta.year,
        playlistId: _findString(playEndpoint, 'playlistId'),
        explicit: _hasExplicitBadge(renderer),
      );
    }
    if (_isPlaylist(browseId, pageType)) {
      return PlaylistItem(
        id: browseId,
        title: title,
        thumbnail: thumbnail,
        author: meta.artists.isEmpty ? null : meta.artists.first,
        subtitle: subtitle,
      );
    }
    return BrowseLink(
        id: browseId, title: title, thumbnail: thumbnail, params: _browseParams(endpoint));
  }

  static EpisodeItem? _episode(Map<String, Object?> renderer) {
    final title = _text(renderer['title']);
    if (title == null) return null;
    final endpoint = jmap(renderer['onTap']) ?? jmap(renderer['navigationEndpoint']);
    final videoId = _s(_watch(endpoint), 'videoId') ??
        _s(_watch(_findObject(renderer['overlay'], 'playNavigationEndpoint')), 'videoId');
    if (videoId == null) return null;
    final showRuns = [..._runs(renderer['secondTitle']), ..._runs(renderer['subtitle'])];
    final podcast =
        _linkedRefs(showRuns).firstWhereOrNull((it) => it.id?.startsWith('MPSP') == true);
    final progressRenderer =
        _o(_o(renderer, 'playbackProgress'), 'musicPlaybackProgressRenderer');
    final rawDuration = _text(progressRenderer?['durationText']);
    final durationText = rawDuration == null
        ? null
        : _trimChars(rawDuration, const [' ', '•', '·']);
    final durationTextClean =
        durationText != null && durationText.trim().isNotEmpty ? durationText : null;
    final secondTitleText = _text(renderer['secondTitle']);
    return EpisodeItem(
      id: videoId,
      title: title,
      thumbnail: _thumbnailOf(renderer),
      author: podcast ?? (secondTitleText != null ? ArtistRef(secondTitleText, null) : null),
      podcastId: podcast?.id,
      durationSeconds: durationTextClean == null ? null : parseClock(durationTextClean),
      durationText: durationTextClean,
      subtitle: _text(renderer['subtitle']),
      description: _text(renderer['description']),
      playlistSetVideoId: _s(_watch(endpoint), 'playlistSetVideoId'),
    );
  }

  static BrowseLink? _browseLink(Map<String, Object?> renderer) {
    final title = _text(renderer['buttonText'] ?? renderer['text']);
    if (title == null) return null;
    final endpoint = jmap(renderer['clickCommand']) ?? jmap(renderer['navigationEndpoint']);
    final browseId = _browseId(endpoint);
    if (browseId == null) return null;
    return BrowseLink(
      id: browseId,
      title: title,
      params: _browseParams(endpoint),
      color: jint(jmap(renderer['solid'])?['leftStripeColor']),
    );
  }

  static int? _clockOf(String? text) => text == null ? null : parseClock(text);

  /// "1:02:03"-shaped text to seconds; a full match of [ _CLOCK ] is required.
  static int? parseClock(String? text) {
    if (text == null) return null;
    final trimmed = text.trim();
    final match = _CLOCK.firstMatch(trimmed);
    if (match == null || match.start != 0 || match.end != trimmed.length) {
      return null;
    }
    var total = 0;
    for (final part in trimmed.split(':')) {
      total = total * 60 + int.parse(part);
    }
    return total;
  }
}

class _Metadata {
  final List<ArtistRef> artists;
  final AlbumRef? album;
  final ArtistRef? podcast;
  final int? year;
  final int? duration;

  const _Metadata(this.artists, this.album, this.podcast, this.year, this.duration);
}

// "Artist • Album • 2020 • 3:45". Plain text is never matched against words,
// since it's localized.
_Metadata _metadata(List<Object?> runs, {bool artistFallback = false}) {
  final artists = <ArtistRef>[];
  AlbumRef? album;
  ArtistRef? podcast;
  int? year;
  int? duration;
  final unlinked = <String>[];
  for (final part in _splitRuns(runs)) {
    var linked = false;
    for (final run in part) {
      final endpoint = jmap(run is Map ? run['navigationEndpoint'] : null);
      if (endpoint == null) continue;
      final id = _browseId(endpoint);
      if (id == null) continue;
      final name = _s(run, 'text')?.trim();
      if (name == null || name.isEmpty) continue;
      final pageType = _pageType(endpoint);
      if (_isAlbum(id, pageType)) {
        album = AlbumRef(name, id);
      } else if (_isPodcastShow(id, pageType)) {
        podcast = ArtistRef(name, id);
      } else if (_isArtist(id, pageType)) {
        artists.add(ArtistRef(name, id));
      } else {
        continue;
      }
      linked = true;
    }
    if (linked) continue;
    final text = part.map((r) => _s(r, 'text') ?? '').join().trim();
    if (text.isEmpty) {
      // nothing
    } else if (parseClock(text) != null) {
      duration ??= parseClock(text);
    } else if (_YEAR.hasMatch(text)) {
      year ??= int.parse(text);
    } else {
      unlinked.add(text);
    }
  }
  // Can pick up a type label like "Song" in unfiltered search rows.
  if (artistFallback && artists.isEmpty() && unlinked.isNotEmpty) {
    artists.add(ArtistRef(unlinked.first, null));
  }
  return _Metadata(artists, album, podcast, year, duration);
}

List<List<Map<String, Object?>>> _splitRuns(List<Object?> runs) {
  final parts = <List<Map<String, Object?>>>[<Map<String, Object?>>[]];
  for (final run in runs) {
    final map = jmap(run);
    final text = map == null ? null : _s(map, 'text');
    if (text != null && text.trim() == '•') {
      parts.add(<Map<String, Object?>>[]);
    } else {
      if (map != null) parts.last.add(map);
    }
  }
  return parts;
}

List<ArtistRef> _linkedRefs(List<Object?> runs) => runs
    .map((run) {
      final map = jmap(run);
      if (map == null) return null;
      final id = _browseId(jmap(map['navigationEndpoint']));
      if (id == null) return null;
      final name = _s(map, 'text')?.trim();
      if (name == null) return null;
      return ArtistRef(name, id);
    })
    .whereType<ArtistRef>()
    .toList();

List<Object?> _flattenIndexed(List<Object?> columns) {
  final result = <Object?>[];
  for (var index = 0; index < columns.length; index++) {
    if (index > 0) result.add(_SEPARATOR);
    result.addAll(_runs(columns[index]));
  }
  return result;
}

List<Object?> _runsOrFallback(Map<String, Object?> renderer) {
  final long = _runs(renderer['longBylineText']);
  if (long.isNotEmpty) return long;
  final short = _runs(renderer['shortBylineText']);
  if (short.isNotEmpty) return short;
  return _runs(renderer['subtitle']);
}

String _joinRuns(List<Object?> runs) =>
    runs.map((r) => _s(r, 'text') ?? '').join();

int? _fixedColumnDuration(Map<String, Object?> renderer) {
  final cols = jlist(renderer['fixedColumns']);
  final first = cols == null || cols.isEmpty ? null : cols.first;
  final renderer2 = jmap(jmap(first)?['musicResponsiveListItemFixedColumnRenderer']);
  return parseClock(_text(renderer2?['text']));
}

bool _isAlbum(String? id, String? pageType) =>
    pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
    pageType == 'MUSIC_PAGE_TYPE_AUDIOBOOK' ||
    (pageType == null &&
        id != null &&
        (id.startsWith('MPREb') || id.startsWith('FEmusic_release_detail')));

bool _isArtist(String id, String? pageType) =>
    pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
    pageType == 'MUSIC_PAGE_TYPE_LIBRARY_ARTIST' ||
    pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL' ||
    (pageType == null && id.startsWith('UC'));

bool _isPodcastShow(String id, String? pageType) =>
    pageType == 'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE' || id.startsWith('MPSP');

bool _isEpisode(String? id, String? pageType) =>
    (id != null && id.startsWith('MPED')) ||
    pageType == 'MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE' ||
    (pageType?.contains('PODCAST_EPISODE') ?? false);

bool _isPlaylist(String id, String? pageType) =>
    pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
    (pageType == null && _PLAYLIST_PREFIXES.any(id.startsWith));

String? _afterList(String? url) {
  if (url == null) return null;
  final index = url.indexOf('list=');
  final after = index == -1 ? '' : url.substring(index + 'list='.length);
  return after.trim().isEmpty ? null : after;
}

Map<String, Object?>? _header(Map<String, Object?> root) =>
    _findObjectIn(root, _HEADERS);

String? _descriptionOf(Map<String, Object?> header) {
  final description = header['description'];
  final shelf = _findObject(description, 'musicDescriptionShelfRenderer');
  return _text(shelf != null ? shelf['description'] : description);
}

String? _thumbnailOf(Object? renderer) {
  final map = jmap(renderer);
  if (map == null) return null;
  final value = map['thumbnail'] ?? map['thumbnailRenderer'] ?? map['foregroundThumbnail'];
  final thumbs = jlist(_findElement(value, 'thumbnails'));
  final last = thumbs == null || thumbs.isEmpty ? null : thumbs.last;
  return _s(jmap(last), 'url');
}

bool _hasExplicitBadge(Map<String, Object?> renderer) =>
    ['badges', 'subtitleBadges', 'subtitleBadge'].any((key) =>
        _findString(renderer[key], 'iconType',
            accept: (it) => it == 'MUSIC_EXPLICIT_BADGE') !=
        null);

Map<String, Object?>? _obj(Object? node) => jmap(node);

List<Object?>? _arr(Object? node) => jlist(node);

Map<String, Object?>? _o(Object? node, String key) =>
    jmap(node is Map ? node[key] : null);

String? _s(Object? node, String key) {
  final value = node is Map ? node[key] : null;
  return value is String ? value : null;
}

bool? _bool(Object? node) => node is bool ? node : null;

List<Map<String, Object?>> _runs(Object? node) {
  final value = node is Map ? node['runs'] : null;
  final list = jlist(value) ?? const <Object?>[];
  return list.map((e) => jmap(e)).whereType<Map<String, Object?>>().toList();
}

String? _text(Object? node) {
  final element = jmap(node);
  if (element == null) return null;
  final simple = _s(element, 'simpleText');
  if (simple != null) return simple.trim().isEmpty ? null : simple;
  final joined = _runs(element['runs']).map((r) => _s(r, 'text') ?? '').join();
  return joined.trim().isEmpty ? null : joined;
}

Map<String, Object?>? _watch(Object? node) => _o(node, 'watchEndpoint');

String? _browseId(Object? node) => _s(_o(node, 'browseEndpoint'), 'browseId');

String? _browseParams(Object? node) => _s(_o(node, 'browseEndpoint'), 'params');

String? _pageType(Object? node) =>
    _findString(_o(node, 'browseEndpoint'), 'pageType');

Object? _findElement(Object? node, Object? Function(Map<String, Object?>) match) {
  final map = jmap(node);
  if (map != null) {
    final direct = match(map);
    if (direct != null) return direct;
    for (final value in map.values) {
      final found = _findElement(value, match);
      if (found != null) return found;
    }
    return null;
  }
  final list = jlist(node);
  if (list != null) {
    for (final value in list) {
      final found = _findElement(value, match);
      if (found != null) return found;
    }
  }
  return null;
}

Map<String, Object?>? _findObject(Object? node, String key) =>
    jmap(_findElement(node, (m) => jmap(m[key])));

Map<String, Object?>? _findObjectIn(Object? node, Set<String> keys) {
  final found = _findElement(node, (m) {
    for (final entry in m.entries) {
      final value = jmap(entry.value);
      if (value != null && keys.contains(entry.key)) return value;
    }
    return null;
  });
  return jmap(found);
}

List<(String, Map<String, Object?>)> _findObjects(Object? node, Set<String> keys,
    {Set<String> skipped = const {}}) {
  final result = <(String, Map<String, Object?>>>[];
  void walk(Object? element) {
    final map = jmap(element);
    if (map != null) {
      for (final entry in map.entries) {
        if (skipped.contains(entry.key)) continue;
        final value = jmap(entry.value);
        if (keys.contains(entry.key) && value != null) {
          result.add((entry.key, value));
        } else {
          walk(entry.value);
        }
      }
      return;
    }
    final list = jlist(element);
    if (list != null) {
      for (final value in list) {
        walk(value);
      }
    }
  }

  walk(node);
  return result;
}

String? _findString(Object? node, String key, {bool Function(String value)? accept}) {
  final found = _findElement(node, (m) {
    final value = m[key];
    if (value is String && (accept == null || accept(value))) return value;
    return null;
  });
  return found is String ? found : null;
}

String _trimChars(String value, List<String> chars) {
  var start = 0;
  var end = value.length;
  while (start < end && chars.contains(value[start])) {
    start++;
  }
  while (end > start && chars.contains(value[end - 1])) {
    end--;
  }
  return value.substring(start, end);
}

String? _blankToNull(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
