/// Port of `youtube/YouTubePages.kt`.
///
/// Parsed pages and actions of plain YouTube, the counterpart of the YouTube
/// Music functions in `pages`. Shorts are left out of every page.
///
/// Requests use the session of [innerTube], signed in when it has a login.
/// Failed requests throw [InnerTubeHttpException], with status 401 when an
/// account action is called while signed out.
///
/// Tokens and settings on a page belong to the account that loaded it. Drop
/// them when [innerTube] switches accounts, since an action always runs as
/// the current one.
library;

import 'dart:async';
import 'dart:convert';

import '../captions.dart';
import '../cipher/restricted_http_fetch.dart';
import '../http.dart';
import '../innertube.dart';
import '../json.dart';
import '../models/youtube_client.dart';
import '../response_body.dart';
import '../utils/connection_reuse.dart';
import 'channel_parser.dart';
import 'comment_parser.dart';
import 'feed_parser.dart';
import 'notification_parser.dart';
import 'player_parser.dart';
import 'watch_parser.dart';
import 'youtube_models.dart';

const int _maxPageBytes = 4 * 1024 * 1024;
const int _maxSuggestionsBytes = 256 * 1024;

enum YouTubeSearchFilter {
  all(null),
  videos('EgIQAQ=='),
  channels('EgIQAg=='),
  playlists('EgIQAw==');

  final String? params;

  const YouTubeSearchFilter(this.params);
}

enum ChannelTab {
  home('EghmZWF0dXJlZPIGBAoCMgA='),
  videos('EgZ2aWRlb3PyBgQKAjoA'),
  live('EgdzdHJlYW1z8gYECgJ6AA=='),
  playlists('EglwbGF5bGlzdHPyBgQKAkIA'),
  posts('EgVwb3N0c_IGBAoCSgA=');

  final String params;

  const ChannelTab(this.params);

  /// The parameters start with the tab's name, and what follows it varies.
  static ChannelTab? of(String? params) {
    if (params == null) return null;
    final start = _take(params.replaceAll('%3D', '='), _prefix);
    for (final entry in ChannelTab.values) {
      if (_take(entry.params, _prefix) == start) return entry;
    }
    return null;
  }

  static const int _prefix = 10;

  static String _take(String value, int count) =>
      value.length < count ? value : value.substring(0, count);
}

/// YouTube answered 200 but did not do what was asked, as it does for a
/// comment it refuses.
class YouTubeActionRejectedException extends StateError {
  YouTubeActionRejectedException(String operation)
      : super('$operation was rejected');
}

class YouTubePages {
  final InnerTube innerTube;

  YouTubePages(this.innerTube);

  final client = YouTubeClient.WEB;

  // Apart from the one for streams, whose requests go to another host with
  // TLS sessions of its own.
  final ConnectionRepeats connectionRepeats = ConnectionRepeats();

  bool get isSignedIn => innerTube.hasSapCookieAuth();

  /// Recommendations. Signed-out sessions get an empty page until YouTube
  /// has seen them watch something.
  Future<FeedPage> home() => feed('FEwhat_to_watch');

  Future<FeedPage> subscriptions() => feed('FEsubscriptions');

  Future<FeedPage> history() => feed('FEhistory');

  /// The account's playlists.
  Future<FeedPage> library() => feed('FEplaylist_aggregation');

  Future<FeedPage> feed(String browseId) async {
    final response =
        await innerTube.browse(client, browseId: browseId, setLogin: isSignedIn);
    return _parsePage(response, FeedParser.parse);
  }

  /// Continues any [FeedPage] except search results and related videos.
  /// Also opens a [FeedChip].
  Future<FeedPage> moreFeed(String token) async {
    final response =
        await innerTube.browse(client, continuation: token, setLogin: isSignedIn);
    return _parsePage(response, FeedParser.parse);
  }

  Future<FeedPage> search(
    String query, {
    YouTubeSearchFilter filter = YouTubeSearchFilter.all,
  }) async {
    final response = await innerTube.search(client,
        query: query, params: filter.params, setLogin: isSignedIn);
    return _parsePage(response, FeedParser.parse);
  }

  Future<FeedPage> moreSearch(String token) async {
    final response =
        await innerTube.search(client, continuation: token, setLogin: isSignedIn);
    return _parsePage(response, FeedParser.parse);
  }

  /// Completions from the endpoint youtube.com uses.
  /// [InnerTube.getSearchSuggestions] is the YouTube Music one.
  Future<List<String>> suggestions(String query) async {
    final locale = innerTube.sessionSnapshot().locale;
    final parameters = <String, String>{
      'client': 'youtube',
      'ds': 'yt',
      'xhr': 't',
      if (locale.hl.trim().isNotEmpty) 'hl': locale.hl,
      if (locale.gl.trim().isNotEmpty) 'gl': locale.gl,
      'q': query,
    };
    final url = Uri.https(
        'suggestqueries-clients6.youtube.com', '/complete/search', parameters);
    final response = await getTextOnDirectClient(
        innerTube.noRedirectClient, url, _maxSuggestionsBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw InnerTubeHttpException('suggestions', response.statusCode);
    }
    return SuggestionParser.parse(response.body ?? '');
  }

