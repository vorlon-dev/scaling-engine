/// Port of `InnerTubeLogger.kt`.
library;

enum InnerTubeLogLevel { debug, info, warn, error }

class InnerTubeLogEvent {
  final InnerTubeLogLevel level;
  final String tag;
  final String message;
  final String? mediaId;
  final Map<String, String> details;

  const InnerTubeLogEvent(
    this.level,
    this.tag,
    this.message, {
    this.mediaId,
    this.details = const {},
  });

  @override
  String toString() =>
      'InnerTubeLogEvent(${level.name.toUpperCase()} $tag: $message'
      '${mediaId == null ? '' : ', mediaId=$mediaId'}'
      '${details.isEmpty ? '' : ', details=$details'})';
}

typedef InnerTubeLogger = void Function(InnerTubeLogEvent event);

final InnerTubeLogger innerTubeLoggerNone = (_) {};

void logD(
  InnerTubeLogger logger,
  String tag,
  String message, {
  String? mediaId,
  Map<String, String> details = const {},
}) =>
    logger(InnerTubeLogEvent(InnerTubeLogLevel.debug, tag, message,
        mediaId: mediaId, details: details));

void logI(
  InnerTubeLogger logger,
  String tag,
  String message, {
  String? mediaId,
  Map<String, String> details = const {},
}) =>
    logger(InnerTubeLogEvent(InnerTubeLogLevel.info, tag, message,
        mediaId: mediaId, details: details));

void logW(
  InnerTubeLogger logger,
  String tag,
  String message, {
  String? mediaId,
  Map<String, String> details = const {},
}) =>
    logger(InnerTubeLogEvent(InnerTubeLogLevel.warn, tag, message,
        mediaId: mediaId, details: details));

void logE(
  InnerTubeLogger logger,
  String tag,
  String message, {
  String? mediaId,
  Map<String, String> details = const {},
}) =>
    logger(InnerTubeLogEvent(InnerTubeLogLevel.error, tag, message,
        mediaId: mediaId, details: details));
