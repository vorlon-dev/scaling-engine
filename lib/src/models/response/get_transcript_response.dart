/// Port of `models/response/GetTranscriptResponse.kt`.
library;

import '../../json.dart';
import '../bounded_list_serializer.dart';

/// data class
class GetTranscriptResponse {
  final List<TranscriptAction>? actions;

  const GetTranscriptResponse({this.actions});

  factory GetTranscriptResponse.fromJson(Map<String, Object?> json) =>
      GetTranscriptResponse(
        actions: json.containsKey('actions') && json['actions'] != null
            ? TranscriptActionListSerializer.deserialize(json['actions'])
            : null,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (actions != null)
          'actions': actions!.map((a) => a.toJson()).toList(),
      };

  /// data class

  /// data class

  /// data class

  /// data class

  /// data class

  /// data class
}

GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction? _updateEngagementOf(
    Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.fromJson(map);
}

GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent?
    _contentOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent
          .fromJson(map);
}

GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent
        .ActionTranscriptRenderer?
    _transcriptRendererOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent
          .ActionTranscriptRenderer.fromJson(map);
}

GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent
        .ActionTranscriptRenderer.ActionBody?
    _bodyOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.ActionAction.ActionUpdateEngagementPanelAction.ActionContent
          .ActionTranscriptRenderer.ActionBody.fromJson(map);
}

GetTranscriptResponse
        .ActionAction
        .ActionUpdateEngagementPanelAction
        .ActionContent
        .ActionTranscriptRenderer
        .ActionBody
        .ActionTranscriptBodyRenderer?
    _transcriptBodyOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse
          .ActionAction.ActionUpdateEngagementPanelAction.ActionContent.ActionTranscriptRenderer.ActionBody
          .ActionTranscriptBodyRenderer.fromJson(map);
}

GetTranscriptResponse.CueGroupCueGroup.TranscriptCueGroupRendererTranscriptCueGroupRenderer?
    _transcriptCueGroupOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.CueGroupCueGroup.TranscriptCueGroupRendererTranscriptCueGroupRenderer.fromJson(
          map);
}

GetTranscriptResponse.CueCue.TranscriptCueRendererTranscriptCueRenderer? _transcriptCueRendererOf(
    Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.CueCue.TranscriptCueRendererTranscriptCueRenderer.fromJson(map);
}

GetTranscriptResponse.SimpleTextSimpleText? _simpleTextOf(Object? value) {
  final map = jmap(value);
  return map == null
      ? null
      : GetTranscriptResponse.SimpleTextSimpleText.fromJson(map);
}
class TranscriptAction {
  final TranscriptUpdateEngagementPanelAction? updateEngagementPanelAction;

  const TranscriptAction({this.updateEngagementPanelAction});

  factory TranscriptAction.fromJson(Map<String, Object?> json) => TranscriptAction(
        updateEngagementPanelAction:
            _updateEngagementOf(json['updateEngagementPanelAction']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (updateEngagementPanelAction != null)
          'updateEngagementPanelAction': updateEngagementPanelAction!.toJson(),
      };

  /// data class
}

class TranscriptUpdateEngagementPanelAction {
  final MusicShelfContent? content;

  const TranscriptUpdateEngagementPanelAction({this.content});

  factory TranscriptUpdateEngagementPanelAction.fromJson(Map<String, Object?> json) =>
      TranscriptUpdateEngagementPanelAction(content: _contentOf(json['content']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (content != null) 'content': content!.toJson(),
      };

  /// data class
}

class TranscriptContent {
  final TranscriptRenderer? transcriptRenderer;

  const MusicShelfContent({this.transcriptRenderer});

