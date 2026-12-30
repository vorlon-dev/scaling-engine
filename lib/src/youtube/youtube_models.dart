/// Port of `youtube/YouTubeModels.kt`.
library;

sealed class FeedItem {
  String get key;
}

/// data class
final class FeedHeader extends FeedItem {
  final String title;

  const FeedHeader(this.title);

  @override
  String get key => 'header:$title';
}

/// data class
final class VideoItem extends FeedItem {
  final String id;
  final String title;
  final String? channelName;
  final String? channelId;
  final String? channelAvatar;
  final String thumbnail;

  /// Views and age exactly as YouTube localized them.
  final String? details;
  final String? durationText;
  final int? durationSeconds;

  /// 0..1 when the account already watched part of it.
  final double? watchedFraction;
  final bool isLive;

  /// A stream that is over.
  final bool wasLive;

  /// Only plays for people who pay for a membership of the channel.
  final bool membersOnly;

  /// Set when the video sits in a playlist, so playback continues through it.
  final String? playlistId;

  const VideoItem({
    required this.id,
    required this.title,
    this.channelName,
    this.channelId,
    this.channelAvatar,
    required this.thumbnail,
    this.details,
    this.durationText,
    this.durationSeconds,
    this.watchedFraction,
    this.isLive = false,
    this.wasLive = false,
    this.membersOnly = false,
    this.playlistId,
  });

  @override
  String get key => 'video:$id';

  VideoItem copy({
    String? id,
    String? title,
    String? channelName,
    String? channelId,
    String? channelAvatar,
    String? thumbnail,
    String? details,
    String? durationText,
    int? durationSeconds,
    double? watchedFraction,
    bool? isLive,
    bool? wasLive,
    bool? membersOnly,
    String? playlistId,
  }) =>
      VideoItem(
        id: id ?? this.id,
        title: title ?? this.title,
        channelName: channelName ?? this.channelName,
        channelId: channelId ?? this.channelId,
        channelAvatar: channelAvatar ?? this.channelAvatar,
        thumbnail: thumbnail ?? this.thumbnail,
        details: details ?? this.details,
        durationText: durationText ?? this.durationText,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        watchedFraction: watchedFraction ?? this.watchedFraction,
        isLive: isLive ?? this.isLive,
        wasLive: wasLive ?? this.wasLive,
        membersOnly: membersOnly ?? this.membersOnly,
        playlistId: playlistId ?? this.playlistId,
      );
}

/// data class
final class ChannelItem extends FeedItem {
  final String id;
  final String name;
  final String? avatar;
  final String? details;

  /// Known only for channels listed with a bell, which takes an account.
  final NotificationLevel? notifications;

  const ChannelItem({
    required this.id,
    required this.name,
    this.avatar,
    this.details,
    this.notifications,
  });

  @override
  String get key => 'channel:$id';
}

/// data class
final class PlaylistItem extends FeedItem {
  final String id;
  final String title;
  final String? details;
  final String? countText;
  final String? thumbnail;
  final String? firstVideoId;

  const PlaylistItem({
    required this.id,
    required this.title,
    this.details,
    this.countText,
    this.thumbnail,
    this.firstVideoId,
  });

  @override
  String get key => 'playlist:$id';

  /// Generated mixes have no browsable page and only exist as a play queue.
  bool get isMix => id.startsWith('RD');
}

/// A titled row on a channel's home tab. [playlistId] is where its title
/// leads, unless that is the Videos tab.
/// data class
final class Shelf extends FeedItem {
  final String title;
  final List<FeedItem> items;
  final String? playlistId;
  final bool leadsToVideos;

  const Shelf({
    required this.title,
    required this.items,
    this.playlistId,
    required this.leadsToVideos,
  });

  @override
  String get key => 'shelf:$title';

  Shelf copy({
    String? title,
    List<FeedItem>? items,
    String? playlistId,
    bool? leadsToVideos,
  }) =>
      Shelf(
        title: title ?? this.title,
        items: items ?? this.items,
        playlistId: playlistId ?? this.playlistId,
        leadsToVideos: leadsToVideos ?? this.leadsToVideos,
      );
}

