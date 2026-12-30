/// Port of `models/response/GetQueueResponse.kt`.
library;

import '../../json.dart';

/// data class
class GetQueueResponse {
  final List<GetQueueResponseQueueData>? queueDatas;

  const GetQueueResponse({this.queueDatas});

  factory GetQueueResponse.fromJson(Map<String, Object?> json) =>
      GetQueueResponse(
        queueDatas: _queueDatasOf(json['queueDatas']),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (queueDatas != null)
          'queueDatas': queueDatas!.map((q) => q.toJson()).toList(),
      };

  /// data class
}

List<GetQueueResponse.QueueDataQueueData> _queueDatasOf(Object? value) {
  final list = jlist(value) ?? const [];
  return list
      .map((e) => jmap(e))
      .whereType<Map<String, Object?>>()
      .map(GetQueueResponse.QueueDataQueueData.fromJson)
      .toList();
}
class GetQueueResponseQueueData {
  final Map<String, Object?>? content;

  const GetQueueResponseQueueData({this.content});

  factory GetQueueResponseQueueData.fromJson(Map<String, Object?> json) =>
      GetQueueResponseQueueData(content: jmap(json['content']));

  Map<String, Object?> toJson() => <String, Object?>{
        if (content != null) 'content': content,
      };
}
