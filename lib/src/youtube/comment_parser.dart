/// Port of `youtube/CommentParser.kt`.
///
/// Comment pages list view models that hold only keys; the text, author and
/// counts arrive as separate entities.
library;

import '../json.dart';
import '../utils/iterable.dart';
import 'feed_parser.dart';
import 'rich_text_parser.dart';
import 'watch_parser.dart';
import 'youtube_models.dart';

class CommentParser {
  CommentParser._();

  static CommentsPage parse(Object? root, String videoId) {
    final entities = <String, Object?>{};
    for (final mutation in WatchParser.mutations(root)) {
      final key = string(mutation, ['entityKey']);
      if (key != null) entities[key] = at(mutation, ['payload']);
    }
    final comments = <Comment>[];
    String? continuation;
    walk(root, (key, value) {
      switch (key) {
        case 'frameworkUpdates':
        case 'header':
        case 'responseContext':
          return false;
        case 'commentThreadRenderer':
          final replies = at(value, ['replies', 'commentRepliesRenderer']);
          final comment = _comment(
              at(value, ['commentViewModel', 'commentViewModel']), entities, videoId);
          if (comment != null) {
            comments.add(comment.copy(
              repliesText: text(replies, ['viewReplies', 'buttonRenderer', 'text']),
              repliesToken: FeedParser.continuationToken(replies),
            ));
          }
          return false;
        case 'commentViewModel':
          final comment = _comment(value, entities, videoId);
          if (comment != null) comments.add(comment);
          return false;
        case 'continuationItemRenderer':
          final token = FeedParser.continuationToken(value);
          if (token != null) continuation = token;
          return false;
      }
      return true;
    });
    return CommentsPage(
      comments: comments.toList().distinctBy((it) => it.id).toList(),
      continuation: continuation,
      countText: text(find(root, 'commentsHeaderRenderer'), ['countText']),
    );
  }

  static List<CommentSort> sorts(Object? panel) {
    final result = <CommentSort>[];
    for (final item in array(
        find(at(panel, ['header']), 'sortFilterSubMenuRenderer'),
        ['subMenuItems'])) {
      final title = string(item, ['title']);
      if (title == null) continue;
      final token =
          string(find(at(item, ['serviceEndpoint']), 'continuationCommand'), ['token']);
      if (token == null) continue;
      result.add(CommentSort(title, token, boolean(item, ['selected']) == true));
    }
    return result;
  }

  static Comment? _comment(
    Object? model,
    Map<String, Object?> entities,
    String videoId,
  ) {
    final entity = at(entities[string(model, ['commentKey'])],
        ['commentEntityPayload']);
    if (entity == null) return null;
    final state = at(entities[string(model, ['toolbarStateKey'])],
        ['engagementToolbarStateEntityPayload']);
    final surface = at(entities[string(model, ['toolbarSurfaceKey'])],
        ['engagementToolbarSurfaceEntityPayload']);
    final author = at(entity, ['author']);

    LikeStatus likeStatus;
    switch (string(state, ['likeState'])) {
      case 'TOOLBAR_LIKE_STATE_LIKED':
        likeStatus = LikeStatus.LIKE;
      case 'TOOLBAR_LIKE_STATE_DISLIKED':
        likeStatus = LikeStatus.DISLIKE;
      default:
        likeStatus = LikeStatus.NONE;
    }

    String? action(String name) => string(
        find(at(surface, [name]), 'performCommentActionEndpoint'), ['action']);
    final commentId = string(entity, ['properties', 'commentId']);
    if (commentId == null) return null;
    final displayName = string(author, ['displayName']);
    final authorName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName
        : (_legacyName(author) ?? '');
    final likesRaw = (likeStatus == LikeStatus.LIKE
            ? string(entity, ['toolbar', 'likeCountLiked'])
            : null) ??
        string(entity, ['toolbar', 'likeCountNotliked']);
    final likesText = likesRaw == null ? null : _blankToNull(likesRaw.trim());
    return Comment(
      id: commentId,
      author: authorName,
      authorId: string(author, ['channelId']),
      authorAvatar: string(author, ['avatarThumbnailUrl']),
      isCreator: boolean(author, ['isCreator']) == true,
      isVerified: boolean(author, ['isVerified']) == true ||
          boolean(author, ['isArtist']) == true,
      isPinned: string(model, ['pinnedText']) != null,
      isHearted: string(state, ['heartState']) == 'TOOLBAR_HEART_STATE_HEARTED',
      body: RichTextParser.attributed(at(entity, ['properties', 'content']), videoId) ??
          const RichText(''),
      publishedText: string(entity, ['properties', 'publishedTime']),
      // YouTube sends the count with and without the account's own like.
      likesText: likesText,
      likeStatus: likeStatus,
      repliesText: null,
      repliesToken: null,
      likeAction: action('likeCommand'),
      unlikeAction: action('unlikeCommand'),
      dislikeAction: action('dislikeCommand'),
      undislikeAction: action('undislikeCommand'),
      replyParams: string(
          find(at(surface, ['replyCommand']), 'createCommentReplyEndpoint'),
          ['createReplyParams']),
    );
  }

  /// YouTube sends no name for a channel without a handle, but its old
  /// address holds one, as in `/user/name`.
  static String? _legacyName(Object? author) {
    final url = string(
        find(at(author, ['channelCommand']), 'browseEndpoint'),
        ['canonicalBaseUrl']);
    if (url == null || url.startsWith('/channel/')) return null;
    final name = url.substringAfterLast('/');
    return name.trim().isEmpty ? null : name;
  }
}

String? _blankToNull(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
