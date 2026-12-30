/// Port of `youtube/FeedParser.kt`.
///
/// Collects feed items from any browse, search or related response in
/// document order. YouTube reshuffles the wrappers around items far more
/// often than the items themselves, so wrappers are ignored on purpose.
///
/// Shorts are never collected: their renderers are skipped, and so are
/// videos that open the Shorts player.
library;

import '../json.dart';
import '../utils/iterable.dart';
import 'notification_parser.dart';
import 'post_parser.dart';
import 'youtube_models.dart';

class FeedParser {
  FeedParser._();

  static const Set<String> _SKIPPED = {
    'topbar',
    'frameworkUpdates',
    'engagementPanels',
    'header',
    'menu',
    'playerOverlays',
    'responseContext',
    'reelShelfRenderer',
    'shortsLockupViewModel',
    'reelItemRenderer',
    'gridShelfViewModel',
    'adSlotRenderer',
    'promotedVideoRenderer',
    'searchPyvRenderer',
  };

  static FeedPage parse(Object? root) {
    final items = <String, FeedItem>{};
    String? continuation;

    void add(FeedItem? item) {
      if (item != null && !items.containsKey(item.key)) items[item.key] = item;
    }

    walk(root, (key, value) {
      if (_SKIPPED.contains(key)) return false;
      switch (key) {
        case 'richShelfRenderer':
          return find(value, 'shortsLockupViewModel') == null;
        case 'itemSectionRenderer':
          final title =
              text(value, ['header', 'itemSectionHeaderRenderer', 'title']);
          if (title != null) add(FeedHeader(title));
          return true;
        case 'lockupViewModel':
          add(lockup(value));
          return false;
        case 'videoRenderer':
        case 'gridVideoRenderer':
        case 'compactVideoRenderer':
        case 'playlistVideoRenderer':
        case 'playlistPanelVideoRenderer':
          add(video(value));
          return false;
        case 'channelRenderer':
        case 'gridChannelRenderer':
          add(channel(value));
          return false;
        case 'backstagePostRenderer':
        case 'postRenderer':
          add(PostParser.post(value));
          return false;
        case 'playlistRenderer':
        case 'gridPlaylistRenderer':
        case 'compactPlaylistRenderer':
        case 'compactRadioRenderer':
        case 'radioRenderer':
          add(playlist(value));
          return false;
        case 'continuationItemRenderer':
          final token = continuationToken(value);
          if (token != null) continuation = token;
          return false;
      }
      return true;
    });
    // A header with nothing under it means every item below it was a Short.
    return FeedPage(
        withoutEmptyHeaders(items.values.toList()), continuation, chips(root));
  }

  /// Keeps the rows of a channel's home tab apart, which [parse] would
  /// flatten into one list.
  static FeedPage shelves(Object? root) {
    final shelves = <FeedItem>[];
    walk(root, (key, value) {
      if (_SKIPPED.contains(key)) return false;
      switch (key) {
        case 'channelVideoPlayerRenderer':
          final item = featured(value);
          if (item != null) shelves.add(item);
          return false;
        case 'shelfRenderer':
          final title = text(value, ['title']);
          final items = parse(at(value, ['content'])).items;
          final target = at(value, ['endpoint']);
          if (title != null && items.isNotEmpty) {
            shelves.add(Shelf(
              title: title,
              items: items,
              playlistId: _shelfPlaylistId(target),
              leadsToVideos:
                  (string(target, ['commandMetadata', 'webCommandMetadata', 'url']) ?? '')
                      .contains('/videos'),
            ));
          }
          return false;
      }
      return true;
    });
    return FeedPage(
        shelves.toList().distinctBy((it) => it.key).toList(), null);
  }