  /// With a [playlistId] the page also carries the playlist as
  /// [WatchPage.queue].
  Future<WatchPage> watch(String videoId, {String? playlistId}) async {
    final response = await _next(videoId: videoId, playlistId: playlistId);
    return _parsePage(
        response, (root) => WatchParser.parse(videoId, root));
  }

  Future<FeedPage> moreRelated(String token) async {
    final response = await _next(continuation: token);
    return _parsePage(response, FeedParser.parse);
  }

  /// [token] is [WatchPage.commentsToken], a [CommentSort.token],
  /// [Comment.repliesToken] or [CommentsPage.continuation].
  Future<CommentsPage> comments(String token, String videoId) async {
    final response = await _next(continuation: token);
    return _parsePage(response, (root) => CommentParser.parse(root, videoId));
  }

  Future<ChannelPage> channel(
    String channelId, {
    ChannelTab tab = ChannelTab.home,
  }) async {
    final response = await innerTube.browse(client,
        browseId: channelId, params: tab.params, setLogin: isSignedIn);
    return _parsePage(
        response, (root) => ChannelParser.channel(channelId, tab, root));
  }

  Future<FeedPage> searchChannel(String channelId, String query) async {
    final response = await innerTube.postEndpoint('browse', client,
        account: isSignedIn,
        body: <String, Object?>{
          'browseId': channelId,
          'params': 'EgZzZWFyY2jyBgQKAloA',
          'query': query,
        });
    return _parsePage(
        response, (root) => ownedBy(FeedParser.parse(at(root, ['contents'])), channelId));
  }

  /// Takes the ID with or without the `VL` prefix.
  Future<PlaylistPage> playlist(String playlistId) async {
    final id = playlistId.removePrefix('VL');
    final response = await innerTube.browse(client,
        browseId: 'VL$id', setLogin: isSignedIn);
    return _parsePage(response, (root) => ChannelParser.playlist(id, root));
  }

  /// Resolves a handle or vanity address such as
  /// `https://www.youtube.com/@name` to a channel ID.
  Future<String?> resolveChannel(String url) async {
    final response = await innerTube
        .postEndpoint('navigation/resolve_url', client, body: {'url': url});
    return await _parsePage(
        response, (root) => string(root, ['endpoint', 'browseEndpoint', 'browseId']));
  }

  Future<AccountsListResponseAccount?> account() async {
    final response = await innerTube.accountMenu(client);
    return _parsePage(response, ChannelParser.account);
  }

  /// The subscribed channels in the order of YouTube's sidebar.
  Future<List<SubscribedChannel>> subscribedChannels() =>
      accountRead('guide', NotificationParser.subscribedChannels, const {});

  /// Every subscription with its notification level, a page at a time.
  Future<FeedPage> manageSubscriptions() => feed('FEchannels');

  Future<NotificationsPage> notifications() => accountRead(
      'notification/get_notification_menu', NotificationParser.page,
      {'notificationsMenuRequestType': 'NOTIFICATIONS_MENU_REQUEST_TYPE_INBOX'});

  Future<NotificationsPage> moreNotifications(String token) =>
      accountRead('notification/get_notification_menu', NotificationParser.page,
          {'ctoken': token});

  Future<int> unseenNotifications() =>
      accountRead('notification/get_unseen_count', NotificationParser.unseen, const {});

  Future<void> setNotifications(String channelId, NotificationLevel level) {
    final params = NotificationParser.request(channelId, level);
    return accountMutation(
        'notification/modify_channel_preference', {'params': params});
  }

  Future<List<AccountSetting>> notificationSettings() => accountRead(
      'browse', NotificationParser.settings,
      {'browseId': 'SPaccount_notifications'});

  Future<void> changeSetting(AccountSetting setting, bool enabled) {
    return accountMutation('account/set_setting', <String, Object?>{
      'settingItemId': setting.id,
      'newValue': {'boolValue': enabled},
      if (setting.clientId != null) 'settingItemIdForClient': setting.clientId,
    });
  }

  Future<void> setLikeStatus(String videoId, LikeStatus status) {
    switch (status) {
      case LikeStatus.LIKE:
        return innerTube.likeVideo(client, videoId);
      case LikeStatus.DISLIKE:
        return innerTube.dislikeVideo(client, videoId);
      case LikeStatus.NONE:
        return innerTube.unlikeVideo(client, videoId);
    }
  }

  Future<void> setSubscribed(String channelId, bool subscribed) {
    if (subscribed) {
      return innerTube.subscribeChannel(client, channelId);
    }
    return innerTube.unsubscribeChannel(client, channelId);
  }

