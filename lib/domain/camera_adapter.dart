/// The shared CameraAdapter contract (BRD §7 "Shared camera contract").
///
/// Implementations: mock adapters (P0/tests), webcam (P1), Canon EDSDK (P2).
/// Implementations must:
///  - never block the platform thread they are called on with SDK callbacks;
///  - throw [CameraOperationException] with a classified kind;
///  - release every native resource in [disconnect]/[dispose] on all paths
///    (NFR-03).
library;

import 'dart:async';

import 'camera_models.dart';

abstract class CameraAdapter {
  /// Which vendor family this adapter belongs to (FR-01 tab).
  CameraKind get kind;

  /// Human-readable adapter name for diagnostics ("mock-webcam", "EDSDK-FFI").
  String get adapterName;

  /// Whether this device path can deliver UI preview (drives FR-04 UI gating).
  bool get supportsPreviewWidget => false;

  /// FR-02: enumerate currently visible compatible devices.
  Future<List<CameraDevice>> enumerate();

  /// FR-03: open the device/session. Must be idempotent-safe: throwing on
  /// second call is acceptable but the manager guarantees serialization.
  Future<void> connect(String deviceId);

  /// FR-03: close session and release resources. Always safe to call.
  Future<void> disconnect();

  /// FR-04: begin delivering preview frames on [previewStream].
  Future<void> startPreview();

  /// FR-04: stop delivering frames.
  Future<void> stopPreview();

  /// Bounded, latest-value preview stream. Adapters may drop stale frames.
  Stream<PreviewFrame> get previewStream;

  /// FR-05/06/07: trigger a still capture and return the normalized result.
  Future<CapturedPhoto> capture();

  /// FR-12: asynchronous device events observed natively (removal, SDK busy).
  Stream<CameraEvent> get events;

  /// Deterministic teardown on app shutdown (NFR-03).
  Future<void> dispose();
}
