/// Centralized error taxonomy + user-readable mapping (FR-11, NFR-06).
///
/// Adapters MUST throw [CameraOperationException] (or let the manager wrap
/// unknown errors); the UI only ever shows [userMessage].
library;

import 'dart:async';

import 'camera_models.dart';

enum CameraFailureKind {
  /// No device found for the selected adapter.
  noDevice,

  /// Connect/open session failed.
  connectionFailed,

  /// Device was removed mid-operation (unplug). FR-12.
  deviceRemoved,

  /// Capture command failed on the device/SDK side.
  captureFailed,

  /// An operation exceeded its deadline. Safe to retry.
  timeout,

  /// Operation invalid for the current state (guarded by the state machine).
  illegalState,

  /// Vendor SDK/binary missing (e.g. Canon EDSDK or bridge DLL not installed).
  dependencyMissing,

  /// Saving/metadata failure after a successful capture.
  storageFailed,

  /// Anything not yet classified.
  unknown,
}

class CameraOperationException implements Exception {
  CameraOperationException(
    this.kind,
    this.detail, {
    this.retryable = true,
    CameraKind? scope,
  }) : scope = scope ?? CameraKind.webcam;

  final CameraFailureKind kind;
  final String detail;
  final bool retryable;
  final CameraKind scope;

  /// FR-11: short, operator-facing text.
  String get userMessage => switch (kind) {
        CameraFailureKind.noDevice =>
          'No compatible camera found. Check the cable and power, then retry.',
        CameraFailureKind.connectionFailed =>
          'Could not connect to the camera. Make sure it is unlocked and try again.',
        CameraFailureKind.deviceRemoved =>
          'The camera was disconnected. Reconnect it and retry.',
        CameraFailureKind.captureFailed =>
          'The camera failed to take the photo. You can retry.',
        CameraFailureKind.timeout =>
          'The camera took too long to respond. You can retry.',
        CameraFailureKind.illegalState =>
          'That action is not available right now. Wait for the current operation to finish.',
        CameraFailureKind.dependencyMissing =>
          'Canon SDK support is not installed on this computer. '
              'See the setup guide in docs/CANON_SETUP.md.',
        CameraFailureKind.storageFailed =>
          'The photo could not be saved. Check the save folder permissions.',
        CameraFailureKind.unknown =>
          'Unexpected camera error: $detail',
      };

  @override
  String toString() => 'CameraOperationException(${kind.name}): $detail';
}

/// Normalize any thrown object into a typed [CameraOperationException] so the
/// state machine only ever reacts to classified failures.
CameraOperationException normalizeCameraError(
  Object error,
  CameraKind scope,
) {
  if (error is CameraOperationException) return error;
  final text = error.toString();
  // Common OS-level hints, mapped conservatively.
  if (error is TimeoutException) {
    return CameraOperationException(
      CameraFailureKind.timeout,
      text,
      scope: scope,
    );
  }
  final lower = text.toLowerCase();
  if (lower.contains('device') &&
      (lower.contains('removed') || lower.contains('not found'))) {
    return CameraOperationException(
      CameraFailureKind.deviceRemoved,
      text,
      scope: scope,
    );
  }
  return CameraOperationException(
    CameraFailureKind.unknown,
    text,
    scope: scope,
  );
}
