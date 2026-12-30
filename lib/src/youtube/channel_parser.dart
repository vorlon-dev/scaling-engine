/// Port of `youtube/ChannelParser.kt`.
library;

import '../json.dart';
import 'feed_parser.dart';
import 'notification_parser.dart';
import 'watch_parser.dart';
import 'youtube_models.dart';
import 'youtube_pages.dart';

class ChannelParser {
  ChannelParser._();

  static ChannelPage channel(String id, ChannelTab tab, Object? root) {
    final header = find(at(root, ['header']), 'pageHeaderViewModel');
    final rows = array(header, ['metadata', 'contentMetadataViewModel', 'metadataRows'])
        .map((row) =>
            array(row, ['metadataParts']).map((it) => text(it, ['text'])).whereType<String>().toList())
        .toList();
    final flattened = rows.expand((r) => r).toList();
    String? handle;
    for (final it in flattened) {
      if (it.trimStartChars(const ['\u200e', '\u2068']).startsWith('@')) {
        handle = it;
        break;
      }
    }
    final metadata = at(root, ['metadata', 'channelMetadataRenderer']);
    final tabs = array(root, ['contents', 'twoColumnBrowseResultsRenderer', 'tabs'])
        .map((entry) => ChannelTab.of(
            string(entry, ['tabRenderer', 'endpoint', 'browseEndpoint', 'params'])))
        .whereType<ChannelTab>()
        .toList();
    return ChannelPage(
      id: id,
      name: text(header, ['title', 'dynamicTextViewModel', 'text']) ??
          (string(metadata, ['title']) ?? ''),
      avatar: largestImage(find(at(header, ['image']), 'avatarViewModel'),
              ['image', 'sources']) ??
          largestImage(metadata, ['avatar', 'thumbnails']),
      banner: largestImage(at(header, ['banner', 'imageBannerViewModel']),
          ['image', 'sources']),
      handle: handle,
      details: _joinNonEmpty(
          flattened.where((it) => it != handle).toList(), FeedParser.SEPARATOR),
      isVerified: findAll(at(header, ['title']), 'imageName').any((it) {
        final name = jstr(it) ?? '';
        return name.startsWith('CHECK_CIRCLE') || name.startsWith('AUDIO_BADGE');
      }),
      description: _blankToNull(
          text(header, ['description', 'descriptionPreviewViewModel', 'description'])?.trim()),
      canJoin: findAll(at(header, ['actions']), 'buttonViewModel').any((it) =>
          string(it, ['targetId']) == 'sponsorships-button' ||
          string(it, ['iconName']) == 'SPONSORSHIP_STAR'),
      tabs: tabs.isEmpty ? [tab] : tabs,
      subscribed:
          WatchParser.subscriptionState(root, WatchParser.subscriptionKey(id)) == true,
      notifications: NotificationParser.level(root),
      // Items on a channel's own page omit the channel, since it is obvious
      // there.
      feed: ownedBy(
          tab == ChannelTab.home
              ? FeedParser.shelves(at(root, ['contents']))
              : FeedParser.parse(at(root, ['contents'])),
          id),
    );
  }

  static PlaylistPage playlist(String id, Object? root) {
    final header = find(at(root, ['header']), 'pageHeaderViewModel');
    final legacy = at(root, ['header', 'playlistHeaderRenderer']);
    final sidebar =
        find(at(root, ['sidebar']), 'playlistSidebarPrimaryInfoRenderer');
    final rows = array(header, ['metadata', 'contentMetadataViewModel', 'metadataRows'])
        .expand((row) =>
            array(row, ['metadataParts']).map((it) => text(it, ['text'])).whereType<String>())
        .toList();
    final details = rows.isEmpty
        ? array(sidebar, ['stats']).map((it) => text(it, [])).whereType<String>().toList()
        : rows;
    return PlaylistPage(
      id: id,
      title: text(header, ['title', 'dynamicTextViewModel', 'text']) ??
          text(legacy, ['title']) ??
          text(sidebar, ['title']) ??
          (string(root, ['metadata', 'playlistMetadataRenderer', 'title']) ?? ''),
      details: _joinNonEmpty(details, FeedParser.SEPARATOR),
      feed: inPlaylist(FeedParser.parse(at(root, ['contents'])), id),
    );
  }

  static AccountsListResponseAccount? account(Object? root) {
    final header = find(root, 'activeAccountHeaderRenderer');
    if (header == null) return null;
    final name = text(header, ['accountName']);
    if (name == null) return null;
    return AccountsListResponseAccount(
      name,
      text(header, ['channelHandle']),
      largestImage(header, ['accountPhoto', 'thumbnails']),
    );
  }
}

/// Port of `FeedPage.ownedBy(channelId)`.
FeedPage ownedBy(FeedPage page, String channelId) =>
    page.copy(items: page.items.map((it) => _ownedBy(it, channelId)).toList());

FeedItem _ownedBy(FeedItem item, String channelId) {
  if (item is VideoItem) {
    return item.channelId == null ? item.copy(channelId: channelId) : item;
  }
  if (item is Shelf) {
    return item.copy(items: item.items.map((it) => _ownedBy(it, channelId)).toList());
  }
  return item;
}

/// Port of `FeedPage.inPlaylist(id)`.
FeedPage inPlaylist(FeedPage page, String id) => page.copy(
    items: page.items
        .map((it) => it is VideoItem ? it.copy(playlistId: id) : it)
        .toList());

extension _StringTrimChars on String {
  String trimStartChars(List<String> chars) {
    var start = 0;
    while (start < length && chars.contains(this[start])) {
      start++;
    }
    return substring(start);
  }
}

String? _joinNonEmpty(List<String> parts, String separator) {
  final joined = parts.join(separator);
  return joined.isEmpty ? null : joined;
}

String? _blankToNull(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
