/// Shared test doubles (superpowers: deterministic, no wall-clock waits).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:photo_booth/domain/camera_adapter.dart';
import 'package:photo_booth/domain/camera_models.dart';
import 'package:photo_booth/pipeline/diagnostics.dart';

/// Silent diagnostics so tests don't pollute output but code paths run.
DiagnosticsLog quietDiagnostics() => DiagnosticsLog(sink: (_) {});

/// Adapter whose behavior is fully injected per-operation, used to prove
/// timeouts, serialization and error normalization in CameraManager.
class FakeCameraAdapter implements CameraAdapter {
  FakeCameraAdapter({
    this.kind = CameraKind.webcam,
    this.adapterName = 'fake',
    List<CameraDevice>? devices,
    this.enumerateImpl,
    this.connectImpl,
    this.captureImpl,
    this.startPreviewImpl,
    this.supportsPreviewWidget = false,
  }) : _devices = devices ??
            [
              CameraDevice(
                id: 'fake-1',
                name: 'Fake Camera',
                kind: kind,
                capabilities: const CameraCapabilities(
                  supportsPreview: true,
                  supportsCapture: true,
                  supportsFullResStills: true,
                ),
              )
            ];

  @override
  final CameraKind kind;

  @override
  final String adapterName;

  final List<CameraDevice> _devices;
  final Future<List<CameraDevice>> Function()? enumerateImpl;
  final Future<void> Function(String deviceId)? connectImpl;
  final Future<CapturedPhoto> Function()? captureImpl;
  final Future<void> Function()? startPreviewImpl;

  @override
  final bool supportsPreviewWidget;

  int connectCalls = 0;
  int disconnectCalls = 0;
  int captureCalls = 0;
  int disposeCalls = 0;

  final _previewController = StreamController<PreviewFrame>.broadcast();
  final _eventController = StreamController<CameraEvent>.broadcast();

  @override
  Future<List<CameraDevice>> enumerate() =>
      enumerateImpl?.call() ?? Future.value(List.of(_devices));

  @override
  Future<void> connect(String deviceId) async {
    connectCalls++;
    if (connectImpl != null) return connectImpl!(deviceId);
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  @override
  Future<void> startPreview() async {
    if (startPreviewImpl != null) return startPreviewImpl!();
  }

  @override
  Future<void> stopPreview() async {}

  @override
  Stream<PreviewFrame> get previewStream => _previewController.stream;

  /// Emit a preview frame (tests use this for bounded-preview assertions).
  void emitPreview(Uint8List bytes) =>
      _previewController.add(PreviewFrame(jpegBytes: bytes, timestamp: DateTime.now()));

  @override
  Future<CapturedPhoto> capture() async {
    captureCalls++;
    if (captureImpl != null) return captureImpl!();
    throw UnimplementedError('fake capture default');
  }

  @override
  Stream<CameraEvent> get events => _eventController.stream;

  void emitEvent(CameraEvent event) => _eventController.add(event);

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _previewController.close();
    await _eventController.close();
  }
}
