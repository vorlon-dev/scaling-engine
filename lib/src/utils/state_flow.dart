/// Kotlin `StateFlow`/`MutableStateFlow` equivalent, used by the InnerTube
/// session stream.
library;

import 'dart:async';

class StateFlow<T> {
  T _value;
  final _controller = StreamController<T>.broadcast();

  StateFlow(T initialValue) : _value = initialValue;

  T get value => _value;

  set value(T next) {
    _value = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  Stream<T> get stream => _controller.stream;

  void close() => _controller.close();
}
