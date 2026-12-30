/// Port of `extraction/potoken/PageBoundTokenProvider.kt`.
library;

import 'dart:async';

import '../../errors.dart';
import '../../http.dart';
import '../../logger.dart';
import '../../utils/concurrency.dart';
import '../token_provider.dart';
import '../strategy/playback_client_manifest.dart';
import 'page_bound_po_token_javascript_runtime.dart';
import 'page_bound_po_token_minter.dart';
import 'po_token_mint_cache.dart';

const String _pageBoundTokenProviderTag = 'PageBoundTokenProvider';

/// Mints PO tokens in a browser page the host keeps alive, such as a
/// hidden WKWebView. On Android use `WebViewTokenProvider`, which brings
/// its own WebView.
///
/// [userAgent] must be the one of the engine behind [runtime]. The caller
/// keeps ownership of [httpClient].
class PageBoundTokenProvider extends TokenProvider {
  final PageBoundPoTokenJavaScriptRuntime runtime;
  final ZoozyHttpClient httpClient;
  final String userAgent;
  final InnerTubeLogger logger;

  PageBoundTokenProvider(
    this.runtime,
    this.httpClient,
    this.userAgent, {
    InnerTubeLogger? logger,
  }) : logger = logger ?? innerTubeLoggerNone {
    _cache = PoTokenMintCache(
      scope: _scope,
      logger: this.logger,
      mint: _mint,
      reset: _reset,
    );
  }

  final TaskScope _scope = TaskScope();
  late final PoTokenMintCache _cache;

  PageBoundPoTokenMinter? _minter;
  String? _playerRequestToken;

  Future<MintedPoToken> _mint(Request request) async {
    final visitorData = request.identity.visitorData;
    var active = _minter;
    if (active == null || active.isExpired) {
      active = await _createMinter(request);
    }
    String playerToken;
    if (_playerRequestToken != null) {
      playerToken = _playerRequestToken!;
    } else {
      final token = await active.generate(visitorData);
      _playerRequestToken = token;
      playerToken = token;
    }
    return MintedPoToken(
      PoTokenResult(
        playerToken,
        await active.generate(request.videoId),
        visitorData,
      ),
      active.expiresAtMs,
    );
  }

  Future<void> _reset() async {
    _minter = null;
    _playerRequestToken = null;
    await _resetRuntime();
  }

  /// A page that cannot be reset is reported by the next mint, which needs
  /// it.
  Future<void> _resetRuntime() async {
    if (!runtime.available) return;
    try {
      await runtime.reset();
    } on ZoozyCancellationException {
      rethrow;
    } catch (error) {
      logW(
        logger,
        _pageBoundTokenProviderTag,
        'Page-bound runtime reset failed (${error.runtimeType})',
      );
    }
  }

  Future<PageBoundPoTokenMinter> _createMinter(Request request) async {
    _minter = null;
    _playerRequestToken = null;
    final created = await PageBoundPoTokenMinter.create(
      httpClient: httpClient,
      runtime: runtime,
      visitorData: request.identity.visitorData,
      cookie: request.identity.cookie,
      videoId: request.videoId,
      userAgent: userAgent,
    ).timeout(attestationTimeout);
    _minter = created;
    return created;
  }

  @override
  TokenProviderCapabilities get capabilities => TokenProviderCapabilities(
        providers: runtime.available
            ? const {PoTokenProviderKind.WEBPAGE_ATTESTATION}
            : const {},
        usesWebView: runtime.available,
      );

  @override
  bool supportsPoTokenKinds(Set<PoTokenProviderKind> kinds) =>
      kinds.contains(PoTokenProviderKind.WEBPAGE_ATTESTATION) &&
      runtime.potentiallyAvailable;

  @override
  PoTokenResult? peekCachedPoToken(
    String videoId,
    String visitorData, [
    String? cookie,
  ]) =>
      _cache.peek(_request(videoId, visitorData, cookie));

  @override
  Future<PoTokenResult?> getPoToken(
    String videoId,
    String visitorData, [
    String? cookie,
  ]) =>
      _cache.get(_request(videoId, visitorData, cookie));

  @override
  Future<void> invalidateAttestation() => _cache.invalidate();

  @override
  Future<void> close() => _cache.invalidate();

  Request _request(String videoId, String visitorData, String? cookie) =>
      Request(videoId, Identity(visitorData, cookie));

  static const Duration attestationTimeout = Duration(seconds: 30);
}
