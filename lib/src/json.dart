/// Zoozy — Dart port of InnerTubeX.
///
/// JSON traversal helpers, ported from `youtube/JsonPath.kt` plus the safe
/// scalar coercions used by the kotlinx-serialization code in the original.
///
/// All helpers accept `Object?` (decoded `dart:convert` JSON values:
/// `Map<String, Object?>`, `List`, `String`, `num`, `bool`, `null`) so they
/// compose with plain `dynamic` decoded bodies.
library;

// ---------------------------------------------------------------------------
// Safe scalar coercions (replacements for kotlinx JsonPrimitive accessors)
// ---------------------------------------------------------------------------

/// `String?` view of a JSON value. Numbers are stringified like Kotlin's
/// `JsonPrimitive.content`, so `string(node, ['width'])` behaves like the
/// original `node.string("width")?.toIntOrNull()` idiom.
String? jstr(Object? v) {
  if (v == null) return null;
  if (v is String) return v;
  if (v is num) return v.toString();
  if (v is bool) return v.toString();
  return null;
}

/// `int?` view of a JSON value (accepts int, or a numeric string).
int? jint(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

/// `double?` view of a JSON value.
double? jdouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

/// `bool?` view of a JSON value, strict like `toBooleanStrictOrNull`.
bool? jbool(Object? v) {
  if (v is bool) return v;
  if (v is String) {
    if (v == 'true') return true;
    if (v == 'false') return false;
  }
  return null;
}

/// `List?` view of a JSON value.
List<Object?>? jlist(Object? v) => v is List ? v.cast<Object?>() : null;

/// `Map<String, Object?>` view of a JSON object.
Map<String, Object?>? jmap(Object? v) =>
    v is Map ? v.cast<String, Object?>() : null;

/// `num?` view of a JSON value.
num? jnum(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);

// ---------------------------------------------------------------------------
// JsonPath.kt port
// ---------------------------------------------------------------------------

/// Follows object keys and array indices, returning null as soon as a step
/// is missing. Port of `JsonElement?.at(vararg path: Any)`.
Object? at(Object? node, List<Object> path) {
  var current = node;
  for (final step in path) {
    if (step is String) {
      final map = jmap(current);
      current = map?[step];
    } else if (step is int) {
      final list = jlist(current);
      current = (step >= 0 && step < (list?.length ?? 0)) ? list![step] : null;
    } else {
      throw ArgumentError('Unsupported path step');
    }
    if (current == null) return null;
  }
  return current;
}

/// Port of `JsonElement?.string(vararg path: Any)`.
String? string(Object? node, [List<Object> path = const []]) =>
    jstr(at(node, path));

/// Port of `JsonElement?.bool(vararg path: Any)`.
bool? boolean(Object? node, [List<Object> path = const []]) =>
    jbool(at(node, path));

/// Port of `JsonElement?.array(vararg path: Any)` — empty when absent.
List<Object?> array(Object? node, [List<Object> path = const []]) =>
    jlist(at(node, path)) ?? const [];

/// Integer convenience mirroring the Kotlin `string(...)?.toIntOrNull()` idiom.
int? integer(Object? node, [List<Object> path = const []]) =>
    jint(at(node, path));

/// Double convenience mirroring the Kotlin `string(...)?.toDoubleOrNull()` idiom.
double? floating(Object? node, [List<Object> path = const []]) =>
    jdouble(at(node, path));

/// Text in any of YouTube's three encodings: view-model `content`,
/// `simpleText`, or `runs`. Port of `JsonElement?.text(vararg path: Any)`.
String? text(Object? node, [List<Object> path = const []]) {
  final value = at(node, path);
  if (value == null) return null;
  final direct = jstr(value);
  if (value is! Map && value is! List) return direct;
  if (value is Map) {
    final content = jstr(value['content']);
    if (content != null) return content;
    final simple = jstr(value['simpleText']);
    if (simple != null) return simple;
    final runs = jlist(value['runs']);
    if (runs != null && runs.isNotEmpty) {
      final buffer = StringBuffer();
      for (final run in runs) {
        buffer.write(jstr(run is Map ? run['text'] : null) ?? '');
      }
      return buffer.toString();
    }
  }
  return null;
}

/// Visits every object depth first. `visit` returns false to skip an object's
/// children. Port of `JsonElement?.walk(visit)`.
void walk(Object? node, bool Function(String key, Object? value) visit) {
  final map = jmap(node);
  if (map != null) {
    for (final entry in map.entries) {
      if (visit(entry.key, entry.value)) walk(entry.value, visit);
    }
    return;
  }
  final list = jlist(node);
  if (list != null) {
    for (final value in list) {
      walk(value, visit);
    }
  }
}

/// Every object stored under `key`, in document order.
List<Object?> findAll(Object? node, String key) {
  final result = <Object?>[];
  walk(node, (name, value) {
    if (name == key) result.add(value);
    return name != key;
  });
  return result;
}

/// Depth-first search for the first object stored under `key`.
Object? find(Object? node, String key) {
  final map = jmap(node);
  if (map != null) {
    final direct = map[key];
    if (direct != null && map.containsKey(key)) return direct;
    for (final value in map.values) {
      final found = find(value, key);
      if (found != null) return found;
    }
    return null;
  }
  final list = jlist(node);
  if (list != null) {
    for (final value in list) {
      final found = find(value, key);
      if (found != null) return found;
    }
  }
  return null;
}

/// The largest thumbnail URL at `path`. Port of `largestImage`.
String? largestImage(Object? node, [List<Object> path = const []]) {
  final thumbs = array(node, path);
  String? bestUrl;
  var bestWidth = -1;
  for (final thumb in thumbs) {
    final width = jint(thumb is Map ? thumb['width'] : null) ?? 0;
    if (width > bestWidth) {
      bestWidth = width;
      bestUrl = string(thumb, ['url']);
    }
  }
  return bestUrl == null ? null : absoluteUrl(bestUrl);
}

/// Protocol-relative to absolute URL.
String absoluteUrl(String url) =>
    url.startsWith('//') ? 'https:$url' : url;

/// "1:02:03" to seconds, or null for labels such as LIVE.
int? parseClock(String? value) {
  final parts = value?.trim().split(':');
  if (parts == null) return null;
  if (parts.length < 2 || parts.length > 3) return null;
  var total = 0;
  for (final part in parts) {
    final seconds = int.tryParse(part);
    if (seconds == null) return null;
    total = total * 60 + seconds;
  }
  return total;
}