  factory MusicShelfContent.fromJson(Map<String, Object?> json) => MusicShelfContent(
        transcriptRenderer: _transcriptRendererOf(
            json['transcriptRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (transcriptRenderer != null)
          'transcriptRenderer': transcriptRenderer!.toJson(),
      };

  /// data class
}

class TranscriptRenderer {
  final TranscriptBody? body;

  const TranscriptRenderer({this.body});

  factory TranscriptRenderer.fromJson(Map<String, Object?> json) =>
      TranscriptRenderer(body: _bodyOf(json['body']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (body != null) 'body': body!.toJson(),
      };

  /// data class
}

class TranscriptBody {
  final TranscriptBodyRenderer? transcriptBodyRenderer;

  const TranscriptBody({this.transcriptBodyRenderer});

  factory TranscriptBody.fromJson(Map<String, Object?> json) => TranscriptBody(
        transcriptBodyRenderer:
            _transcriptBodyOf(json['transcriptBodyRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (transcriptBodyRenderer != null)
          'transcriptBodyRenderer': transcriptBodyRenderer!.toJson(),
      };

  /// data class
}

class TranscriptBodyRenderer {
  final List<TranscriptCueGroup> cueGroups;

  const TranscriptBodyRenderer({this.cueGroups = const []});

  factory TranscriptBodyRenderer.fromJson(
          Map<String, Object?> json) =>
      TranscriptBodyRenderer(
        cueGroups: json.containsKey('cueGroups') &&
                json['cueGroups'] != null
            ? TranscriptCueGroupListSerializer.deserialize(
                json['cueGroups'])
            : const [],
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'cueGroups': cueGroups.map((c) => c.toJson()).toList(),
      };
}

class TranscriptCueGroup {
  final TranscriptCueGroupRendererTranscriptCueGroupRenderer? transcriptCueGroupRenderer;

  const TranscriptCueGroup({this.transcriptCueGroupRenderer});

  factory TranscriptCueGroup.fromJson(Map<String, Object?> json) => TranscriptCueGroup(
        transcriptCueGroupRenderer:
            _transcriptCueGroupOf(json['transcriptCueGroupRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (transcriptCueGroupRenderer != null)
          'transcriptCueGroupRenderer': transcriptCueGroupRenderer!.toJson(),
      };
}

class TranscriptCueGroupRendererTranscriptCueGroupRenderer {
  final List<TranscriptCue> cues;

  const TranscriptCueGroupRendererTranscriptCueGroupRenderer({this.cues = const []});

  factory TranscriptCueGroupRendererTranscriptCueGroupRenderer.fromJson(Map<String, Object?> json) =>
      TranscriptCueGroupRendererTranscriptCueGroupRenderer(
        cues: json.containsKey('cues') && json['cues'] != null
            ? TranscriptCueListSerializer.deserialize(json['cues'])
            : const [],
      );

  Map<String, Object?> toJson() =>
      {'cues': cues.map((c) => c.toJson()).toList()};
}

class TranscriptCue {
  final TranscriptCueRendererTranscriptCueRenderer? transcriptCueRenderer;

  const TranscriptCue({this.transcriptCueRenderer});

  factory TranscriptCue.fromJson(Map<String, Object?> json) => TranscriptCue(
        transcriptCueRenderer:
            _transcriptCueRendererOf(json['transcriptCueRenderer']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (transcriptCueRenderer != null)
          'transcriptCueRenderer': transcriptCueRenderer!.toJson(),
      };
}

class TranscriptCueRendererTranscriptCueRenderer {
  final TranscriptSimpleText? cue;
  final int? startOffsetMs;
  final int? durationMs;

  const TranscriptCueRendererTranscriptCueRenderer({this.cue, this.startOffsetMs, this.durationMs});

  factory TranscriptCueRendererTranscriptCueRenderer.fromJson(Map<String, Object?> json) =>
      TranscriptCueRendererTranscriptCueRenderer(
        cue: _simpleTextOf(json['cue']),
        startOffsetMs: jint(json['startOffsetMs']),
        durationMs: jint(json['durationMs']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (cue != null) 'cue': cue!.toJson(),
        if (startOffsetMs != null) 'startOffsetMs': startOffsetMs,
        if (durationMs != null) 'durationMs': durationMs,
      };
}

class TranscriptSimpleText {
  final String simpleText;

  const TranscriptSimpleText({this.simpleText = ''});

  factory TranscriptSimpleText.fromJson(Map<String, Object?> json) =>
      TranscriptSimpleText(simpleText: jstr(json['simpleText']) ?? '');

  Map<String, Object?> toJson() => {'simpleText': simpleText};
}