/// A community post.
/// data class
final class PostItem extends FeedItem {
  final String id;
  final String author;
  final String? authorAvatar;
  final String? publishedText;
  final RichText body;
  final List<String> images;
  final VideoItem? video;
  final List<String> pollChoices;
  final String? likesText;

  const PostItem({
    required this.id,
    required this.author,
    this.authorAvatar,
    this.publishedText,
    required this.body,
    required this.images,
    this.video,
    required this.pollChoices,
    this.likesText,
  });

  @override
  String get key => 'post:$id';

  PostItem copy({
    String? id,
    String? author,
    String? authorAvatar,
    String? publishedText,
    RichText? body,
    List<String>? images,
    VideoItem? video,
    List<String>? pollChoices,
    String? likesText,
  }) =>
      PostItem(
        id: id ?? this.id,
        author: author ?? this.author,
        authorAvatar: authorAvatar ?? this.authorAvatar,
        publishedText: publishedText ?? this.publishedText,
        body: body ?? this.body,
        images: images ?? this.images,
        video: video ?? this.video,
        pollChoices: pollChoices ?? this.pollChoices,
        likesText: likesText ?? this.likesText,
      );
}

/// How much a subscribed channel notifies. The numbers are YouTube's own.
enum NotificationLevel {
  all(2, 2),
  personalized(1, 3),
  none(3, 0);

  final int request;
  final int state;

  const NotificationLevel(this.request, this.state);
}

/// An entry in the subscription list.
/// data class
class SubscribedChannel {
  final String id;
  final String name;
  final String? avatar;
  final bool hasNew;
  final bool isLive;

  const SubscribedChannel({
    required this.id,
    required this.name,
    this.avatar,
    required this.hasNew,
    required this.isLive,
  });
}

/// data class
class Notification {
  final String id;
  final String text;
  final String? sentText;
  final String? avatar;
  final String? thumbnail;
  final bool read;
  final LinkTarget? target;

  const Notification({
    required this.id,
    required this.text,
    this.sentText,
    this.avatar,
    this.thumbnail,
    required this.read,
    this.target,
  });
}

/// data class
class NotificationsPage {
  final List<Notification> notifications;
  final String? continuation;

  const NotificationsPage({
    required this.notifications,
    required this.continuation,
  });
}

/// A switch from the account's notification settings, worded by YouTube.
/// data class
class AccountSetting {
  final String id;
  final String title;
  final String? hint;
  final bool enabled;
  final String? clientId;

  const AccountSetting({
    required this.id,
    required this.title,
    this.hint,
    required this.enabled,
    this.clientId,
  });
}

/// data class
class FeedChip {
  final String title;
  final String? token;
  final bool selected;

  const FeedChip(this.title, this.token, this.selected);
}

/// data class
class FeedPage {
  final List<FeedItem> items;
  final String? continuation;
  final List<FeedChip> chips;

  const FeedPage(this.items, this.continuation, [this.chips = const []]);

  FeedPage copy({
    List<FeedItem>? items,
    String? continuation,
    List<FeedChip>? chips,
  }) =>
      FeedPage(
          items ?? this.items,
          continuation ?? this.continuation,
          chips ?? this.chips);
}

enum LikeStatus { LIKE, DISLIKE, NONE }

sealed class LinkTarget {
  const LinkTarget();

  /// data class

  /// data class

  /// data class

  /// data class

  /// data class

  /// data class
}

/// data class
class TextLink {
  final int start;
  final int end;
  final LinkTarget target;

  const TextLink(this.start, this.end, this.target);
}

/// data class
class RichText {
  final String text;
  final List<TextLink> links;

  const RichText(this.text, [this.links = const []]);
}

/// data class
class Chapter {
  final String title;
  final int startMs;

  const Chapter(this.title, this.startMs);
}

/// data class
class PlaylistQueue {
  final String id;
  final String title;
  final List<VideoItem> items;
  final int currentIndex;

  const PlaylistQueue(
      this.id, this.title, this.items, this.currentIndex);
}

