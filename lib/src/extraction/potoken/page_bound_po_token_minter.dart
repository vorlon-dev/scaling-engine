/// Port of `extraction/potoken/PageBoundPoTokenMinter.kt`.
library;

import 'dart:async';
import 'dart:convert';

import '../../errors.dart';
import '../../http.dart';
import '../../json.dart';
import '../../logger.dart';
import '../../response_body.dart';
import '../../utils/concurrency.dart';
import '../../utils/mutex.dart';
import '../../utils/utils.dart';
import 'page_bound_po_token_javascript_runtime.dart';
import 'po_token_exception.dart';
import 'po_token_javascript.dart';

/// A BotGuard attestation that mints PO tokens for one visitor and cookie
/// until [expiresAtMs]. Most hosts want [PageBoundTokenProvider], which
/// creates, caches and renews minters.
class PageBoundPoTokenMinter {
  final PageBoundPoTokenJavaScriptRuntime _runtime;

  /// The wall-clock epoch millisecond at which the attestation expires.
  final int expiresAtMs;

  final int _pageGeneration;

  PageBoundPoTokenMinter._(this._runtime, this.expiresAtMs, this._pageGeneration);

  // Every call reads its result from the same place in the page.
  final Mutex _generateMutex = Mutex();

  /// True once the attestation ran out or its page reloaded.
  bool get isExpired =>
      epochMillis() >= expiresAtMs ||
      _runtime.pageGeneration != _pageGeneration;

  /// Mints a token bound to [identifier]: visitor data for player requests,
  /// a video ID for media requests.
  Future<String> generate(String identifier) =>
      _generateMutex.lock(() async {
        return u8ToBase64(
          await _runPromise(
            _runtime,
            resultName: '__innertubexToken',
            promise: 'obtainPoToken(${stringToU8(identifier)})',
            onValue: 'Array.from(value).join(",")',
          ),
        );
      });

  static const String REQUEST_KEY = 'O43z0dpjhgX20SCx4KAo';
  static const String GOOGLE_API_KEY = 'AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw';
  static const String CONSENT_COOKIE = 'SOCS=CAI';
  static const int EXPIRY_MARGIN_SECONDS = 600;
  static const int INTEGRITY_BODY_LIMIT_BYTES = 1 * 1024 * 1024;
  static const int WATCH_PAGE_BODY_LIMIT_BYTES = 4 * 1024 * 1024;
  static const int INTERPRETER_BODY_LIMIT_BYTES = 8 * 1024 * 1024;

  /// Runs BotGuard in [runtime]. [userAgent] must be the one of the engine
  /// behind [runtime]: YouTube rejects tokens from a WebKit view that
  /// claims to be Chrome. Requests go through [httpClient] without
  /// following redirects.
  ///
  /// The Kotlin original creates a derived `expectSuccess = false` /
  /// no-redirects Ktor client and closes it when done; the Dart port uses
  /// [ZoozyHttpClient.noRedirects], a view of the caller's client, so it is
  /// not closed here (the caller keeps ownership of [httpClient]).
  static Future<PageBoundPoTokenMinter> create({
    required ZoozyHttpClient httpClient,
    required PageBoundPoTokenJavaScriptRuntime runtime,
    required String visitorData,
    String? cookie,
    required String videoId,
    required String userAgent,
  }) async {
    if (!runtime.available) {
      throw PoTokenException('Page-bound JavaScript runtime is unavailable');
    }
    final directClient = httpClient.noRedirects();
    final page = await _limitedBody(
      directClient,
      ZoozyHttpRequest(
        method: 'GET',
        url: Uri.https('www.youtube.com', '/watch', {
          'v': videoId,
          'app': 'desktop',
        }),
        headers: {
          'User-Agent': userAgent,
          'Accept': 'text/html',
          'X-Goog-Visitor-Id': visitorData,
          'Cookie': [
            if (cookie != null) cookie,
            CONSENT_COOKIE,
          ].join('; '),
        },
      ),
      'watch page',
      WATCH_PAGE_BODY_LIMIT_BYTES,
    );
    final attestation = parseWebPageAttestationContext(page);
    final interpreterUrl = requireTrustedAttestationInterpreterUrl(
      parseAttestationInterpreterUrl(attestation.challenge),
    );
    final interpreter = await _limitedBody(
      directClient,
      ZoozyHttpRequest(
        method: 'GET',
        url: Uri.parse(interpreterUrl),
        headers: {'User-Agent': userAgent},
      ),
      'interpreter',
      INTERPRETER_BODY_LIMIT_BYTES,
    );
    final challengeData =
        parseAttestationChallengeData(attestation.challenge, interpreter);
    final botguardResponse = await _runPromise(
      runtime,
      resultName: '__innertubexSnapshot',
      setup: 'globalThis.yt = { config_: { EVENT_ID: '
          '${jsonEncode(attestation.eventId)} } };'
          'globalThis.window.yt = globalThis.yt;',
      promise: 'runBotGuard($challengeData)',
      onValue:
          '(globalThis.__innertubexSignalOutput = value.webPoSignalOutput, '
          'value.botguardResponse)',
    );
    final integrityBody = await _limitedBody(
      directClient,
      ZoozyHttpRequest(
        method: 'POST',
        url: Uri.parse('https://www.youtube.com/api/jnn/v1/GenerateIT'),
        headers: {
          'Content-Type': 'application/json+protobuf',
          'Accept': 'application/json',
          'User-Agent': userAgent,
          'x-goog-api-key': GOOGLE_API_KEY,
          'x-user-agent': 'grpc-web-javascript/0.1',
        },
        body: '["$REQUEST_KEY",${jsonEncode(botguardResponse)}]',
      ),
      'integrity',
      INTEGRITY_BODY_LIMIT_BYTES,
    );
    final integrity = parseIntegrityTokenData(integrityBody);
    await _runPromise(
      runtime,
      resultName: '__innertubexMinter',
      promise:
          'createPoTokenMinter(globalThis.__innertubexSignalOutput, '
          '${integrity.tokenJavaScript})',
      onValue: '"ready"',
    );
    final lifetime = integrity.lifetimeSeconds - EXPIRY_MARGIN_SECONDS;
    final lifetimeSeconds = lifetime >= 60 ? lifetime : 60;
    return PageBoundPoTokenMinter._(
      runtime,
      epochMillis() + lifetimeSeconds * 1000,
      runtime.pageGeneration,
    );
  }
}

