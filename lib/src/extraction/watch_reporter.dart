/// Port of `extraction/WatchReporter.kt`.
library;

import 'dart:async';

import '../errors.dart' show ZoozyCancellationException;
import '../innertube.dart' show InnerTube;
import '../logger.dart';
import '../models/youtube_client.dart' show YouTubeClient;
import '../utils/concurrency.dart' show TaskScope;
import 'extraction_models.dart' show PlaybackTrackingData;

const String _watchReporterTag = 'WatchReporter';
const int _firstFlushMs = 10000;
const int _flushIntervalMs = 30000;
const int _maxStepMs = 2000;
const int _maxAttempts = 3;
const int _retryDelayMs = 5000;

/// Tells YouTube what was watched, the way its own player does: one playback
/// ping, then the watched ranges. This feeds the account's history, its resume
/// positions and its recommendations.
///
/// Create one per playback from [ExtractedStream.playbackTracking]. Call it
/// from one thread. Reports are sent in [scope] with the session that was
/// active on creation. A failed report is repeated twice, then logged, never
/// thrown.
class WatchReporter {
  final InnerTube innerTube;
  final TaskScope scope;
  final PlaybackTrackingData tracking;

  /// The itag that plays.
  final int? format;

  /// [YouTubeClient.WEB_REMIX] files the playback under YouTube Music.
  final YouTubeClient client;
  final InnerTubeLogger logger;

  final InnerTube.SessionSnapshot session;

  bool _started = false;
  int _rangeStartMs = -1;
  int _lastPositionMs = -1;
  int _watchedMs = 0;
  int _nextFlushMs = _firstFlushMs;

  WatchReporter({
    required this.innerTube,
    required this.scope,
    required this.tracking,
    this.format,
    YouTubeClient? client,
    InnerTubeLogger? logger,
  })  : client = client ?? YouTubeClient.WEB,
        logger = logger ?? innerTubeLoggerNone,
        session = innerTube.sessionSnapshot();

  /// Call a few times per second while media plays, and not while it is
  /// paused.
  void onPosition(int positionMs) {
    if (!_started) {
      _started = true;
      final url = tracking.playbackUrl;
      if (url != null) {
        _send(() async {
          final response = await innerTube.registerPlaybackWithSession(
            client: client,
            url: url,
            cpn: tracking.clientPlaybackNonce,
            playlistId: null,
            requestSession: session,
            currentMediaTime: _seconds(positionMs),
            format: format,
          );
          return response.statusCode;
        });
      }
    }
    final step = positionMs - _lastPositionMs;
    if (_lastPositionMs < 0 || step < 0 || step > _maxStepMs) {
      // A seek ends the current range.
      flush();
      _rangeStartMs = positionMs;
    } else {
      _watchedMs += step;
    }
    _lastPositionMs = positionMs;
    if (_watchedMs >= _nextFlushMs) {
      flush();
      _nextFlushMs = _watchedMs + _flushIntervalMs;
    }
  }

  /// Reports what is still open. Pass true when playback ends or the video
  /// changes.
  ///
  /// Kotlin: `flush(final: Boolean = false)` — Dart has no `final` parameter
  /// name, so the flag is a positional optional.
  void flush([bool isFinal = false]) {
    final start = _rangeStartMs;
    final end = _lastPositionMs;
    if (start < 0 || end <= start) return;
    _rangeStartMs = end;
    final watched = _watchedMs;
    final url = tracking.watchtimeUrl;
    if (url == null) return;
    _send(() async {
      final response = await innerTube.registerWatchtimeWithSession(
        client: client,
        url: url,
        cpn: tracking.clientPlaybackNonce,
        startTimes: _seconds(start),
        endTimes: _seconds(end),
        currentMediaTime: _seconds(end),
        realTime: _seconds(watched),
        final: isFinal,
        format: format,
        requestSession: session,
      );
      return response.statusCode;
    });
  }

  void _send(Future<int> Function() block) {
    scope.launch(() async {
      for (var attempt = 0; attempt < _maxAttempts; attempt++) {
        String? failure;
        try {
          final status = await block();
          if (status >= 200 && status < 300) return;
          // Anything else YouTube refuses stays refused.
          if (status != 429 && status < 500) {
            logW(
              logger,
              _watchReporterTag,
              'Watch report returned HTTP $status',
            );
            return;
          }
          failure = 'HTTP $status';
        } catch (error) {
          if (error is ZoozyCancellationException) rethrow;
          failure = error.runtimeType.toString();
        }
        if (attempt == _maxAttempts - 1) {
          logW(logger, _watchReporterTag, 'Watch report failed ($failure)');
        } else {
          await Future<void>.delayed(
            Duration(milliseconds: _retryDelayMs << attempt),
          );
        }
      }
    });
  }

  /// Seconds with three decimals and a point, whatever the locale.
  String _seconds(int ms) =>
      '${ms ~/ 1000}.${(ms % 1000).toString().padLeft(3, '0')}';
}