/// data class
class WatchPage {
  final String videoId;
  final String title;
  final String? viewsText;
  final String? dateText;
  final RichText? description;
  final String? channelName;
  final String? channelId;
  final String? channelAvatar;
  final String? subscribersText;
  final bool subscribed;
  final NotificationLevel? notifications;
  final LikeStatus likeStatus;
  final String? likesText;
  final String? commentsCountText;
  final String? commentsToken;
  final List<CommentSort> commentSorts;
  final FeedPage related;
  final String? autoplayVideoId;
  final List<Chapter> chapters;
  final PlaylistQueue? queue;

  const WatchPage({
    required this.videoId,
    required this.title,
    this.viewsText,
    this.dateText,
    this.description,
    this.channelName,
    this.channelId,
    this.channelAvatar,
    this.subscribersText,
    required this.subscribed,
    this.notifications,
    required this.likeStatus,
    this.likesText,
    this.commentsCountText,
    this.commentsToken,
    required this.commentSorts,
    required this.related,
    this.autoplayVideoId,
    required this.chapters,
    this.queue,
  });
}

/// data class
class Comment {
  final String id;
  final String author;
  final String? authorId;
  final String? authorAvatar;
  final bool isCreator;
  final bool isVerified;
  final bool isPinned;
  final bool isHearted;
  final RichText body;
  final String? publishedText;
  final String? likesText;
  final LikeStatus likeStatus;
  final String? repliesText;
  final String? repliesToken;

  /// Opaque action tokens. Present only for signed-in sessions.
  final String? likeAction;
  final String? unlikeAction;
  final String? dislikeAction;
  final String? undislikeAction;
  final String? replyParams;

  const Comment({
    required this.id,
    required this.author,
    this.authorId,
    this.authorAvatar,
    required this.isCreator,
    required this.isVerified,
    required this.isPinned,
    required this.isHearted,
    required this.body,
    this.publishedText,
    this.likesText,
    required this.likeStatus,
    this.repliesText,
    this.repliesToken,
    this.likeAction,
    this.unlikeAction,
    this.dislikeAction,
    this.undislikeAction,
    this.replyParams,
  });

  Comment copy({
    String? id,
    String? author,
    String? authorId,
    String? authorAvatar,
    bool? isCreator,
    bool? isVerified,
    bool? isPinned,
    bool? isHearted,
    RichText? body,
    String? publishedText,
    String? likesText,
    LikeStatus? likeStatus,
    String? repliesText,
    String? repliesToken,
    String? likeAction,
    String? unlikeAction,
    String? dislikeAction,
    String? undislikeAction,
    String? replyParams,
  }) =>
      Comment(
        id: id ?? this.id,
        author: author ?? this.author,
        authorId: authorId ?? this.authorId,
        authorAvatar: authorAvatar ?? this.authorAvatar,
        isCreator: isCreator ?? this.isCreator,
        isVerified: isVerified ?? this.isVerified,
        isPinned: isPinned ?? this.isPinned,
        isHearted: isHearted ?? this.isHearted,
        body: body ?? this.body,
        publishedText: publishedText ?? this.publishedText,
        likesText: likesText ?? this.likesText,
        likeStatus: likeStatus ?? this.likeStatus,
        repliesText: repliesText ?? this.repliesText,
        repliesToken: repliesToken ?? this.repliesToken,
        likeAction: likeAction ?? this.likeAction,
        unlikeAction: unlikeAction ?? this.unlikeAction,
        dislikeAction: dislikeAction ?? this.dislikeAction,
        undislikeAction: undislikeAction ?? this.undislikeAction,
        replyParams: replyParams ?? this.replyParams,
      );
}

/// data class
class CommentSort {
  final String title;
  final String token;
  final bool selected;

  const CommentSort(this.title, this.token, this.selected);
}

/// data class
class CommentsPage {
  final List<Comment> comments;
  final String? continuation;
  final String? countText;

  const CommentsPage({
    required this.comments,
    required this.continuation,
    required this.countText,
  });
}

/// data class
class ChannelPage {
  final String id;
  final String name;
  final String? avatar;
  final String? banner;
  final String? handle;
  final String? details;
  final bool isVerified;
  final String? description;
  final bool canJoin;
  final List<ChannelTab> tabs;
  final bool subscribed;
  final NotificationLevel? notifications;
  final FeedPage feed;

