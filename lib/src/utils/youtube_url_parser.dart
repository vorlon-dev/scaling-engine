/// Port of `utils/YouTubeUrlParser.kt`. Dart has no nested classes, so the
/// sealed URL variants live at library scope.
library;

import '../models/runs.dart';

sealed class ParsedUrl {
  String get id;
}

class _VideoUrl extends ParsedUrl {
  @override
  final String id;

  _VideoUrl(this.id);
}

class _PlaylistUrl extends ParsedUrl {
  @override
  final String id;

  _PlaylistUrl(this.id);
}

class _AlbumUrl extends ParsedUrl {
  @override
  final String id;

  _AlbumUrl(this.id);
}

class _ArtistUrl extends ParsedUrl {
  @override
  final String id;

  _ArtistUrl(this.id);
}

class YouTubeUrlParser {
  YouTubeUrlParser._();

  static const _videoPaths = ['/shorts/', '/live/', '/embed/', '/v/'];
  static const _youtubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'www.music.youtube.com',
    'www.youtube-nocookie.com',
  };
  static const _musicHosts = {'music.youtube.com', 'www.music.youtube.com'};
  static final _videoId = RegExp(r'[a-zA-Z0-9_-]{11}');
  static final _playlistId = RegExp(r'[a-zA-Z0-9_-]+');
  static final _clockTime =
      RegExp(r'^(?:(\d{1,9})h)?(?:(\d{1,9})m)?(?:(\d{1,9})s?)?$');
  static final _artistId = RegExp(r'[a-zA-Z0-9_-]+');

  static bool isYouTubeUrl(String text) => parse(text) != null;

  static ParsedUrl? parse(String url) {
    final parsed = _parseUrl(url);
    if (parsed == null) return null;
    final path = parsed.path;
    final host = parsed.host;

    if (host == 'youtu.be') {
      final id = _trimSlashes(path.substring(1));
      return _videoId.hasMatch(id) ? _VideoUrl(id) : null;
    }
    if (!_youtubeHosts.contains(host)) return null;

    if (path == '/watch') {
      final v = parsed.queryParameters['v'];
      return v != null && _videoId.hasMatch(v) ? _VideoUrl(v) : null;
    }
    for (final prefix in _videoPaths) {
      if (path.startsWith(prefix)) {
        final id = _trimSlashes(path.substring(prefix.length));
        if (_videoId.hasMatch(id)) return _VideoUrl(id);
        return null;
      }
    }
    if (path == '/playlist') {
      final list = parsed.queryParameters['list'];
      if (list == null || !_playlistId.hasMatch(list)) return null;
      if (_musicHosts.contains(host) && _isAlbumLikeId(list)) {
        return _AlbumUrl(list);
      }
      return _PlaylistUrl(list);
    }
    if (!_musicHosts.contains(host)) return null;
    if (path.startsWith('/browse/')) {
      final id = path.substring('/browse/'.length);
      if (!id.startsWith('MPRE') || !_playlistId.hasMatch(id)) return null;
      return _AlbumUrl(id);
    }
    if (path.startsWith('/channel/')) {
      final id = path.substring('/channel/'.length);
      if (!_artistId.hasMatch(id)) return null;
      return _ArtistUrl(id);
    }
    return null;
  }

  static String _trimSlashes(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  static String? extractVideoId(String url) {
    final parsed = parse(url);
    return parsed is _VideoUrl ? parsed.id : null;
  }

  /// Where a shared video link starts, from `t`, `start` or a `#t=` fragment
  /// written as `90`, `90s` or `1h2m3s`. Null when [url] is not a video
  /// link or names no valid position.
  static int? extractStartPositionMs(String url) {
    if (extractVideoId(url) == null) return null;
    final parsed = _parseUrl(url);
    if (parsed == null) return null;
    final fragment = parsed.fragment;
    final value = parsed.queryParameters['t'] ??
        parsed.queryParameters['start'] ??
        (fragment.startsWith('t=') ? fragment.substring(2) : null);
    if (value == null || value.isEmpty) return null;
    final match = _clockTime.firstMatch(value);
    if (match == null || match.end != value.length) return null;
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    return (hours * 3600 + minutes * 60 + seconds) * 1000;
  }

  static String? extractPlaylistId(String url) {
    final parsed = parse(url);
    if (parsed is _PlaylistUrl) return parsed.id;
    if (parsed is _AlbumUrl) return parsed.id;
    return null;
  }

  static WatchEndpoint? createWatchEndpoint(String url) {
    final id = extractVideoId(url);
    return id == null ? null : WatchEndpoint(videoId: id);
  }

  static Uri? _parseUrl(String value) {
    final input = value.trim();
    if (input.isEmpty || RegExp(r'\s').hasMatch(input)) return null;
    final lower = input.toLowerCase();
    final candidate =
        lower.startsWith('https://') || lower.startsWith('http://')
            ? input
            : 'https://$input';
    final uri = Uri.tryParse(candidate);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.userInfo.isNotEmpty) return null;
    return uri;
  }

  static bool _isAlbumLikeId(String id) =>
      id.startsWith('OLAK5uy_') || id.startsWith('MPRE');
}
