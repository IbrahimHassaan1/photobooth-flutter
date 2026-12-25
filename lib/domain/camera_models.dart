/// Shared, normalized camera domain models (BRD §7 "Shared camera contract").
///
/// Nothing in this file may reference a vendor SDK or a Flutter widget —
/// both the Canon and webcam adapters speak these types (NFR-04, NFR-06).
library;

import 'dart:typed_data';

/// Where the app is with regard to a physical device.
enum ConnectionStatus { disconnected, connecting, connected, error }

/// Vendor family of an adapter. FR-01 lets the operator choose between these.
enum CameraKind { canonEos, webcam, magicLantern }

extension CameraKindLabel on CameraKind {
  String get label => switch (this) {
        CameraKind.canonEos => 'Canon EOS (60D)',
        CameraKind.webcam => 'USB Webcam',
        CameraKind.magicLantern => 'Canon 60D · Magic Lantern WiFi',
      };
}

/// A device discovered by an adapter. [id] is adapter-specific and opaque to
/// the rest of the app (EDSDK handle string, webcam device path, …).
class CameraDevice {
  const CameraDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.capabilities,
  });

  final String id;
  final String name;
  final CameraKind kind;
  final CameraCapabilities capabilities;

  @override
  String toString() => 'CameraDevice($id, $name, ${kind.name})';
}

/// What a device can actually do. Feature-gating per BRD §12: live view and
/// advanced control must be verified, never assumed.
class CameraCapabilities {
  const CameraCapabilities({
    required this.supportsPreview,
    required this.supportsCapture,
    this.supportsFullResStills = false,
  });

  final bool supportsPreview;
  final bool supportsCapture;

  /// True only when the device/API was confirmed to deliver full-resolution
  /// stills (BRD §12.2 — do not promise this blindly for webcams).
  final bool supportsFullResStills;

  static const none = CameraCapabilities(
    supportsPreview: false,
    supportsCapture: false,
  );
}

/// Normalized capture result. [format] and dimensions are recorded by the
/// pipeline for metadata (FR-10, AC-05).
class CapturedPhoto {
  const CapturedPhoto({
    required this.bytes,
    required this.format,
    required this.capturedAt,
    required this.width,
    required this.height,
    this.source = 'unknown',
  });

  final Uint8List bytes;
  final String format; // 'jpeg' | 'png' | 'cr2' ...
  final DateTime capturedAt;
  final int width;
  final int height;

  /// Diagnostic label, e.g. 'mock-webcam', 'EDSDK', 'camera_windows'.
  final String source;

  int get sizeBytes => bytes.length;
}

/// A preview frame delivered on the bounded preview stream (NFR-01).
/// Encoded as a standalone JPEG so any adapter can deliver it without
/// sharing textures with the UI layer.
class PreviewFrame {
  const PreviewFrame({required this.jpegBytes, required this.timestamp});

  final Uint8List jpegBytes;
  final DateTime timestamp;
}

/// Asynchronous events adapters emit about the device (e.g. unplug detected
/// natively). FR-12.
enum CameraEventKind { deviceRemoved, sessionClosed, busy, sdkError }

class CameraEvent {
  const CameraEvent(this.kind, [this.detail]);
  final CameraEventKind kind;
  final String? detail;
}