  const ChannelPage({
    required this.id,
    required this.name,
    this.avatar,
    this.banner,
    this.handle,
    this.details,
    required this.isVerified,
    this.description,
    required this.canJoin,
    required this.tabs,
    required this.subscribed,
    this.notifications,
    required this.feed,
  });
}

/// data class
class PlaylistPage {
  final String id;
  final String title;
  final String? details;
  final FeedPage feed;

  const PlaylistPage({
    required this.id,
    required this.title,
    this.details,
    required this.feed,
  });
}

/// data class
class AccountsListResponseAccount {
  final String name;
  final String? handle;
  final String? avatar;

  const AccountsListResponseAccount(this.name, [this.handle, this.avatar]);
}

/// data class
class CaptionTrack {
  final String name;
  final String languageCode;
  final bool isAutomatic;
  final String url;

  const CaptionTrack({
    required this.name,
    required this.languageCode,
    required this.isAutomatic,
    required this.url,
  });

  String get key => isAutomatic ? 'a.$languageCode' : languageCode;
}

/// data class
class CaptionCue {
  final int startMs;
  final int endMs;
  final String text;

  const CaptionCue(this.startMs, this.endMs, this.text);

  CaptionCue copy({int? startMs, int? endMs, String? text}) => CaptionCue(
      startMs ?? this.startMs, endMs ?? this.endMs, text ?? this.text);
}

/// One zoom level of scrub previews: sprite sheets of [columns] x [rows]
/// frames.
/// data class
class Storyboard {
  final String urlTemplate;
  final int frameWidth;
  final int frameHeight;
  final int frameCount;
  final int columns;
  final int rows;
  final int intervalMs;

  const Storyboard({
    required this.urlTemplate,
    required this.frameWidth,
    required this.frameHeight,
    required this.frameCount,
    required this.columns,
    required this.rows,
    required this.intervalMs,
  });

  /// [sheetRows] is smaller than [rows] on the last sheet, whose image is cut
  /// short.
  /// data class

  StoryboardFrame frameAt(int positionMs) {
    var index = positionMs ~/ intervalMs;
    if (index < 0) index = 0;
    if (index > frameCount - 1) index = frameCount - 1;
    final perSheet = columns * rows;
    final inSheet = index % perSheet;
    final sheet = index ~/ perSheet;
    var sheetRows = (frameCount - sheet * perSheet + columns - 1) ~/ columns;
    if (sheetRows > rows) sheetRows = rows;
    return StoryboardFrame(
        urlTemplate.replaceAll('\$M', '$sheet'),
        inSheet % columns,
        inSheet ~/ columns,
        sheetRows);
  }
}

/// data class
class PlayerExtras {
  final List<CaptionTrack> captions;
  final Storyboard? storyboard;

  /// What YouTube warns about before it plays the video, or null when it
  /// plays without a warning.
  final String? contentWarning;

  const PlayerExtras({
    required this.captions,
    required this.storyboard,
    this.contentWarning,
  });

  PlayerExtras copy({
    List<CaptionTrack>? captions,
    Storyboard? storyboard,
    String? contentWarning,
  }) =>
      PlayerExtras(
          captions: captions ?? this.captions,
          storyboard: storyboard ?? this.storyboard,
          contentWarning: contentWarning ?? this.contentWarning);
}
class LinkTargetSeek extends LinkTarget {
  final int seconds;

  const LinkTargetSeek(this.seconds);
}

class LinkTargetVideo extends LinkTarget {
  final String id;
  final int? seconds;

  const LinkTargetVideo(this.id, this.seconds);
}

class LinkTargetChannel extends LinkTarget {
  final String id;

  const LinkTargetChannel(this.id);
}

class LinkTargetPlaylist extends LinkTarget {
  final String id;

  const LinkTargetPlaylist(this.id);
}

class LinkTargetSearch extends LinkTarget {
  final String query;

  const LinkTargetSearch(this.query);
}

class LinkTargetWeb extends LinkTarget {
  final String url;

  const LinkTargetWeb(this.url);
}

class StoryboardFrame {
  final String url;
  final int column;
  final int row;
  final int sheetRows;

  const StoryboardFrame(this.url, this.column, this.row, this.sheetRows);
}
