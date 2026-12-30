/// Port of `models/Runs.kt`.
library;

import '../json.dart';
import '../utils/iterable.dart';

final RegExp _runSeparatorRegex = RegExp(r'[&,]');

/// data class
class Runs {
  final List<Run>? runs;

  const Runs({this.runs});

  factory Runs.fromJson(Map<String, Object?> json) =>
      Runs(runs: _runsOf(json['runs']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (runs != null) 'runs': runs!.map((r) => r.toJson()).toList(),
      };
}

/// data class
class Run {
  final String text;
  final NavigationEndpoint? navigationEndpoint;
  final bool? bold;
  final bool? italics;

  const Run({
    required this.text,
    this.navigationEndpoint,
    this.bold,
    this.italics,
  });

  factory Run.fromJson(Map<String, Object?> json) => Run(
        text: jstr(json['text']) ?? '',
        navigationEndpoint: _endpointOf(json['navigationEndpoint']),
        bold: jbool(json['bold']),
        italics: jbool(json['italics']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'text': text,
        if (navigationEndpoint != null)
          'navigationEndpoint': navigationEndpoint!.toJson(),
        if (bold != null) 'bold': bold,
        if (italics != null) 'italics': italics,
      };
}

/// data class
class NavigationEndpoint {
  final BrowseEndpoint? browseEndpoint;
  final WatchEndpoint? watchEndpoint;
  final WatchPlaylistEndpoint? watchPlaylistEndpoint;

  const NavigationEndpoint({
    this.browseEndpoint,
    this.watchEndpoint,
    this.watchPlaylistEndpoint,
  });

  factory NavigationEndpoint.fromJson(Map<String, Object?> json) =>
      NavigationEndpoint(
        browseEndpoint: _browseOf(json['browseEndpoint']),
        watchEndpoint: _watchOf(json['watchEndpoint']),
        watchPlaylistEndpoint: _watchPlaylistOf(json['watchPlaylistEndpoint']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (browseEndpoint != null) 'browseEndpoint': browseEndpoint!.toJson(),
        if (watchEndpoint != null) 'watchEndpoint': watchEndpoint!.toJson(),
        if (watchPlaylistEndpoint != null)
          'watchPlaylistEndpoint': watchPlaylistEndpoint!.toJson(),
      };
}

/// data class
class BrowseEndpoint {
  final String browseId;
  final String? params;

  const BrowseEndpoint({required this.browseId, this.params});

  factory BrowseEndpoint.fromJson(Map<String, Object?> json) => BrowseEndpoint(
        browseId: jstr(json['browseId']) ?? '',
        params: jstr(json['params']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'browseId': browseId,
        if (params != null) 'params': params,
      };
}

/// data class
class WatchEndpoint {
  final String videoId;
  final String? playlistId;
  final int? index;
  final String? params;

  const WatchEndpoint({
    required this.videoId,
    this.playlistId,
    this.index,
    this.params,
  });

  factory WatchEndpoint.fromJson(Map<String, Object?> json) => WatchEndpoint(
        videoId: jstr(json['videoId']) ?? '',
        playlistId: jstr(json['playlistId']),
        index: jint(json['index']),
        params: jstr(json['params']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'videoId': videoId,
        if (playlistId != null) 'playlistId': playlistId,
        if (index != null) 'index': index,
        if (params != null) 'params': params,
      };
}

/// data class
class WatchPlaylistEndpoint {
  final String playlistId;
  final String? params;

  const WatchPlaylistEndpoint({required this.playlistId, this.params});

  factory WatchPlaylistEndpoint.fromJson(Map<String, Object?> json) =>
      WatchPlaylistEndpoint(
        playlistId: jstr(json['playlistId']) ?? '',
        params: jstr(json['params']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'playlistId': playlistId,
        if (params != null) 'params': params,
      };
}

List<Run> _runsOf(Object? value) {
  final list = jlist(value) ?? const [];
  return list
      .map((e) => jmap(e))
      .whereType<Map<String, Object?>>()
      .map(Run.fromJson)
      .toList();
}

NavigationEndpoint? _endpointOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : NavigationEndpoint.fromJson(map);
}

BrowseEndpoint? _browseOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : BrowseEndpoint.fromJson(map);
}

WatchEndpoint? _watchOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : WatchEndpoint.fromJson(map);
}

WatchPlaylistEndpoint? _watchPlaylistOf(Object? value) {
  final map = jmap(value);
  return map == null ? null : WatchPlaylistEndpoint.fromJson(map);
}

/// Port of `List<Run>.splitBySeparator()`.
List<List<Run>> splitBySeparator(List<Run> runs) {
  final result = <List<Run>>[];
  var current = <Run>[];
  for (final run in runs) {
    if (run.text == ' • ') {
      result.add(current);
      current = <Run>[];
    } else {
      current.add(run);
    }
  }
  result.add(current);
  return result;
}

/// Port of `List<List<Run>>.clean()`.
List<List<Run>> clean(List<List<Run>> lists) {
  final first = lists.getOrNull(0)?.getOrNull(0);
  if (first != null &&
      (first.navigationEndpoint != null ||
          _runSeparatorRegex.hasMatch(first.text))) {
    return lists;
  }
  return lists.skip(1).toList();
}

/// Port of `List<Run>.oddElements()`.
List<Run> oddElements(List<Run> runs) {
  final result = <Run>[];
  for (var i = 0; i < runs.length; i += 2) {
    result.add(runs[i]);
  }
  return result;
}
