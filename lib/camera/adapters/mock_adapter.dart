/// Mock camera adapters for P0 UI/workflow and automated tests (AC-02, AC-09).
///
/// They produce REAL decodable JPEG bytes (via package:image) so the photo
/// pipeline, metadata verification (AC-05) and strip rendering are exercised
/// end-to-end without hardware. Failure injection lets tests prove the
/// recoverable-error paths (FR-11/12, AC-06).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../domain/camera_adapter.dart';
import '../../domain/camera_errors.dart';
import '../../domain/camera_models.dart';

class MockCameraAdapter implements CameraAdapter {
  MockCameraAdapter({
    required this.kind,
    List<CameraDevice>? devices,
    this.adapterName = 'mock',
    this.connectFails = false,
    this.captureFails = false,
    this.enumerateFails = false,
    this.supportsPreview = true,
    this.latency = Duration.zero,
  }) : _devices = devices ??
            [
              CameraDevice(
                id: 'mock-$kind-1',
                name: 'Mock ${kind.label}',
                kind: kind,
                capabilities: CameraCapabilities(
                  supportsPreview: supportsPreview,
                  supportsCapture: true,
                  supportsFullResStills: kind == CameraKind.canonEos,
                ),
              )
            ];

  @override
  final CameraKind kind;

  @override
  final String adapterName;

  final List<CameraDevice> _devices;
  final bool connectFails;
  final bool captureFails;
  final bool enumerateFails;
  final bool supportsPreview;
  final Duration latency;

  bool _connected = false;
  bool _previewing = false;
  int _captureCount = 0;
  final _previewController = StreamController<PreviewFrame>.broadcast();
  final _eventController = StreamController<CameraEvent>.broadcast();
  Timer? _previewTimer;

  int get captureCount => _captureCount;
  bool get isConnected => _connected;

  @override
  bool get supportsPreviewWidget => false; // byte-stream preview only

  @override
  Future<List<CameraDevice>> enumerate() async {
    await Future.delayed(latency);
    if (enumerateFails) {
      throw CameraOperationException(
          CameraFailureKind.noDevice, 'mock enumerate failure',
          scope: kind);
    }
    return List.of(_devices);
  }

  @override
  Future<void> connect(String deviceId) async {
    await Future.delayed(latency);
    if (connectFails) {
      throw CameraOperationException(
          CameraFailureKind.connectionFailed, 'mock connect failure',
          scope: kind);
    }
    _connected = true;
  }

  @override
  Future<void> disconnect() async {
    _previewTimer?.cancel();
    _previewTimer = null;
    _connected = false;
    _previewing = false;
  }

  @override
  Future<void> startPreview() async {
    if (!_connected) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'preview before connect',
          scope: kind);
    }
    if (!supportsPreview) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'mock has no preview',
          scope: kind);
    }
    if (_previewing) return; // idempotent
    _previewing = true;
    _previewTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_previewController.isClosed) return;
      _previewController.add(PreviewFrame(
        jpegBytes: _makeJpeg(160, 120, _captureCount + 5),
        timestamp: DateTime.now(),
      ));
    });
  }

  @override
  Future<void> stopPreview() async {
    _previewing = false;
    _previewTimer?.cancel();
    _previewTimer = null;
  }

  @override
  Stream<PreviewFrame> get previewStream => _previewController.stream;

  @override
  Future<CapturedPhoto> capture() async {
    if (!_connected) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'capture before connect',
          scope: kind);
    }
    await Future.delayed(latency);
    if (captureFails) {
      throw CameraOperationException(
          CameraFailureKind.captureFailed, 'mock capture failure',
          scope: kind);
    }
    _captureCount++;
    const w = 640, h = 480;
    return CapturedPhoto(
      bytes: _makeJpeg(w, h, _captureCount),
      format: 'jpeg',
      capturedAt: DateTime.now(),
      width: w,
      height: h,
      source: adapterName,
    );
  }

  @override
  Stream<CameraEvent> get events => _eventController.stream;

  /// Test hook: simulate a physical unplug (FR-12 / AC-06).
  void emitDeviceRemoved() =>
      _eventController.add(const CameraEvent(CameraEventKind.deviceRemoved));

  /// Deterministic gradient JPEG so tests can assert stable dimensions.
  /// Built from colour bands (no per-pixel loop) for speed in tests.
  static Uint8List _makeJpeg(int w, int h, int seed) {
    final image = img.Image(width: w, height: h);
    img.fill(image, color: img.ColorUint8.rgb((seed * 30) & 0xFF, (seed * 50) & 0xFF, (seed * 70) & 0xFF));
    final bands = 4;
    for (var i = 0; i < bands; i++) {
      final top = h * i ~/ bands;
      final bottom = h * (i + 1) ~/ bands - 1;
      img.fillRect(
        image,
        x1: 0,
        y1: top,
        x2: w - 1,
        y2: bottom,
        color: img.ColorUint8.rgb((i * 60 + seed * 10) & 0xFF, (i * 40) & 0xFF, (seed * 20 + i * 30) & 0xFF),
      );
    }
    return img.encodeJpg(image, quality: 70);
  }

  @override
  Future<void> dispose() async {
    _previewTimer?.cancel();
    await _previewController.close();
    await _eventController.close();
  }
}

/// Convenience factories mirroring the two real adapter families.
MockCameraAdapter mockWebcam({
  bool connectFails = false,
  bool captureFails = false,
  bool supportsPreview = true,
}) =>
    MockCameraAdapter(
      kind: CameraKind.webcam,
      adapterName: 'mock-webcam',
      connectFails: connectFails,
      captureFails: captureFails,
      supportsPreview: supportsPreview,
    );

MockCameraAdapter mockCanon({
  bool connectFails = false,
  bool captureFails = false,
  bool supportsPreview = false, // live view gated until verified on real 60D
}) =>
    MockCameraAdapter(
      kind: CameraKind.canonEos,
      adapterName: 'mock-canon',
      connectFails: connectFails,
      captureFails: captureFails,
      supportsPreview: supportsPreview,
    );

MockCameraAdapter mockMagicLantern({
  bool connectFails = false,
  bool captureFails = false,
  bool supportsPreview = true, // ML WiFi streams LV JPEGs when the module runs
}) =>
    MockCameraAdapter(
      kind: CameraKind.magicLantern,
      adapterName: 'mock-ml-wifi',
      connectFails: connectFails,
      captureFails: captureFails,
      supportsPreview: supportsPreview,
    );