  static String? _shelfPlaylistId(Object? target) {
    final browseId = string(target, ['browseEndpoint', 'browseId']);
    if (browseId != null && browseId.startsWith('VL')) {
      return browseId.removePrefix('VL');
    }
    final url =
        string(target, ['commandMetadata', 'webCommandMetadata', 'url']);
    if (url == null) return null;
    final index = url.indexOf('playlist?list=');
    final after =
        index == -1 ? '' : url.substring(index + 'playlist?list='.length);
    return after.isEmpty ? null : after;
  }

  /// The video a channel plays to people who open its page.
  static VideoItem? featured(Object? node) {
    final id = string(node, ['videoId']);
    if (id == null) return null;
    final title = text(node, ['title']);
    if (title == null) return null;
    final detailParts = [
      if (text(node, ['viewCountText']) != null) text(node, ['viewCountText'])!,
      if (text(node, ['publishedTimeText']) != null)
        text(node, ['publishedTimeText'])!,
    ];
    final joined = detailParts.join(SEPARATOR);
    return VideoItem(
      id: id,
      title: title,
      channelName: null,
      channelId: null,
      channelAvatar: null,
      thumbnail: 'https://i.ytimg.com/vi/$id/hq720.jpg',
      details: joined.isEmpty ? null : joined,
      durationText: null,
      durationSeconds: null,
    );
  }

  static String? continuationToken(Object? renderer) =>
      string(find(renderer, 'continuationCommand'), ['token']);

  static List<FeedChip> chips(Object? root) {
    final chips = <FeedChip>[];
    walk(root, (key, value) {
      switch (key) {
        case 'chipCloudChipRenderer':
          final title = text(value, ['text']);
          final token = string(
              find(at(value, ['navigationEndpoint']), 'continuationCommand'),
              ['token']);
          final selected = boolean(value, ['isSelected']) == true;
          if (title != null && (token != null || selected)) {
            chips.add(FeedChip(title, token, selected));
          }
          return false;
        case 'chipViewModel':
          final title = string(value, ['text']);
          final token = string(
              find(at(value, ['tapCommand']), 'continuationCommand'),
              ['token']);
          final selected = boolean(value, ['selected']) == true;
          if (title != null && (token != null || selected)) {
            chips.add(FeedChip(title, token, selected));
          }
          return false;
        case 'topbar':
        case 'frameworkUpdates':
        case 'engagementPanels':
        case 'lockupViewModel':
        case 'videoRenderer':
          return false;
      }
      return true;
    });
    return chips.toList().distinctBy((it) => it.title).toList();
  }

  static FeedItem? lockup(Object? node) {
    final id = string(node, ['contentId']);
    if (id == null) return null;
    final metadata = at(node, ['metadata', 'lockupMetadataViewModel']);
    final title = text(metadata, ['title']);
    if (title == null) return null;
    final type = string(node, ['contentType']) ?? '';
    final rows = array(metadata, ['metadata', 'contentMetadataViewModel', 'metadataRows'])
        .map((row) => array(row, ['metadataParts']))
        .where((it) => it.isNotEmpty)
        .toList();
    final parts = rows.expand((r) => r).toList();
    final watch = at(node, [
      'rendererContext',
      'commandContext',
      'onTap',
      'innertubeCommand',
      'watchEndpoint'
    ]);
    if (type.endsWith('_VIDEO')) {
      return lockupVideo(node, id, title, metadata, rows, watch);
    }
    if (type.endsWith('_PLAYLIST') ||
        type.endsWith('_ALBUM') ||
        type.endsWith('_PODCAST') ||
        type.endsWith('_MIX')) {
      final detailParts = parts
          .where((p) =>
              !(string(find(p, 'browseEndpoint'), ['browseId']) ?? '')
                  .startsWith('VL'))
          .map((p) => text(p, ['text']))
          .whereType<String>()
          .take(2)
          .toList();
      final joined = detailParts.join(SEPARATOR);
      return PlaylistItem(
        id: id,
        title: title,
        // Later parts preview the first videos or repeat a "View full
        // playlist" button.
        details: joined.isEmpty ? null : joined,
        countText: string(
            find(at(node, ['contentImage']), 'thumbnailBadgeViewModel'),
            ['text']),
        thumbnail: largestImage(
            find(at(node, ['contentImage']), 'thumbnailViewModel'),
            ['image', 'sources']),
        firstVideoId: string(watch, ['videoId']),
      );
    }
    if (type.endsWith('_CHANNEL')) {
      final detailParts = parts
          .map((p) => text(p, ['text']))
          .whereType<String>()
          .toList();
      final joined = detailParts.join(SEPARATOR);
      return ChannelItem(
        id: id,
        name: title,
        avatar: largestImage(find(metadata, 'avatarViewModel'),
            ['image', 'sources']),
        details: joined.isEmpty ? null : joined,
      );
    }
    return null;
  }

