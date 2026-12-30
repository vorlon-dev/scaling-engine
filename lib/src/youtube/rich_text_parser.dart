/// Port of `youtube/RichTextParser.kt`.
library;

import '../json.dart';
import '../utils/utils.dart';
import 'youtube_models.dart';

class RichTextParser {
  RichTextParser._();

  /// Parses `{content, commandRuns}`. Offsets are UTF-16 units, the same as
  /// Dart string indices.
  static RichText? attributed(Object? node, String? currentVideoId) {
    final content = string(node, ['content']);
    if (content == null) return null;
    final links = <TextLink>[];
    for (final run in array(node, ['commandRuns'])) {
      final start = integer(run, ['startIndex']) ?? 0;
      final length = integer(run, ['length']);
      if (length == null) continue;
      final end = start + length;
      if (start < 0 || start > end || end > content.length) continue;
      final linkTarget =
          target(at(run, ['onTap', 'innertubeCommand']), currentVideoId);
      if (linkTarget != null) links.add(TextLink(start, end, linkTarget));
    }
    return RichText(content, links);
  }

  /// Parses `runs`, where each piece of text carries its own link.
  static RichText runs(Object? node) {
    final buffer = StringBuffer(string(node, ['simpleText']) ?? '');
    final links = <TextLink>[];
    for (final run in array(node, ['runs'])) {
      final start = buffer.length;
      buffer.write(string(run, ['text']) ?? '');
      final linkTarget = target(at(run, ['navigationEndpoint']), null);
      if (linkTarget != null) {
        links.add(TextLink(start, buffer.length, linkTarget));
      }
    }
    return RichText(buffer.toString(), links);
  }

  static LinkTarget? target(Object? command, String? currentVideoId) {
    final watch = at(command, ['watchEndpoint']);
    if (watch != null) {
      final id = string(watch, ['videoId']);
      if (id == null) return null;
      final seconds = integer(watch, ['startTimeSeconds']);
      if (id == currentVideoId && seconds != null) {
        return LinkTargetSeek(seconds);
      }
      return LinkTargetVideo(id, seconds);
    }
    final browseId = string(command, ['browseEndpoint', 'browseId']);
    if (browseId != null) {
      if (browseId.startsWith('UC')) return LinkTargetChannel(browseId);
      if (browseId.startsWith('VL')) {
        return LinkTargetPlaylist(browseId.removePrefix('VL'));
      }
      final url =
          string(command, ['commandMetadata', 'webCommandMetadata', 'url']);
      if (url != null) {
        if (url.startsWith('/hashtag/')) {
          final decoded = _decodeOrNull(url.removePrefix('/hashtag/'));
          return decoded == null ? null : LinkTargetSearch('#$decoded');
        }
        return LinkTargetWeb('https://www.youtube.com$url');
      }
      return null;
    }
    final endpointUrl = string(command, ['urlEndpoint', 'url']);
    return endpointUrl == null
        ? null
        : LinkTargetWeb(unwrapRedirect(endpointUrl));
  }

  /// YouTube routes outgoing links through a tracking redirect that carries
  /// the real address in `q`.
  static String unwrapRedirect(String url) {
    final absolute =
        url.startsWith('/redirect') ? 'https://www.youtube.com$url' : url;
    if (!absolute.startsWith('https://www.youtube.com/redirect?')) {
      return absolute;
    }
    final query = absolute.substringAfter('?').split('&');
    String? found;
    for (final part in query) {
      if (part.startsWith('q=')) {
        found = part;
        break;
      }
    }
    if (found == null) return absolute;
    return _decodeOrNull(found.removePrefix('q=')) ?? absolute;
  }

  /// One badly encoded link must not lose the page it is on.
  static String? _decodeOrNull(String value) {
    try {
      return decodeQueryComponent(value);
    } catch (_) {
      return null;
    }
  }
}
