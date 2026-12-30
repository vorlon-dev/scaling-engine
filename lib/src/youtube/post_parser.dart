/// Port of `youtube/PostParser.kt`.
library;

import '../json.dart';
import 'feed_parser.dart';
import 'rich_text_parser.dart';
import 'youtube_models.dart';

class PostParser {
  PostParser._();

  static PostItem? post(Object? node) {
    final id = string(node, ['postId']);
    if (id == null) return null;
    final author = text(node, ['authorText']);
    if (author == null) return null;
    final attachment = at(node, ['backstageAttachment']);
    final images = findAll(attachment, 'backstageImageRenderer')
        .map((it) => largestImage(it, ['image', 'sources']))
        .whereType<String>()
        .toList();
    final pollChoices = array(at(attachment, ['pollRenderer']), ['choices'])
        .map((it) => text(it, ['text']))
        .whereType<String>()
        .toList();
    return PostItem(
      id: id,
      author: author,
      authorAvatar: largestImage(node, ['authorThumbnail', 'thumbnails']),
      publishedText: text(node, ['publishedTimeText']),
      body: RichTextParser.runs(at(node, ['contentText'])),
      images: images,
      video: at(attachment, ['videoRenderer']) == null
          ? null
          : FeedParser.video(at(attachment, ['videoRenderer'])),
      pollChoices: pollChoices,
      likesText: text(node, ['voteCount']),
    );
  }
}
