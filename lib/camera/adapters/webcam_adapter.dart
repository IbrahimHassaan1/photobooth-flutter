/// Real USB webcam adapter (P1, FR-02/03/04/07, NFR-01).
///
/// Uses the federated `camera` plugin which resolves to `camera_windows` on the
/// first production OS. Preview is delivered as a platform texture, so
/// [supportsPreviewWidget] is true and the UI renders [previewTexture]; the
/// byte [previewStream] stays idle for this adapter.
///
/// NOTE (BRD §6, AC-03): final acceptance requires a physical webcam on the
/// target OS. When no device/plugin is present this adapter throws a
/// classified [CameraOperationException] so the manager shows a recoverable
/// error instead of crashing.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

import '../../domain/camera_adapter.dart';
import '../../domain/camera_errors.dart';
import '../../domain/camera_models.dart';

class WebcamAdapter implements CameraAdapter {
  WebcamAdapter();

  CameraController? _controller;
  final _previewController = StreamController<PreviewFrame>.broadcast();
  final _eventController = StreamController<CameraEvent>.broadcast();

  @override
  CameraKind get kind => CameraKind.webcam;

  @override
  String get adapterName => 'camera_windows';

  @override
  bool get supportsPreviewWidget => _controller?.value.isInitialized ?? false;

  /// Exposed so the UI can build a CameraPreview. Null until connected.
  CameraController? get controller => _controller;

  @override
  Future<List<CameraDevice>> enumerate() async {
    try {
      final cams = await availableCameras();
      return cams.map((c) {
        return CameraDevice(
          id: c.name,
          name: c.name.isEmpty ? 'USB Camera' : c.name,
          kind: CameraKind.webcam,
          capabilities: const CameraCapabilities(
            supportsPreview: true,
            supportsCapture: true,
            // BRD §12.2: do not promise full-resolution stills from a webcam
            // unless the specific device/API is validated on hardware.
            supportsFullResStills: false,
          ),
        );
      }).toList();
    } on Object catch (e) {
      throw _map(e);
    }
  }

  @override
  Future<void> connect(String deviceId) async {
    try {
      final cams = await availableCameras();
      final match = cams.where((c) => c.name == deviceId);
      if (match.isEmpty) {
        throw CameraOperationException(
            CameraFailureKind.noDevice, 'webcam $deviceId not present');
      }
      final chosen = match.first;
      final controller = CameraController(
        chosen,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      _controller = controller;
    } on Object catch (e) {
      throw _map(e);
    }
  }

  @override
  Future<void> startPreview() async {
    final c = _controller;
    if (c == null) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'preview before connect',
          scope: kind);
    }
    // Texture preview is managed by the UI via [controller]; nothing to pump
    // into the byte stream for this adapter.
  }

  @override
  Future<void> stopPreview() async {}

  @override
  Stream<PreviewFrame> get previewStream => _previewController.stream;

  @override
  Future<CapturedPhoto> capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'capture before connect',
          scope: kind);
    }
    try {
      final file = await c.takePicture();
      final bytes = await file.readAsBytes();
      final decoded = img.decodeImage(bytes);
      return CapturedPhoto(
        bytes: Uint8List.fromList(bytes),
        format: 'jpeg',
        capturedAt: DateTime.now(),
        width: decoded?.width ?? 0,
        height: decoded?.height ?? 0,
        source: 'camera_windows',
      );
    } on Object catch (e) {
      throw _map(e);
    }
  }

  @override
  Stream<CameraEvent> get events => _eventController.stream;

  @override
  Future<void> disconnect() async {
    await _controller?.dispose();
    _controller = null;
  }

  @override
  Future<void> dispose() async {
    await _controller?.dispose();
    _controller = null;
    await _previewController.close();
    await _eventController.close();
  }

  CameraOperationException _map(Object error) {
    final text = error.toString().toLowerCase();
    if (error is CameraOperationException) return error;
    if (text.contains('unauthorized') || text.contains('permission')) {
      return CameraOperationException(
          CameraFailureKind.connectionFailed, 'camera permission denied',
          scope: kind);
    }
    if (text.contains('no camera') || text.contains('not found')) {
      return CameraOperationException(
          CameraFailureKind.noDevice, '$error', scope: kind);
    }
    return CameraOperationException(
        CameraFailureKind.unknown, '$error', scope: kind);
  }
}
