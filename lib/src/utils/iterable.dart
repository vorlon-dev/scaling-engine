/// Iterable and string helpers standing in for Kotlin's stdlib extensions.
library;

extension ZoozyIterable<T> on Iterable<T> {
  /// `firstOrNull { }`.
  T? firstWhereOrNull(bool Function(T element) test) {
    for (final element in this) {
      if (test(element)) return element;
    }
    return null;
  }

  /// `singleOrNull`.
  T? get singleOrNull => length == 1 ? first : null;

  /// Kotlin `maxByOrNull { }` — the element whose numeric selector is
  /// largest (`selector` maps null-ish to a default in the caller).
  T? maxByOrNull(num Function(T element) selector) {
    T? best;
    num? bestKey;
    for (final element in this) {
      final key = selector(element);
      if (bestKey == null || key > bestKey) {
        bestKey = key;
        best = element;
      }
    }
    return best;
  }

  /// Kotlin `minByOrNull { }` — the element whose numeric selector is
  /// smallest.
  T? minByOrNull(num Function(T element) selector) {
    T? best;
    num? bestKey;
    for (final element in this) {
      final key = selector(element);
      if (bestKey == null || key < bestKey) {
        bestKey = key;
        best = element;
      }
    }
    return best;
  }
}

extension ZoozyList<T> on List<T> {
  /// `getOrNull(index)`.
  T? getOrNull(int index) =>
      index >= 0 && index < length ? this[index] : null;

  /// Kotlin `distinctBy { }`.
  List<T> distinctBy<Object>(Object Function(T element) selector) {
    final seen = <Object>{};
    final result = <T>[];
    for (final element in this) {
      if (seen.add(selector(element))) result.add(element);
    }
    return result;
  }
}

extension ZoozyString on String {
  /// Kotlin `substringAfter(delimiter)` — everything after the first
  /// delimiter, or the whole string when missing.
  String substringAfter(String delimiter) {
    final index = indexOf(delimiter);
    return index == -1 ? this : substring(index + delimiter.length);
  }

  /// Kotlin `substringBefore(delimiter)`.
  String substringBefore(String delimiter) {
    final index = indexOf(delimiter);
    return index == -1 ? this : substring(0, index);
  }

  /// Kotlin `substringAfterLast(delimiter)`.
  String substringAfterLast(String delimiter) {
    final index = lastIndexOf(delimiter);
    return index == -1 ? this : substring(index + delimiter.length);
  }

  /// Kotlin `substringBeforeLast(delimiter)`.
  String substringBeforeLast(String delimiter) {
    final index = lastIndexOf(delimiter);
    return index == -1 ? this : substring(0, index);
  }

  /// Kotlin `removePrefix`.
  String removePrefix(String prefix) =>
      startsWith(prefix) ? substring(prefix.length) : this;

  /// Kotlin `removeSuffix`.
  String removeSuffix(String suffix) => endsWith(suffix)
      ? substring(0, length - suffix.length)
      : this;

  /// Kotlin `ifBlank { null }`.
  String? ifBlankOrNull() => trim().isEmpty ? null : this;
}
