/// Port of `sabr/ProtoWire.kt` — protobuf wire format reader/writer.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'sabr_models.dart';

const int _MAX_PROTOBUF_FIELD_NUMBER = 536870911;
const int _FIRST_RESERVED_FIELD_NUMBER = 19000;
const int _LAST_RESERVED_FIELD_NUMBER = 19999;

bool _isValidProtobufFieldNumber(int field) =>
    field >= 1 &&
    field <= _MAX_PROTOBUF_FIELD_NUMBER &&
    !(field >= _FIRST_RESERVED_FIELD_NUMBER &&
        field <= _LAST_RESERVED_FIELD_NUMBER);

class ProtoWriter {
  ProtoWriter({int initialCapacity = 256})
      : _buffer = Uint8List(initialCapacity < 1 ? 1 : initialCapacity);

  Uint8List _buffer;
  int _size = 0;
  ProtoWriter? _childWriter;

  static const int WIRE_VARINT = 0;
  static const int WIRE_LENGTH_DELIMITED = 2;
  static const int WIRE_FIXED32 = 5;

  void reset() {
    _size = 0;
  }

  int get _byteCount => _size;
  Uint8List get _bytes => _buffer;

  ProtoWriter _child() {
    _childWriter ??= ProtoWriter();
    final child = _childWriter!;
    child.reset();
    return child;
  }

  void _messageBytes(int field, ProtoWriter value) {
    _tag(field, WIRE_LENGTH_DELIMITED);
    _varint(value._byteCount);
    _append(value._bytes, value._byteCount);
  }

  void int32(
    int field,
    int value,
  ) {
    _tag(field, WIRE_VARINT);
    _varint(value);
  }

  void int64(
    int field,
    int value,
  ) {
    _tag(field, WIRE_VARINT);
    _varint(value);
  }

  void bool_(int field, bool value) => int32(field, value ? 1 : 0);

  void float(
    int field,
    double value,
  ) {
    _tag(field, WIRE_FIXED32);
    _fixed32(_floatRawBits(value));
  }

  static int _floatRawBits(double value) {
    final byteData = ByteData(4)..setFloat32(0, value, Endian.little);
    return byteData.getUint32(0, Endian.little);
  }

  void string(int field, String value) => bytes(field, utf8.encode(value));

  void bytes(
    int field,
    Uint8List value,
  ) {
    _tag(field, WIRE_LENGTH_DELIMITED);
    _varint(value.length);
    _append(value);
  }

  void packedInt32(
    int field,
    Iterable<int> values,
  ) {
    final packed = _child();
    for (final value in values) {
      packed._varint(value);
    }
    _messageBytes(field, packed);
  }

  void packedInt32Emit(
    int field,
    void Function(void Function(int value) emit) emit,
  ) {
    final packed = _child();
    emit((value) => packed._varint(value));
    _messageBytes(field, packed);
  }

  void message(
    int field,
    void Function(ProtoWriter writer) block,
  ) {
    final child = _child();
    block(child);
    _messageBytes(field, child);
  }

  Uint8List toByteArray() => _buffer.sublist(0, _size);

  void _tag(
    int field,
    int wireType,
  ) {
    if (!_isValidProtobufFieldNumber(field)) {
      throw ArgumentError('Invalid protobuf field number $field');
    }
    _varint((field << 3) | wireType);
  }

  void _varint(int input) {
    var value = input;
    while (true) {
      if ((value & -0x80) == 0) {
        _appendByte(value & 0xff);
        return;
      }
      _appendByte(((value & 0x7f) | 0x80) & 0xff);
      value = value >>> 7;
    }
  }

  void _fixed32(int value) {
    _appendByte(value & 0xff);
    _appendByte((value >>> 8) & 0xff);
    _appendByte((value >>> 16) & 0xff);
    _appendByte((value >>> 24) & 0xff);
  }

  void _appendByte(int value) {
    _ensureCapacity(1);
    _buffer[_size++] = value;
  }

  void _append(Uint8List value, [int? count]) {
    final bytes = count ?? value.length;
    _ensureCapacity(bytes);
    _buffer.setRange(_size, _size + bytes, value);
    _size += bytes;
  }