/// Streams the body, since a plain call would hold all of it in memory
/// before the limit applies.
Future<String> _limitedBody(
  ZoozyHttpClient client,
  ZoozyHttpRequest request,
  String name,
  int maxBytes,
) async {
  final response = await client.openStream(request);
  if (response.statusCode < 200 || response.statusCode >= 300) {
    await response.channel.cancel(null);
    throw PoTokenException(
      'BotGuard $name request failed with HTTP ${response.statusCode}',
    );
  }
  final text = await bodyAsTextLimited(response, maxBytes);
  if (text.trim().isEmpty) {
    throw PoTokenException('BotGuard $name response is empty');
  }
  return text;
}

/// `private data class JavaScriptResult`.
class _JavaScriptResult {
  final String state;
  final String? value;

  const _JavaScriptResult(this.state, this.value);

  static _JavaScriptResult? fromJson(Map<String, Object?> json) =>
      _JavaScriptResult(
        jstr(json['state']) ?? '',
        jstr(json['value']),
      );
}

/// Starts [promise] and polls for its result, since WebViews cannot await
/// one. The result object is local to the script, so a cancelled call that
/// settles late cannot overwrite the result of a newer one.
Future<String> _runPromise(
  PageBoundPoTokenJavaScriptRuntime runtime, {
  required String resultName,
  required String promise,
  required String onValue,
  String setup = '',
}) async {
  await runtime.evaluate(
    promiseScript(
      resultName: resultName,
      promise: promise,
      onValue: onValue,
      setup: setup,
    ),
  );
  final result = await withTimeoutOrNull(
    const Duration(milliseconds: javascriptTimeoutMs),
    () async {
      while (true) {
        _JavaScriptResult? parsed;
        try {
          final evaluated = await runtime
              .evaluate('JSON.stringify(globalThis.$resultName || null)');
          final decoded = jsonDecode(evaluated);
          if (decoded is Map) {
            parsed = _JavaScriptResult.fromJson(decoded.cast<String, Object?>());
          }
        } on ZoozyCancellationException {
          rethrow;
        } on PoTokenException {
          rethrow;
        } catch (_) {
          parsed = null;
        }
        final state = parsed?.state;
        if (state == 'ready') return parsed?.value ?? '';
        if (state == 'error') {
          throw PoTokenException(parsed?.value ?? 'BotGuard JavaScript failed');
        }
        await Future<void>.delayed(
          const Duration(milliseconds: javascriptPollIntervalMs),
        );
      }
    },
  );
  if (result == null) {
    throw PoTokenException('BotGuard JavaScript timed out');
  }
  return result;
}

/// Port of the internal `promiseScript`.
String promiseScript({
  required String resultName,
  required String promise,
  required String onValue,
  String setup = '',
}) =>
    '(function() {\n'
    '    const result = { state: "running" };\n'
    '    globalThis.$resultName = result;\n'
    '    function fail(error) {\n'
    '        result.value = String(error);\n'
    '        result.state = "error";\n'
    '    }\n'
    '    try {\n'
    '        $setup\n'
    '        $promise.then(function(value) {\n'
    '            result.value = $onValue;\n'
    '            result.state = "ready";\n'
    '        }).catch(fail);\n'
    '    } catch (error) {\n'
    '        fail(error);\n'
    '    }\n'
    '    return "started";\n'
    '})();';

const int javascriptTimeoutMs = 17 * 1000;
const int javascriptPollIntervalMs = 25;
