/// Port of `pages/PageModels.kt`.
library;

/// The next-page token and its response visitor. Pass it back using the same
/// InnerTube session.
/// data class
class PageContinuation {
  final String token;
  final String? visitorData;

  const PageContinuation(this.token, [this.visitorData]);

  @override
  String toString() =>
      'PageContinuation(token=<redacted>, visitorData=<redacted>)';
}

/// data class
class ItemsPage<T> {
  final List<T> items;
  final PageContinuation? continuation;

  const ItemsPage(this.items, [this.continuation]);
}

/// [id] is null when the name isn't linked.
/// data class
class ArtistRef {
  final String name;
  final String? id;

  const ArtistRef(this.name, [this.id]);
}

/// data class
class AlbumRef {
  final String name;
  final String id;

  const AlbumRef(this.name, this.id);
}

/// [id] is the video ID for songs and episodes, otherwise the browse ID.
sealed class YTItem {
  String get id;
  String get title;
  String? get thumbnail;
}

/// data class
final class SongItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final List<ArtistRef> artists;
  final AlbumRef? album;
  final int? durationSeconds;
  final bool explicit;
  final String? playlistSetVideoId;
  final String? musicVideoType;

  const SongItem({
    required this.id,
    required this.title,
    this.thumbnail,
    required this.artists,
    this.album,
    this.durationSeconds,
    this.explicit = false,
    this.playlistSetVideoId,
    this.musicVideoType,
  });

  SongItem copy({
    String? id,
    String? title,
    String? thumbnail,
    List<ArtistRef>? artists,
    AlbumRef? album,
    int? durationSeconds,
    bool? explicit,
    String? playlistSetVideoId,
    String? musicVideoType,
  }) =>
      SongItem(
        id: id ?? this.id,
        title: title ?? this.title,
        thumbnail: thumbnail ?? this.thumbnail,
        artists: artists ?? this.artists,
        album: album ?? this.album,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        explicit: explicit ?? this.explicit,
        playlistSetVideoId: playlistSetVideoId ?? this.playlistSetVideoId,
        musicVideoType: musicVideoType ?? this.musicVideoType,
      );
}

/// data class
final class EpisodeItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final ArtistRef? author;
  final String? podcastId;

  /// Only set for "52:10" style durations. Podcasts usually send
  /// [durationText] like "52 min".
  final int? durationSeconds;
  final String? durationText;

  /// Usually the publish date, e.g. "3 days ago".
  final String? subtitle;
  final String? description;
  final String? playlistSetVideoId;

  const EpisodeItem({
    required this.id,
    required this.title,
    this.thumbnail,
    this.author,
    this.podcastId,
    this.durationSeconds,
    this.durationText,
    this.subtitle,
    this.description,
    this.playlistSetVideoId,
  });

  EpisodeItem copy({
    String? id,
    String? title,
    String? thumbnail,
    ArtistRef? author,
    String? podcastId,
    int? durationSeconds,
    String? durationText,
    String? subtitle,
    String? description,
    String? playlistSetVideoId,
  }) =>
      EpisodeItem(
        id: id ?? this.id,
        title: title ?? this.title,
        thumbnail: thumbnail ?? this.thumbnail,
        author: author ?? this.author,
        podcastId: podcastId ?? this.podcastId,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        durationText: durationText ?? this.durationText,
        subtitle: subtitle ?? this.subtitle,
        description: description ?? this.description,
        playlistSetVideoId: playlistSetVideoId ?? this.playlistSetVideoId,
      );
}

/// data class
final class AlbumItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final List<ArtistRef> artists;
  final int? year;
  final String? playlistId;
  final bool explicit;

  const AlbumItem({
    required this.id,
    required this.title,
    this.thumbnail,
    required this.artists,
    this.year,
    this.playlistId,
    this.explicit = false,
  });

  AlbumItem copy({
    String? id,
    String? title,
    String? thumbnail,
    List<ArtistRef>? artists,
    int? year,
    String? playlistId,
    bool? explicit,
  }) =>
      AlbumItem(
        id: id ?? this.id,
        title: title ?? this.title,
        thumbnail: thumbnail ?? this.thumbnail,
        artists: artists ?? this.artists,
        year: year ?? this.year,
        playlistId: playlistId ?? this.playlistId,
        explicit: explicit ?? this.explicit,
      );
}