  static VideoItem lockupVideo(
    Object? node,
    String id,
    String title,
    Object? metadata,
    List<List<Object?>> rows,
    Object? watch,
  ) {
    final parts = rows.expand((r) => r).toList();
    final badges = <Object?>[];
    walk(at(node, ['contentImage']), (key, value) {
      if (key == 'thumbnailBadgeViewModel') badges.add(value);
      return true;
    });
    final isLive =
        badges.any((b) => (string(b, ['badgeStyle']) ?? '').endsWith('_LIVE'));
    String? clock;
    for (final badge in badges) {
      final t = string(badge, ['text']);
      if (t != null && parseClock(t) != null) {
        clock = t;
        break;
      }
    }
    final avatar = at(metadata, ['image']);
    // The name is not always a link, but it always has a row of its own above
    // the views.
    final channelPart = parts.firstWhereOrNull((p) => _channelId(p) != null) ??
        (rows.length > 1 && rows.first.isNotEmpty ? rows.first.first : null);
    final detailParts = parts
        .where((p) => !identical(p, channelPart))
        .map((p) => text(p, ['text']))
        .whereType<String>()
        .toList();
    final joined = detailParts.join(SEPARATOR);
    return VideoItem(
      id: id,
      title: title,
      channelName: text(channelPart, ['text']),
      channelId: _channelId(channelPart) ?? _channelId(avatar),
      channelAvatar: largestImage(find(avatar, 'avatarViewModel'),
          ['image', 'sources']),
      thumbnail: largestImage(
              find(at(node, ['contentImage']), 'thumbnailViewModel'),
              ['image', 'sources']) ??
          defaultThumbnail(id),
      details: joined.isEmpty ? null : joined,
      durationText: clock ?? (badges.isNotEmpty ? string(badges.first, ['text']) : null),
      durationSeconds: parseClock(clock),
      watchedFraction: _watchedFraction(node),
      isLive: isLive,
      wasLive: !isLive && saysStreamed(joined.isEmpty ? null : joined),
      membersOnly: findAll(at(metadata, ['metadata']), 'badgeViewModel')
          .any((it) => _isForMembers(it, 'badgeStyle')),
      playlistId: string(watch, ['playlistId']),
    );
  }

  static double? _watchedFraction(Object? node) {
    final value = floating(
        find(at(node, ['contentImage']), 'thumbnailOverlayProgressBarViewModel'),
        ['startPercent']);
    return value == null ? null : value / 100;
  }

