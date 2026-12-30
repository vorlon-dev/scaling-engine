/// Port of `extraction/StreamingTokenSupplier.kt`.
library;

import 'dart:typed_data';

import '../errors.dart' show ZoozyIOException;
import '../innertube.dart' show InnerTube;
import '../sabr/sabr_bootstrap_factory.dart'
    show MAX_PO_TOKEN_BYTES, SabrProtocolException, decodeBase64Url;
import '../sabr/sabr_models.dart' show SabrBootstrap;
import '../utils/mutex.dart';
import 'strategy/playback_client_catalog.dart' show PlaybackClientCatalog;
import 'strategy/playback_client_manifest.dart' show PoTokenProviderKind;
import '../utils/iterable.dart' show substringBefore;
import 'token_provider.dart' show TokenProvider;

/// Returns the `tokenSupplier` for the SABR streams of [bootstrap], or null
/// when the session already has a token or [provider] cannot mint one its
/// client accepts.
///
/// YouTube serves about a minute of media before it demands a PO token.
/// Playback can therefore start at once and the token joins when it is ready.
/// Audio and video should share one supplier, so that they share one mint.
///
/// [profileId] is [ExtractedStream.profileId]. The supplier stops returning
/// tokens when the session of [innerTube] changes, because a token only counts
/// for the identity that requested the stream.
Future<Uint8List?> Function()? streamingTokenSupplier(
  SabrBootstrap bootstrap,
  String profileId,
  InnerTube innerTube,
  TokenProvider? provider,
) {
  if (bootstrap.poToken != null || provider == null) return null;
  final manifest =
      PlaybackClientCatalog.findManifest(profileId.substringBefore('__'));
  if (manifest == null) return null;
  // Native profiles that need no token declare no provider; page attestation
  // is still worth a try there.
  final kinds = manifest.poTokens.gvs.providers.isNotEmpty
      ? manifest.poTokens.gvs.providers
      : const {PoTokenProviderKind.WEBPAGE_ATTESTATION};
  if (!provider.supportsPoTokenKinds(kinds)) return null;
  final session = innerTube.sessionSnapshot();
  final mintMutex = Mutex();

  // Fetching the first visitor data changes the session without changing who
  // it belongs to.
  bool isCurrent() {
    final current = innerTube.sessionSnapshot();
    if (current.generation == session.generation) return true;
    final visitor = current.visitorData;
    if (visitor == null) return false;
    final sessionVisitorData = session.visitorData;
    if (sessionVisitorData != null && sessionVisitorData.trim().isNotEmpty) {
      return false;
    }
    return innerTube.sessionSnapshotWithVisitorData(session, visitor) != null;
  }

  return () {
    return mintMutex.lock(() async {
      if (!isCurrent() || !provider.supportsPoTokenKinds(kinds)) return null;
      final bootstrapVisitor = bootstrap.tokenVisitorData;
      final sessionVisitor = innerTube.sessionSnapshot().visitorData;
      String? visitor;
      if (bootstrapVisitor != null && bootstrapVisitor.trim().isNotEmpty) {
        visitor = bootstrapVisitor;
      } else if (sessionVisitor != null && sessionVisitor.trim().isNotEmpty) {
        visitor = sessionVisitor;
      } else {
        visitor = await innerTube.fetchFreshVisitorData(session);
      }
      if (visitor == null) return null;
      if (!isCurrent()) return null;
      final cookie =
          manifest.request.cookies ? session.cookie : null;
      final result = await provider.getPoTokenForKinds(
        bootstrap.videoId,
        visitor,
        cookie,
        kinds,
      );
      if (!isCurrent() ||
          result == null ||
          result.visitorData != visitor ||
          result.streamingDataToken.trim().isEmpty) {
        return null;
      }
      try {
        final decoded = decodeBase64Url(
          result.streamingDataToken,
          fieldName: 'poToken',
          maxDecodedBytes: MAX_PO_TOKEN_BYTES,
        );
        return decoded.isEmpty ? null : decoded;
      } on SabrProtocolException {
        return null;
      }
    });
  };
}