/// data class
final class ArtistItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final String? subtitle;

  const ArtistItem({
    required this.id,
    required this.title,
    this.thumbnail,
    this.subtitle,
  });
}

/// data class
final class PlaylistItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final ArtistRef? author;
  final String? subtitle;

  const PlaylistItem({
    required this.id,
    required this.title,
    this.thumbnail,
    this.author,
    this.subtitle,
  });

  String get playlistId => id.removePrefix('VL');
}

/// data class
final class PodcastItem extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final ArtistRef? author;

  const PodcastItem({
    required this.id,
    required this.title,
    this.thumbnail,
    this.author,
  });
}

/// A mood or genre, home chip or "more" button.
/// data class
final class BrowseLink extends YTItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? thumbnail;
  final String? params;
  final int? color;

  const BrowseLink({
    required this.id,
    required this.title,
    this.thumbnail,
    this.params,
    this.color,
  });
}

/// data class
class Section {
  final String? title;
  final List<YTItem> items;
  final BrowseLink? more;
  final PageContinuation? continuation;

  const Section({
    required this.title,
    required this.items,
    this.more,
    this.continuation,
  });

  Section copy({
    String? title,
    List<YTItem>? items,
    BrowseLink? more,
    PageContinuation? continuation,
  }) =>
      Section(
        title: title ?? this.title,
        items: items ?? this.items,
        more: more ?? this.more,
        continuation: continuation ?? this.continuation,
      );
}

/// data class
class BrowsePage {
  final String? title;
  final List<BrowseLink> chips;
  final List<Section> sections;
  final PageContinuation? continuation;

  const BrowsePage({
    required this.title,
    required this.chips,
    required this.sections,
    required this.continuation,
  });
}

/// data class
class ArtistPage {
  final ArtistItem artist;
  final String? description;
  final String? subscriberCountText;
  final List<Section> sections;

  const ArtistPage({
    required this.artist,
    required this.description,
    required this.subscriberCountText,
    required this.sections,
  });
}

/// data class
class AlbumPage {
  final AlbumItem album;
  final String? type;
  final String? description;
  final List<SongItem> songs;
  final List<Section> sections;
  final PageContinuation? songsContinuation;

  const AlbumPage({
    required this.album,
    required this.type,
    required this.description,
    required this.songs,
    required this.sections,
    this.songsContinuation,
  });
}

/// data class
class PlaylistPage {
  final PlaylistItem playlist;
  final String? description;
  final String? countText;
  final ItemsPage<YTItem> items;
  final List<Section> sections;

  const PlaylistPage({
    required this.playlist,
    required this.description,
    required this.countText,
    required this.items,
    required this.sections,
  });
}

/// data class
class PodcastPage {
  final PodcastItem podcast;
  final String? description;
  final ItemsPage<EpisodeItem> episodes;

  const PodcastPage({
    required this.podcast,
    required this.description,
    required this.episodes,
  });
}

/// data class
class SearchPage {
  final List<Section> sections;
  final PageContinuation? continuation;

  const SearchPage({required this.sections, required this.continuation});

  List<YTItem> get items =>
      sections.expand((section) => section.items).toList();
}

/// Plain lyrics from YouTube Music.
/// data class
class Lyrics {
  final String text;

  const Lyrics(this.text);
}

/// Lyrics from YouTube Music, timed per line. "♪" lines mark instrumental
/// parts.
/// data class
class SyncedLyrics {
  final List<LyricLine> lines;

  const SyncedLyrics(this.lines);
}

/// data class
class LyricLine {
  final String text;
  final int startMillis;
  final int endMillis;

  const LyricLine(this.text, this.startMillis, this.endMillis);
}

/// data class
class WatchQueue {
  final ItemsPage<SongItem> items;
  final int? currentIndex;
  final String? lyricsBrowseId;
  final String? relatedBrowseId;

  const WatchQueue({
    required this.items,
    required this.currentIndex,
    required this.lyricsBrowseId,
    required this.relatedBrowseId,
  });
}
