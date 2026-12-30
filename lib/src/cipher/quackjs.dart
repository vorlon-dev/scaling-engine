/// Dart seam for the external `meow.nyx.quackjs` library
/// (`com.github.MetrolistGroup.quackjs:quackjs`), which the Kotlin build
/// consumes as a binary dependency for player signature/n deobfuscation.
///
/// The Kotlin implementation is pure common Kotlin — despite the name it
/// uses no QuickJS, JNI or WebView — and is not part of this workspace, so
/// the Dart port keeps only the API surface:
/// [PlayerHints], [PlayerProgram] and [UnsupportedPlayerException].
/// Compilation and transforms are synchronous in the Kotlin library;
/// programs support concurrent calls; unsupported players fail closed,
/// never returning an encrypted URL as if deciphering succeeded.
///
/// The compile step is the injection point: install [quackJsEngine] with
/// an implementation (for example one that runs a JavaScript solver in a
/// separate isolate so an engine crash cannot take down playback). With
/// no engine installed, [PlayerProgram.compile] fails closed with
/// [UnsupportedPlayerException] — cipher operations then report the
/// player as unsupported, exactly like a build without the QuackJS
/// runtime.
library;

/// Faraday landmarks for one player build: the signature expression, the
/// n class name and the signature timestamp.
///
/// // data class
class PlayerHints {
  /// The signature expression, e.g. `Gl(17,1452,INPUT)`.
  final String signatureExpression;

  /// The name of the n transform class, e.g. `Fl`.
  final String nClass;

  /// The player's signature timestamp (`sts`).
  final int signatureTimestamp;

  const PlayerHints(this.signatureExpression, this.nClass, this.signatureTimestamp);

  @override
  bool operator ==(Object other) =>
      other is PlayerHints &&
      other.signatureExpression == signatureExpression &&
      other.nClass == nClass &&
      other.signatureTimestamp == signatureTimestamp;

  @override
  int get hashCode => Object.hash(signatureExpression, nClass, signatureTimestamp);

  @override
  String toString() =>
      'PlayerHints(signatureExpression=$signatureExpression, nClass=$nClass, '
      'signatureTimestamp=$signatureTimestamp)';
}

/// Thrown on unsupported source, operations and exhausted budgets; the
/// library fails closed, never returning an encrypted URL as if
/// deciphering succeeded.
class UnsupportedPlayerException implements Exception {
  final String? message;

  const UnsupportedPlayerException([this.message]);

  @override
  String toString() =>
      message == null ? 'UnsupportedPlayerException' : 'UnsupportedPlayerException: $message';
}

/// A compiled player program: deciphers signatures and transforms n
/// challenges for one player build.
///
/// Hosts construct programs inside an installed [quackJsEngine]; the two
/// function fields mirror the Kotlin instance methods
/// `decipherSignature(encryptedSignature)` and `transformN(nChallenge)`.
class PlayerProgram {
  /// Deciphers an encrypted signature.
  final String Function(String encryptedSignature) decipherSignature;

  /// Transforms an n challenge.
  final String Function(String nChallenge) transformN;

  const PlayerProgram({
    required this.decipherSignature,
    required this.transformN,
  });

  /// Compiles player JS, guided by optional [hints].
  ///
  /// `PlayerProgram.compile(playerJs)` (null hints) discovers unambiguous
  /// landmarks without hints. Throws [UnsupportedPlayerException] for an
  /// unsupported source.
  static PlayerProgram compile(String playerJs, [PlayerHints? hints]) {
    final engine = quackJsEngine;
    if (engine == null) {
      throw const UnsupportedPlayerException(
        'QuackJS runtime is Kotlin/Native-only: no cipher engine is installed',
      );
    }
    return engine(playerJs, hints);
  }
}

/// Compiles [playerJs] — optionally guided by [hints] — into a
/// [PlayerProgram], throwing [UnsupportedPlayerException] for sources the
/// engine cannot handle.
typedef QuackJsEngine = PlayerProgram Function(String playerJs, PlayerHints? hints);

/// The installed cipher engine; null until a host installs one.
///
/// The Kotlin build links the QuackJS library directly for this. The Dart
/// core keeps only the seam, so hosts provide the implementation — for
/// example one that runs the JavaScript solver in a separate isolate.
QuackJsEngine? quackJsEngine;
