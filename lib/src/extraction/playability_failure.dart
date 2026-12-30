/// Port of `extraction/PlayabilityFailure.kt`.
library;

import 'extraction_models.dart';
import '../models/response/player_response.dart' as models;
import 'strategy/client_health_tracker.dart' show ClientFailureKind;

// data class
class PlayabilityFailure {
  final String? status;
  final String? reason;
  final int? desktopLegacyAgeGateReason;
  final ClientFailureKind category;

  PlayabilityFailure(
    this.status,
    this.reason, [
    this.desktopLegacyAgeGateReason,
  ]) : category = classifyPlayabilityFailure(status, desktopLegacyAgeGateReason);
}

/// Port of `PlayerResponse.PlayabilityStatus.toFailure()`.
PlayabilityFailure toFailure(models.PlayabilityStatus it) =>
    PlayabilityFailure(it.status, it.reason, it.desktopLegacyAgeGateReason);

bool isConfirmedAgeGate(
  String? status,
  int? desktopLegacyAgeGateReason,
) =>
    status == 'AGE_CHECK_REQUIRED' || status == 'AGE_VERIFICATION_REQUIRED' ||
    (status == 'LOGIN_REQUIRED' && (desktopLegacyAgeGateReason ?? 0) > 0);

/// Port of `PlayabilityFailure.terminalReason()`.
StreamResolveExceptionReason? terminalReason(PlayabilityFailure it) {
  if (it.status == 'ERROR') return StreamResolveExceptionReason.UNAVAILABLE;
  if (_isAgeRestricted(it)) return StreamResolveExceptionReason.AGE_RESTRICTED;
  return null;
}

// data class
class PlayerResponseBatch {
  final List<ClientResult> playableResponses;
  final List<PlayabilityFailure> failures;
  final List<Object> requestFailures;
  final List<StreamAttemptDiagnostic> attempts;
  final bool onlyAccountGateFailures;
  final bool onlyUnavailableFailures;
  final bool onlyBootstrapIndependentFailures;

  const PlayerResponseBatch({
    required this.playableResponses,
    required this.failures,
    required this.requestFailures,
    required this.attempts,
    this.onlyAccountGateFailures = false,
    this.onlyUnavailableFailures = false,
    this.onlyBootstrapIndependentFailures = false,
  });
}

/// Port of `String?.isAccountGateStatus()`.
bool isAccountGateStatus(String? status) =>
    status == 'LOGIN_REQUIRED' || status == 'AGE_CHECK_REQUIRED' ||
    status == 'AGE_VERIFICATION_REQUIRED' ||
    status == 'CONTENT_CHECK_REQUIRED';

StreamResolveExceptionReason? classifyPlayabilityFailures(
    List<PlayabilityFailure> failures) {
  if (failures.any(_isAgeRestricted)) {
    return StreamResolveExceptionReason.AGE_RESTRICTED;
  }
  if (failures.any(_isUnavailable)) {
    return StreamResolveExceptionReason.UNAVAILABLE;
  }
  return null;
}

bool _isAgeRestricted(PlayabilityFailure it) {
  final normalizedStatus = (it.status ?? '').toUpperCase();
  final normalizedReason = (it.reason ?? '').toLowerCase();
  return isConfirmedAgeGate(normalizedStatus, it.desktopLegacyAgeGateReason) ||
      normalizedStatus == 'CONTENT_CHECK_REQUIRED' ||
      const [
        'confirm your age',
        'age-restricted',
        'age restricted',
        'age verification'
      ].any(normalizedReason.contains);
}

ClientFailureKind classifyPlayabilityFailure(
  String? status,
  int? desktopLegacyAgeGateReason,
) {
  final normalizedStatus = (status ?? '').toUpperCase();
  if (isConfirmedAgeGate(normalizedStatus, desktopLegacyAgeGateReason) ||
      normalizedStatus == 'CONTENT_CHECK_REQUIRED') {
    return ClientFailureKind.PLAYABILITY;
  }
  if (const ['UNPLAYABLE', 'VIDEO_UNAVAILABLE', 'LIVE_STREAM_OFFLINE']
      .contains(normalizedStatus)) {
    return ClientFailureKind.PLAYABILITY;
  }
  if (normalizedStatus == 'LOGIN_REQUIRED') {
    return ClientFailureKind.TOKEN;
  }
  return ClientFailureKind.PLAYABILITY;
}

bool _isUnavailable(PlayabilityFailure it) {
  final normalizedStatus = (it.status ?? '').toUpperCase();
  final normalizedReason = (it.reason ?? '').toLowerCase();
  return const ['ERROR', 'UNPLAYABLE', 'VIDEO_UNAVAILABLE', 'LIVE_STREAM_OFFLINE']
          .contains(normalizedStatus) ||
      const [
        'video unavailable',
        'not available',
        'private video',
        'has been removed'
      ].any(normalizedReason.contains);
}