  void _ensureCapacity(int extra) {
    final required = _size + extra;
    if (required <= _buffer.length) return;
    var capacity = _buffer.length;
    while (capacity < required) {
      capacity = capacity * 2 > required ? capacity * 2 : required;
    }
    final expanded = Uint8List(capacity);
    expanded.setRange(0, _size, _buffer);
    _buffer = expanded;
  }
}

class ProtoReader {
  ProtoReader(this.data, [int from = 0, int? limit])
      : _limit = limit ?? data.length {
    if (!(from >= 0 && from <= _limit && _limit <= data.length)) {
      throw ArgumentError('Invalid protobuf input range');
    }
    _position = from;
  }

  final Uint8List data;
  final int _limit;

  int _position = 0;

  int get position => _position;

  bool get hasRemaining => _position < _limit;

  ProtoTag tag() {
    final raw = varint();
    final field = raw >>> 3;
    if (!_isValidProtobufFieldNumber(field)) {
      throw SabrProtocolException('Invalid protobuf field number $field');
    }
    return ProtoTag(raw);
  }

  int varint() {
    var result = 0;
    var shift = 0;
    for (var i = 0; i < 10; i++) {
      if (_position >= _limit) {
        throw SabrProtocolException('Truncated protobuf varint');
      }
      final byte = data[_position++] & 0xff;
      if (shift == 63 && ((byte & 0x7f) > 1 || (byte & 0x80) != 0)) {
        throw SabrProtocolException('Protobuf varint overflows 64 bits');
      }
      result |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) return result;
      shift += 7;
    }
    throw SabrProtocolException('Protobuf varint is too long');
  }

  bool bool_() {
    final value = varint();
    if (value < 0) {
      throw SabrProtocolException('Invalid protobuf boolean $value');
    }
    return value != 0;
  }

  Uint8List bytes([int maxSize = 2147483647]) {
    final length = _readLength(maxSize);
    final end = _position + length;
    final result = data.sublist(_position, end);
    _position = end;
    return result;
  }

  ProtoReader slice([int maxSize = 2147483647]) {
    final length = _readLength(maxSize);
    final start = _position;
    final end = start + length;
    _position = end;
    return ProtoReader(data, start, end);
  }

  String string([int maxSize = 2147483647]) {
    final length = _readLength(maxSize);
    final end = _position + length;
    final result =
        utf8.decode(data.sublist(_position, end), allowMalformed: true);
    _position = end;
    return result;
  }

  String readRemainingUtf8() {
    final result =
        utf8.decode(data.sublist(_position, _limit), allowMalformed: true);
    _position = _limit;
    return result;
  }

  int _readLength(int maxSize) {
    final length = varint();
    if (length < 0 || length > 2147483647) {
      throw SabrProtocolException('Invalid protobuf length $length');
    }
    if (length > maxSize) {
      throw SabrProtocolException('Protobuf field exceeded $maxSize bytes');
    }
    final end = _position + length;
    if (end < _position || end > _limit) {
      throw SabrProtocolException('Truncated protobuf field');
    }
    return length;
  }

  void skip(ProtoTag tag) {
    switch (tag.wireType) {
      case 0:
        varint();
      case 1:
        _advance(8);
      case 2:
        _advanceLengthDelimited();
      case 5:
        _advance(4);
      default:
        throw SabrProtocolException(
            'Unsupported protobuf wire type ${tag.wireType}');
    }
  }

  void _advanceLengthDelimited() {
    final length = varint();
    if (length < 0 || length > 2147483647) {
      throw SabrProtocolException('Invalid protobuf length $length');
    }
    _advance(length);
  }

  void _advance(int count) {
    final end = _position + count;
    if (end < _position || end > _limit) {
      throw SabrProtocolException('Truncated protobuf field');
    }
    _position = end;
  }
}

/// @JvmInline value class — kept as a plain class in Dart.
class ProtoTag {
  final int raw;

  const ProtoTag(this.raw);

  int get field => raw >>> 3;

  int get wireType => raw & 7;
}
