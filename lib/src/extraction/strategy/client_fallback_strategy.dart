/// Port of `extraction/strategy/ClientFallbackStrategy.kt`.
library;

import '../../extraction_models.dart';
import '../../models/youtube_client.dart';
import 'playback_client_catalog.dart';
import 'playback_client_manifest.dart';

enum PlaybackTransportPreference {
  AUTO,
  DIRECT,
  SABR,
  HLS,
}

// data class
class ClientSelectionRequest {
  final ContentHints hints;
  final bool authenticated;
  final bool premium;
  final Set<PoTokenProviderKind> availablePoTokenProviders;
  final bool javaScriptRuntimeAvailable;
  final bool webViewAvailable;
  final bool fastPathOnly;
  final PlaybackTransportPreference transportPreference;
  final Set<String> excludedClients;

  const ClientSelectionRequest({
    required this.hints,
    required this.authenticated,
    this.premium = false,
    this.availablePoTokenProviders = const {},
    this.javaScriptRuntimeAvailable = true,
    this.webViewAvailable = false,
    this.fastPathOnly = false,
    this.transportPreference = PlaybackTransportPreference.AUTO,
    this.excludedClients = const {},
  });
}

// data class
class SelectedClient {
  final YouTubeClient client;
  final PlaybackClientManifest? manifest;
  final int score;
  final List<String> reasons;

  const SelectedClient({
    required this.client,
    this.manifest,
    this.score = 0,
    this.reasons = const [],
  });

  SelectedClient copy({
    YouTubeClient? client,
    PlaybackClientManifest? manifest,
    int? score,
    List<String>? reasons,
  }) =>
      SelectedClient(
        client: client ?? this.client,
        manifest: manifest ?? this.manifest,
        score: score ?? this.score,
        reasons: reasons ?? this.reasons,
      );
}

// data class
class RejectedClient {
  final PlaybackClientManifest manifest;
  final List<String> reasons;

  const RejectedClient(this.manifest, this.reasons);
}

// data class
class ClientSelectionResult {
  final List<SelectedClient> candidates;
  final List<RejectedClient> rejected;

  const ClientSelectionResult({
    required this.candidates,
    this.rejected = const [],
  });
}

abstract class ClientFallbackStrategy {
  List<YouTubeClient> resolveClients(ContentHints hints);

  ClientSelectionResult selectClients(ClientSelectionRequest request) =>
      ClientSelectionResult(
        candidates: resolveClients(request.hints)
            .map((client) => SelectedClient(
                  client: client,
                  manifest: PlaybackClientCatalog.findManifest(client),
                ))
            .toList(),
      );
}
