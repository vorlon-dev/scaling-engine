/// Port of `Captions.kt` — transcript cues and public caption tracks.
library;

import 'dart:convert';

import 'errors.dart';
import 'http.dart';
import 'innertube.dart';
import 'json.dart';
import 'models/models.dart';
import 'models/response/get_transcript_response.dart';
import 'response_body.dart';
import 'utils/iterable.dart';

// data class
class TranscriptCue {
  final String text;
  final int startMs;
  final int durationMs;

  const TranscriptCue({
    required this.text,
    required this.startMs,
    required this.durationMs,
  });

  @override
  String toString() =>
      'TranscriptCue(text=${text.trim().isEmpty ? 'missing' : 'present'}, '
      'startMs=$startMs, durationMs=$durationMs)';
}

final RegExp _safeVideoId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
const int _maxTranscriptBytes = 4 * 1024 * 1024;
const int _maxTranscriptCues = 20000;
const int _maxTranscriptCueTextLength = 16 * 1024;
const int _maxCaptionBytes = 4 * 1024 * 1024;

/// Decodes a bounded JSON object without relying on an unbounded
/// content-negotiation read.
Map<String, Object?> bodyAsJsonObjectLimited(String body) {
  try {
    final decoded = jsonDecode(body);
    final map = jmap(decoded);
    if (map == null) {
      throw ArgumentError('Invalid response JSON');
    }
    return map;
  } on ArgumentError {
    rethrow;
  } on FormatException {
    throw ArgumentError('Invalid response JSON');
  }
}

/// Requests and parses transcript cues with bounded response, cue-count, and
/// cue-text allocations.
extension InnerTubeTranscript on InnerTube {
  Future<List<TranscriptCue>> transcriptCues(
    YouTubeClient client,
    String videoId,
  ) async {
    if (!_safeVideoId.hasMatch(videoId)) {
      throw ArgumentError('Invalid video ID');
    }
    final body = await getTranscriptText(client, videoId, _maxTranscriptBytes);
    // Decoding and mapping a long transcript is CPU work; Dart is
    // single-isolate, so the caller can move this off their UI thread by
    // awaiting from a worker if needed.
    return _parseTranscriptCues(body);
  }
}

List<TranscriptCue> _parseTranscriptCues(String body) {
  final transcript = GetTranscriptResponse.fromJson(bodyAsJsonObjectLimited(body));
  final groups =
      transcript.actions
          ?.map((action) =>
              action.updateEngagementPanelAction
                  ?.content
                  ?.transcriptRenderer
                  ?.body
                  ?.transcriptBodyRenderer)
          .firstWhereOrNull((element) => element != null)
          ?.cueGroups ??
      const <GetTranscriptCueGroup>[];
  if (groups.length > _maxTranscriptCues) {
    throw ArgumentError('Transcript cue count exceeded the supported limit');
  }
  final cues = <TranscriptCue>[];
  for (final group in groups) {
    for (final entry in group.transcriptCueGroupRenderer?.cues ?? const []) {
      final cue = entry.transcriptCueRenderer;
      if (cue == null) continue;
      final text = cue.cue?.simpleText
          ?.replaceAll('\u266a', '')
          .trim();
      if (text == null ||
          text.isEmpty ||
          text.length > _maxTranscriptCueTextLength) {
        continue;
      }
      final startMs = cue.startOffsetMs;
      if (startMs == null) continue;
      final durationMs = cue.durationMs ?? 0;
      if (startMs < 0 || durationMs < 0 || startMs > 9223372036854775807 - durationMs) {
        continue;
      }
      if (cues.length >= _maxTranscriptCues) {
        throw ArgumentError('Transcript cue count exceeded the supported limit');
      }
      cues.add(TranscriptCue(text: text, startMs: startMs, durationMs: durationMs));
    }
  }
  return cues;
}

extension InnerTubeCaptions on InnerTube {
  /// Fetches a public YouTube caption track without redirects, cookies, or
  /// account headers.
  Future<String> fetchCaptionText(String url) async {
    final captionUrl = _validatedCaptionUrl(url);
    String body;
    try {
      final streaming = await noRedirectClient.openStream(ZoozyHttpRequest(
        method: 'GET',
        url: captionUrl,
      ));
      try {
        body = await bodyAsTextLimited(streaming, _maxCaptionBytes);
      } finally {
        await streaming.channel.cancel(null);
      }
    } on ZoozyCancellationException {
      rethrow;
    } catch (_) {
      throw StateError('Caption request failed');
    }
    return body;
  }
}

Uri _validatedCaptionUrl(String value) {
  final url = Uri.parse(value);
  final bool validEndpoint;
  switch (url.host) {
    case 'youtube.com':
    case 'www.youtube.com':
    case 'music.youtube.com':
    case 'm.youtube.com':
      validEndpoint = url.path == '/api/timedtext';
    case 'video.google.com':
      validEndpoint = url.path == '/timedtext';
    default:
      validEndpoint = false;
  }
  if (!(url.scheme == 'https' &&
      url.port == 443 &&
      validEndpoint &&
      url.userInfo.isEmpty)) {
    throw ArgumentError('Caption URL must use an approved YouTube HTTPS endpoint');
  }
  return url;
}
