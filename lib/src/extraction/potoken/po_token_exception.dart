/// Port of `extraction/potoken/PoTokenException.kt`.
library;

/// Controlled failure while parsing or preparing a page-bound PO token
/// request.
class PoTokenException extends StateError {
  PoTokenException(String message) : super(message);
}
