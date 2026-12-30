/// Port of `youtube/FeedFilter.kt`.
library;

import '../utils/iterable.dart';
import 'feed_parser.dart';
import 'youtube_models.dart';

/// The kinds of video left out of a feed.
/// data class
class FeedFilter {
  final bool membersOnly;
  final bool live;
  final bool pastLive;

  const FeedFilter({
    this.membersOnly = false,
    this.live = false,
    this.pastLive = false,
  });

  bool shows(VideoItem video) =>
      !((membersOnly && video.membersOnly) ||
          (live && video.isLive) ||
          (pastLive && video.wasLive));

  /// Drops hidden videos, and the rows and headers left with nothing in them.
  List<FeedItem> apply(List<FeedItem> items) {
    if (this == FeedFilter.NONE) return items;
    final result = <FeedItem>[];
    for (final item in items) {
      if (item is VideoItem) {
        if (shows(item)) result.add(item);
      } else if (item is Shelf) {
        final filtered = apply(item.items);
        if (filtered.isNotEmpty) result.add(item.copy(items: filtered));
      } else if (item is PostItem) {
        result.add(item.copy(
            video:
                item.video != null && shows(item.video!) ? item.video : null));
      } else {
        result.add(item);
      }
    }
    return withoutEmptyHeaders(result);
  }

  @override
  bool operator ==(Object other) =>
      other is FeedFilter &&
      other.membersOnly == membersOnly &&
      other.live == live &&
      other.pastLive == pastLive;

  @override
  int get hashCode => Object.hash(membersOnly, live, pastLive);

  static const FeedFilter NONE = FeedFilter();
}

/// Port of `List<FeedItem>.withoutEmptyHeaders()`.
List<FeedItem> withoutEmptyHeaders(List<FeedItem> items) {
  final result = <FeedItem>[];
  for (var index = 0; index < items.length; index++) {
    final item = items[index];
    final next = index + 1 < items.length ? items[index + 1] : null;
    if (item is! FeedHeader || (next != null && next is! FeedHeader)) {
      result.add(item);
    }
  }
  return result;
}