  static VideoItem? video(Object? node) {
    final id = string(node, ['videoId']);
    if (id == null) return null;
    if (at(node, ['navigationEndpoint', 'reelWatchEndpoint']) != null) {
      return null;
    }
    final title = text(node, ['title']);
    if (title == null) return null;
    final byline = at(node, ['longBylineText']) ??
        at(node, ['shortBylineText']) ??
        at(node, ['ownerText']);
    final overlays = at(node, ['thumbnailOverlays']);
    final status = find(overlays, 'thumbnailOverlayTimeStatusRenderer');
    final badges = findAll(at(node, ['badges']), 'metadataBadgeRenderer');
    final liveBadge = badges
        .firstWhereOrNull((b) => string(b, ['style']) == 'BADGE_STYLE_TYPE_LIVE_NOW');
    final isLive = liveBadge != null || string(status, ['style']) == 'LIVE';
    final length = text(node, ['lengthText']) ??
        text(status, ['text']) ??
        string(liveBadge, ['label']);
    final viewCount =
        text(node, ['shortViewCountText']) ?? text(node, ['viewCountText']);
    final publishedTime = text(node, ['publishedTimeText']);
    final detailParts = [
      if (viewCount != null) viewCount,
      if (publishedTime != null) publishedTime,
    ];
    final joined = detailParts.join(SEPARATOR);
    final details = joined.isEmpty ? text(node, ['videoInfo']) : joined;
    return VideoItem(
      id: id,
      title: title,
      channelName: text(byline, []),
      channelId: _channelId(byline),
      channelAvatar: largestImage(
          find(at(node, ['channelThumbnailSupportedRenderers']),
              'thumbnails')),
      thumbnail:
          largestImage(node, ['thumbnail', 'thumbnails']) ?? defaultThumbnail(id),
      details: details,
      durationText: length,
      durationSeconds: parseClock(length),
      watchedFraction: _videoWatchedFraction(overlays),
      isLive: isLive,
      wasLive: !isLive && saysStreamed(details),
      membersOnly: badges.any((b) => _isForMembers(b, 'style')),
      playlistId: string(node, ['navigationEndpoint', 'watchEndpoint', 'playlistId']),
    );
  }

  static double? _videoWatchedFraction(Object? overlays) {
    final value = string(
        find(overlays, 'thumbnailOverlayResumePlaybackRenderer'),
        ['percentDurationWatched']);
    final parsed = value == null ? null : double.tryParse(value);
    return parsed == null ? null : parsed / 100;
  }

  static ChannelItem? channel(Object? node) {
    final id = string(node, ['channelId']);
    if (id == null) return null;
    final name = text(node, ['title']);
    if (name == null) return null;
    // On search results the handle sits in the subscriber field and the
    // subscriber count in the video field.
    final detailParts = [
      if (text(node, ['subscriberCountText']) != null)
        text(node, ['subscriberCountText'])!,
      if (text(node, ['videoCountText']) != null) text(node, ['videoCountText'])!,
    ];
    final joined = detailParts.join(SEPARATOR);
    return ChannelItem(
      id: id,
      name: name,
      avatar: largestImage(node, ['thumbnail', 'thumbnails']),
      details: joined.isEmpty ? null : joined,
      notifications: NotificationParser.level(node),
    );
  }

  static PlaylistItem? playlist(Object? node) {
    final id = string(node, ['playlistId']);
    if (id == null) return null;
    final title = text(node, ['title']);
    if (title == null) return null;
    final thumbnails = find(node, 'thumbnails');
    final thumbnailSource = at(thumbnails, [0, 'thumbnails']) ?? thumbnails;
    return PlaylistItem(
      id: id,
      title: title,
      details: text(node, ['longBylineText']) ?? text(node, ['shortBylineText']),
      countText: text(node, ['videoCountText']) ??
          text(node, ['videoCountShortText']) ??
          string(node, ['videoCount']),
      thumbnail: largestImage(thumbnailSource),
      firstVideoId: string(node, ['navigationEndpoint', 'watchEndpoint', 'videoId']),
    );
  }

  static String defaultThumbnail(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  /// The style names differ between layouts, as in BADGE_MEMBERS_ONLY and
  /// BADGE_STYLE_TYPE_MEMBERS_ONLY.
  static bool _isForMembers(Object? node, String styleKey) =>
      (string(node, [styleKey]) ?? '').contains('_MEMBERS_');

  static String? _channelId(Object? node) {
    final id = string(find(node, 'browseEndpoint'), ['browseId']);
    return id != null && id.startsWith('UC') ? id : null;
  }

  static const String SEPARATOR = ' \u00b7 ';
}
