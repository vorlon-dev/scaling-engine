/// Port of `models/body/NextBody.kt`.
library;

import '../context.dart';

/// data class
class NextBody {
  final Context context;
  final String? videoId;
  final String? playlistId;
  final String? playlistSetVideoId;
  final int? index;
  final String? params;
  final String? continuation;
  final bool contentCheckOk;
  final bool racyCheckOk;

  const NextBody({
    required this.context,
    this.videoId,
    this.playlistId,
    this.playlistSetVideoId,
    this.index,
    this.params,
    this.continuation,
    required this.contentCheckOk,
    required this.racyCheckOk,
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'context': context.toJson(),
        if (videoId != null) 'videoId': videoId,
        if (playlistId != null) 'playlistId': playlistId,
        if (playlistSetVideoId != null) 'playlistSetVideoId': playlistSetVideoId,
        if (index != null) 'index': index,
        if (params != null) 'params': params,
        if (continuation != null) 'continuation': continuation,
        'contentCheckOk': contentCheckOk,
        'racyCheckOk': racyCheckOk,
      };
}
