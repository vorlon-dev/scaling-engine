/// Port of `youtube/WatchParser.kt`.
library;

import 'dart:convert';

import '../json.dart';
import '../utils/iterable.dart';
import 'comment_parser.dart';
import 'feed_parser.dart';
import 'notification_parser.dart';
import 'rich_text_parser.dart';
import 'youtube_models.dart';

class WatchParser {
  WatchParser._();

  static const List<int> _SUBSCRIPTION_KEY_END = [0x20, 0x33, 0x28, 0x01];

  static WatchPage parse(String videoId, Object? root) {
    final watch = at(root, ['contents', 'twoColumnWatchNextResults']);
    final contents = at(watch, ['results', 'results', 'contents']);
    final primary = find(contents, 'videoPrimaryInfoRenderer');
    final secondary = find(contents, 'videoSecondaryInfoRenderer');
    final owner = at(secondary, ['owner', 'videoOwnerRenderer']);
    final subscribe =
        at(secondary, ['subscribeButton', 'subscribeButtonRenderer']);
    final likes = find(primary, 'segmentedLikeDislikeButtonViewModel');
    final panel = array(root, ['engagementPanels'])
        .map((it) => at(it, ['engagementPanelSectionListRenderer']))
        .firstWhereOrNull(
            (it) => string(it, ['panelIdentifier']) == 'engagement-panel-comments-section');
    final inlineComments = array(contents)
        .map((it) => at(it, ['itemSectionRenderer']))
        .firstWhereOrNull(
            (it) => string(it, ['sectionIdentifier']) == 'comment-item-section');
    final likeStatusValue = _likeStatus(root, likes);
    return WatchPage(
      videoId: videoId,
      title: text(primary, ['title']) ?? '',
      viewsText: text(primary, ['viewCount', 'videoViewCountRenderer', 'viewCount']),
      dateText:
          text(primary, ['relativeDateText']) ?? text(primary, ['dateText']),
      description:
          RichTextParser.attributed(at(secondary, ['attributedDescription']), videoId),
      channelName: text(owner, ['title']) ?? text(owner, ['attributedTitle']),
      channelId: string(at(owner, ['navigationEndpoint']),
              ['browseEndpoint', 'browseId']) ??
          string(subscribe, ['channelId']),
      channelAvatar: largestImage(owner, ['thumbnail', 'thumbnails']) ??
          largestImage(find(owner, 'avatarViewModel'), ['image', 'sources']),
      subscribersText: text(owner, ['subscriberCountText']),
      subscribed: subscriptionState(root, string(subscribe, ['subscribedEntityKey'])) ??
          (boolean(subscribe, ['subscribed']) == true),
      notifications: NotificationParser.level(subscribe),
      likeStatus: likeStatusValue,
      likesText: (likeStatusValue == LikeStatus.LIKE
              ? text(likes, ['likeCountEntity', 'likeCountIfLiked'])
              : null) ??
          text(likes, ['likeCountEntity', 'likeCountIfIndifferent']) ??
          string(
              find(at(likes, ['likeButtonViewModel']), 'defaultButtonViewModel'),
              ['buttonViewModel', 'title']),
      commentsCountText:
          text(panel, ['header', 'engagementPanelTitleHeaderRenderer', 'contextualInfo']),
      commentsToken: FeedParser.continuationToken(at(panel, ['content'])) ??
          FeedParser.continuationToken(inlineComments),
      commentSorts: CommentParser.sorts(panel),
      related: FeedParser.parse(at(watch, ['secondaryResults'])),
      autoplayVideoId: _autoplayVideoId(watch),
      chapters: _chapters(root),
      queue: _queue(at(watch, ['playlist', 'playlist'])),
    );
  }

  static LikeStatus _likeStatus(Object? root, Object? likes) {
    final key = string(likes, ['likeStatusEntityKey']) ??
        jstr(find(likes, 'likeStatusEntityKey'));
    String? updated;
    for (final mutation in mutations(root)) {
      final entity = at(mutation, ['payload', 'likeStatusEntity']);
      if (string(entity, ['key']) == key) {
        final status = string(entity, ['likeStatus']);
        if (status != null) {
          updated = status;
          break;
        }
      }
    }
    return _parseLikeStatus(
        updated ?? string(find(likes, 'likeStatusEntity'), ['likeStatus']));
  }

  static LikeStatus _parseLikeStatus(String? value) {
    switch (value) {
      case 'LIKE':
        return LikeStatus.LIKE;
      case 'DISLIKE':
        return LikeStatus.DISLIKE;
      default:
        return LikeStatus.NONE;
    }
  }

  static List<Object?> mutations(Object? root) =>
      array(root, ['frameworkUpdates', 'entityBatchUpdate', 'mutations']);

  /// The key YouTube gives the subscription state of [channelId]: a small
  /// protobuf message around the ID.
  static String subscriptionKey(String channelId) {
    final channel = utf8.encode(channelId);
    final bytes = <int>[
      0x12,
      channel.length,
      ...channel,
      ..._SUBSCRIPTION_KEY_END,
    ];
    return base64UrlEncode(bytes);
  }

  /// Signed-in pages deliver the real state as an entity and leave the
  /// button on its signed-out default.
  static bool? subscriptionState(Object? root, String? key) {
    final states = mutations(root)
        .map((it) => at(it, ['payload', 'subscriptionStateEntity']))
        .where((it) => it != null)
        .toList();
    var state = states.firstWhereOrNull((it) => string(it, ['key']) == key);
    state ??= states.singleOrNull;
    return boolean(state, ['subscribed']);
  }

  static List<Chapter> _chapters(Object? root) {
    final markers = array(
        find(at(root, ['playerOverlays']), 'multiMarkersPlayerBarRenderer'),
        ['markersMap']);
    final source = markers
            .firstWhereOrNull((it) => string(it, ['key']) == 'DESCRIPTION_CHAPTERS') ??
        markers.firstWhereOrNull((it) => string(it, ['key']) == 'AUTO_CHAPTERS');
    final result = <Chapter>[];
    for (final it in array(source, ['value', 'chapters'])) {
      final chapter = at(it, ['chapterRenderer']);
      final title = text(chapter, ['title']);
      final startMs = int.tryParse(string(chapter, ['timeRangeStartMillis']) ?? '');
      if (title == null || startMs == null) continue;
      result.add(Chapter(title, startMs));
    }
    return result;
  }

  static String? _autoplayVideoId(Object? watch) {
    for (final it in array(watch, ['autoplay', 'autoplay', 'sets'])) {
      final video = at(it, ['nextButtonVideo']) ?? at(it, ['autoplayVideo']);
      final id = string(video, ['watchEndpoint', 'videoId']);
      if (id != null) return id;
    }
    return null;
  }

  static PlaylistQueue? _queue(Object? playlist) {
    final id = string(playlist, ['playlistId']);
    if (id == null) return null;
    // Rows without a playable video are dropped, so the current index has to
    // come from the rows that stay.
    final rows = <(VideoItem, bool)>[];
    for (final row in array(playlist, ['contents'])) {
      final renderer = at(row, ['playlistPanelVideoRenderer']);
      if (renderer == null) continue;
      final video = FeedParser.video(renderer);
      if (video == null) continue;
      rows.add((video.copy(playlistId: id), boolean(renderer, ['selected']) == true));
    }
    if (rows.isEmpty) return null;
    var currentIndex = 0;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].$2) {
        currentIndex = i;
        break;
      }
    }
    return PlaylistQueue(
        id, text(playlist, ['title']) ?? '', rows.map((r) => r.$1).toList(), currentIndex);
  }
}