  /// Watch later is the playlist `WL`.
  Future<void> saveToPlaylist(String videoId, String playlistId) {
    return innerTube.addToPlaylist(client, playlistId, videoId);
  }

  /// Throws [YouTubeActionRejectedException] when YouTube refuses the text.
  Future<void> comment(String videoId, String text) async {
    await innerTube.createComment(client, videoId, text);
  }

  /// [replyParams] is [Comment.replyParams]. Throws
  /// [YouTubeActionRejectedException] when YouTube refuses the text.
  Future<void> reply(String replyParams, String text) async {
    await innerTube.createCommentReply(client, replyParams, text);
  }

  /// [action] is one of the action tokens of a [Comment], such as
  /// [Comment.likeAction].
  Future<void> commentAction(String action) {
    return innerTube.performCommentAction(client, action);
  }

  /// What YouTube warns about before it plays the video, or null when it
  /// plays without a warning.
  Future<String?> contentWarning(String videoId) =>
      playerDetails(videoId, warningAccepted: false, PlayerParser.contentWarning);

  /// Captions, scrub previews and the [contentWarning], usually from one
  /// request. The iOS client still gets addresses that work without a PO
  /// token.
  Future<PlayerExtras> playerExtras(String videoId) async {
    final extras =
        await playerDetails(videoId, warningAccepted: false, PlayerParser.extras);
    // Captions stay out of the answer until the warning is accepted.
    final warning = extras.contentWarning;
    if (warning == null) return extras;
    return (await playerDetails(videoId, warningAccepted: true, PlayerParser.extras))
        .copy(contentWarning: warning);
  }

  Future<T> playerDetails<T>(
    String videoId,
    bool warningAccepted,
    T Function(Map<String, Object?> root) transform,
  ) async {
    Future<Map<String, Object?>> requestPage() async {
      final response = await innerTube.postEndpoint('player', YouTubeClient.IOS,
          fieldMask: PlayerParser.FIELD_MASK,
          closeConnection: true,
          body: <String, Object?>{
            'videoId': videoId,
            if (warningAccepted) 'contentCheckOk': true,
            if (warningAccepted) 'racyCheckOk': true,
          });
      return _bodyAsJsonObject(response);
    }

    var answer = await requestPage();
    // A refused connection looks like a video without captions or a warning.
    var repeats = connectionRepeats.limit;
    while (repeats-- > 0 && PlayerParser.isConnectionRefusal(answer)) {
      answer = await requestPage();
    }
    if (PlayerParser.isAccepted(answer)) connectionRepeats.markAccepted();
    return transform(answer);
  }

  Future<List<CaptionCue>> captions(CaptionTrack track) async {
    final url = Uri.parse(track.url)
        .replace(queryParameters: {...Uri.parse(track.url).queryParameters, 'fmt': 'json3'})
        .toString();
    final body = await fetchCaptionText(innerTube, url);
    return PlayerParser.captionCues(jsonDecode(body));
  }

  Future<ZoozyHttpResponse> _next({
    String? videoId,
    String? playlistId,
    String? continuation,
  }) =>
      innerTube.nextWithVisitorData(client,
          videoId: videoId,
          playlistId: playlistId,
          continuation: continuation,
          requestVisitorData: null,
          setLogin: isSignedIn);

  Future<T> accountRead<T>(
    String endpoint,
    T Function(Map<String, Object?> root) transform,
    Map<String, Object?> body,
  ) async {
    final response = await innerTube.postEndpoint(endpoint, client,
        account: true, body: body);
    return _parsePage(response, transform);
  }

  Future<void> accountMutation(String endpoint, Map<String, Object?> body) {
    return innerTube.postEndpoint(endpoint, client,
        account: true, retry: false, body: body);
  }

  Future<T> _parsePage<T>(
    ZoozyHttpResponse response,
    T Function(Map<String, Object?> root) transform,
  ) {
    if (!(response.statusCode >= 200 && response.statusCode < 300)) {
      throw InnerTubeHttpException('page', response.statusCode);
    }
    // Pages run to megabytes, so neither decoding nor walking them belongs
    // on the caller's thread.
    return Future.sync(() => transform(_bodyAsJsonObject(response)));
  }

  Map<String, Object?> _bodyAsJsonObject(ZoozyHttpResponse response) {
    final text = bufferedBodyAsTextLimited(response, _maxPageBytes);
    final map = jmap(jsonDecode(text));
    if (map == null) {
      throw const FormatException('Invalid response JSON');
    }
    return map;
  }
}

class SuggestionParser {
  SuggestionParser._();

  /// The answer is a JSON array, sometimes wrapped in a callback.
  static List<String> parse(String body) {
    final start = body.indexOf('[');
    final end = body.lastIndexOf(']');
    if (start < 0 || end < start) return const [];
    final decoded = jsonDecode(body.substring(start, end + 1));
    return array(decoded, [1])
        .map((it) => jstr(at(it, [0])))
        .whereType<String>()
        .toList();
  }
}
