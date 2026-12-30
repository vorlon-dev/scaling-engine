/// Port of `youtube/PlayerParser.kt`.
library;

import '../json.dart';
import 'youtube_models.dart';

class PlayerParser {
  PlayerParser._();

  /// What [contentWarning] and [extras] read: about 3 kB of an answer that
  /// is otherwise 150 kB. Verify additions live.
  static const String FIELD_MASK =
      'playabilityStatus,'
      'captions.playerCaptionsTracklistRenderer.captionTracks(name,languageCode,kind,baseUrl),'
      'storyboards.playerStoryboardSpecRenderer.spec,'
      'videoDetails.lengthSeconds';

  static String? contentWarning(Object? root) {
    final status = at(root, ['playabilityStatus']);
    if (string(status, ['status']) != 'CONTENT_CHECK_REQUIRED') return null;
    return string(status, ['reason']) ??
        (text(find(status, 'interstitialViewModel'), ['description']) ?? '');
  }

  static bool isAccepted(Object? root) =>
      string(root, ['playabilityStatus', 'status']) == 'OK';

  static bool isConnectionRefusal(Object? root) {
    final status = string(root, ['playabilityStatus', 'status']);
    return status == 'LOGIN_REQUIRED' || status == 'UNPLAYABLE';
  }

  static PlayerExtras extras(Object? root) {
    final captions = <CaptionTrack>[];
    for (final it in array(root,
        ['captions', 'playerCaptionsTracklistRenderer', 'captionTracks'])) {
      final name = text(it, ['name']);
      if (name == null) continue;
      final languageCode = string(it, ['languageCode']);
      if (languageCode == null) continue;
      final baseUrl = string(it, ['baseUrl']);
      if (baseUrl == null) continue;
      captions.add(CaptionTrack(
        name: name,
        languageCode: languageCode,
        isAutomatic: string(it, ['kind']) == 'asr',
        url: absoluteUrl(baseUrl),
      ));
    }
    final durationMs =
        (int.tryParse(string(root, ['videoDetails', 'lengthSeconds']) ?? '') ?? 0) *
            1000;
    return PlayerExtras(
      captions: captions,
      storyboard: storyboard(
          string(root, ['storyboards', 'playerStoryboardSpecRenderer', 'spec']),
          durationMs),
      contentWarning: contentWarning(root),
    );
  }

  /// Spec: base URL with $L/$N/$M, then per level
  /// `width#height#count#columns#rows#interval#name#signature`.
  static Storyboard? storyboard(String? spec, int durationMs) {
    if (spec == null) return null;
    final sections = spec.split('|');
    final levels = sections.skip(1);
    Storyboard? result;
    var level = 0;
    for (final section in levels) {
      final fields = section.split('#');
      if (fields.length >= 8) {
        final frameWidth = int.tryParse(fields[0]);
        final frameHeight = int.tryParse(fields[1]);
        final count = int.tryParse(fields[2]);
        final columns = int.tryParse(fields[3]);
        final rows = int.tryParse(fields[4]);
        // Level 0 covers the whole video in a fixed number of frames and
        // reports no interval.
        var interval = int.tryParse(fields[5]);
        if (interval != null && interval <= 0) interval = null;
        if (frameWidth != null &&
            frameHeight != null &&
            count != null &&
            count > 0 &&
            columns != null &&
            columns > 0 &&
            rows != null &&
            rows > 0) {
          if (interval == null) {
            interval = durationMs ~/ count;
            if (interval < 1) interval = 1;
          }
          result = Storyboard(
            urlTemplate: sections[0]
                    .replaceAll('\$L', '$level')
                    .replaceAll('\$N', fields[6]) +
                '&sigh=' +
                fields[7],
            frameWidth: frameWidth,
            frameHeight: frameHeight,
            frameCount: count,
            columns: columns,
            rows: rows,
            intervalMs: interval,
          );
        }
      }
      level++;
    }
    return result;
  }

  static List<CaptionCue> captionCues(Object? root) {
    final cues = <CaptionCue>[];
    for (final event in array(root, ['events'])) {
      // Rolling automatic captions emit extra events that only append a line
      // break.
      if (string(event, ['aAppend']) == '1') continue;
      final start = int.tryParse(string(event, ['tStartMs']) ?? '');
      if (start == null) continue;
      final text = array(event, ['segs'])
          .map((it) => string(it, ['utf8']) ?? '')
          .join()
          .trim();
      if (text.isEmpty) continue;
      final duration = int.tryParse(string(event, ['dDurationMs']) ?? '') ?? 0;
      cues.add(CaptionCue(start, start + duration, text));
    }
    cues.sort((a, b) => a.startMs.compareTo(b.startMs));
    // Automatic captions overlap the next line. Ending each one when the next
    // starts keeps a single line up.
    final result = <CaptionCue>[];
    for (var index = 0; index < cues.length; index++) {
      final cue = cues[index];
      final next =
          index + 1 < cues.length ? cues[index + 1].startMs : 0x7FFFFFFFFFFFFFFF;
      if (next > cue.startMs && next < cue.endMs) {
        result.add(cue.copy(endMs: next));
      } else {
        result.add(cue);
      }
    }
    return result;
  }
}
