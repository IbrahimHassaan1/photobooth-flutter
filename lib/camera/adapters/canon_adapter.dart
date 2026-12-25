/// Canon EOS adapter via a native C-ABI bridge (P2, FR-06, BRD §12.1).
///
/// The Canon EDSDK binaries are NOT redistributable in a public repo, so they
/// live in a separate native bridge (`native/canon_bridge`) that the operator
/// installs and that loads EDSDK.dll at runtime. This Dart class binds that
/// bridge through dart:ffi.
///
/// If the bridge DLL is absent (the normal development case without the SDK),
/// every operation throws a classified [CameraFailureKind.dependencyMissing]
/// so the UI shows the documented setup message instead of crashing (FR-11,
/// AC-02 safe-fail). Live view is capability-gated until verified on a
/// physical 60D (BRD §12.1; BRD specified an 80D, the deployed body is a 60D).
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../domain/camera_adapter.dart';
import '../../domain/camera_errors.dart';
import '../../domain/camera_models.dart';

// C ABI signatures (see native/canon_bridge/include/pb_canon_bridge.h).
typedef _InitNative = Int32 Function();
typedef _InitDart = int Function();

typedef _EnumerateNative = Int32 Function(Pointer<Utf8> outJson, Int32 bufLen);
typedef _EnumerateDart = int Function(Pointer<Utf8> outJson, int bufLen);

typedef _ConnectNative = Int32 Function(Pointer<Utf8> deviceId);
typedef _ConnectDart = int Function(Pointer<Utf8> deviceId);

typedef _DisconnectNative = Int32 Function();
typedef _DisconnectDart = int Function();

typedef _CaptureNative = Int32 Function(
    Pointer<Uint8> outBuffer, Int32 bufLen, Pointer<Int32> outLen);
typedef _CaptureDart = int Function(
    Pointer<Uint8> outBuffer, int bufLen, Pointer<Int32> outLen);

typedef _LastErrorNative = Pointer<Utf8> Function();
typedef _LastErrorDart = Pointer<Utf8> Function();

class CanonEosAdapter implements CameraAdapter {
  CanonEosAdapter({String bridgeLibrary = 'CanonBridge.dll'}) {
    try {
      final lib = DynamicLibrary.open(
          Platform.isWindows ? bridgeLibrary : 'libCanonBridge.so');
      _init = lib.lookupFunction<_InitNative, _InitDart>('pb_boot_init');
      _shutdown =
          lib.lookupFunction<_DisconnectNative, _DisconnectDart>('pb_boot_shutdown');
      _enumerate =
          lib.lookupFunction<_EnumerateNative, _EnumerateDart>('pb_enumerate');
      _connect = lib.lookupFunction<_ConnectNative, _ConnectDart>('pb_connect');
      _disconnect =
          lib.lookupFunction<_DisconnectNative, _DisconnectDart>('pb_disconnect');
      _capture =
          lib.lookupFunction<_CaptureNative, _CaptureDart>('pb_capture_jpeg');
      _lastError =
          lib.lookupFunction<_LastErrorNative, _LastErrorDart>('pb_last_error');
      _available = true;
      // Initialize the Canon SDK once, eagerly, so first use is ready. Failure
      // here is non-fatal: the bridge may exist without a camera attached.
      _init();
    } on Object {
      _available = false;
    }
  }

  late final _InitDart _init;
  late final _DisconnectDart _shutdown;
  late final _EnumerateDart _enumerate;
  late final _ConnectDart _connect;
  late final _DisconnectDart _disconnect;
  late final _CaptureDart _capture;
  late final _LastErrorDart _lastError;

  bool _available = false;
  bool get isBridgeAvailable => _available;

  final _previewController = StreamController<PreviewFrame>.broadcast();
  final _eventController = StreamController<CameraEvent>.broadcast();
  bool _connected = false;

  @override
  CameraKind get kind => CameraKind.canonEos;

  @override
  String get adapterName => 'EDSDK-FFI';

  // Live view gated: only enabled after a verified physical 60D test (§12.1).
  @override
  bool get supportsPreviewWidget => false;

  @override
  Future<List<CameraDevice>> enumerate() async {
    _ensureBridge();
    return using((arena) {
      final buf = arena<Uint8>(4096);
      final bufStr = buf.cast<Utf8>();
      final rc = _enumerate(bufStr, 4096);
      if (rc != 0) throw _sdkError('enumerate');
      final json = bufStr.toDartString();
      return _parseDevices(json);
    });
  }

  @override
  Future<void> connect(String deviceId) async {
    _ensureBridge();
    using((arena) {
      final id = deviceId.toNativeUtf8(allocator: arena);
      final rc = _connect(id);
      if (rc != 0) throw _sdkError('connect');
    });
    _connected = true;
  }

  @override
  Future<void> disconnect() async {
    if (!_available) return;
    _disconnect();
    _connected = false;
  }

  @override
  Future<void> startPreview() async {
    _ensureBridge();
    throw CameraOperationException(
        CameraFailureKind.illegalState,
        'Canon live view not yet verified on the physical 60D (BRD §12.1)',
        scope: kind,
        retryable: false);
  }

  @override
  Future<void> stopPreview() async {}

  @override
  Stream<PreviewFrame> get previewStream => _previewController.stream;

  @override
  Future<CapturedPhoto> capture() async {
    _ensureBridge();
    if (!_connected) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'capture before session', scope: kind);
    }
    return using((arena) {
      const capacity = 16 * 1024 * 1024; // 16 MB still-image ceiling
      final out = arena<Uint8>(capacity);
      final outLen = arena<Int32>();
      final rc = _capture(out, capacity, outLen);
      if (rc != 0) throw _sdkError('capture');
      final len = outLen.value;
      final bytes = Uint8List.fromList(out.asTypedList(len));
      return CapturedPhoto(
        bytes: bytes,
        format: 'jpeg',
        capturedAt: DateTime.now(),
        width: 0, // repository re-derives real dimensions from bytes (AC-05)
        height: 0,
        source: 'EDSDK',
      );
    });
  }

  @override
  Stream<CameraEvent> get events => _eventController.stream;

  @override
  Future<void> dispose() async {
    if (_available) {
      _disconnect();
      _shutdown();
    }
    await _previewController.close();
    await _eventController.close();
  }

  void _ensureBridge() {
    if (!_available) {
      throw CameraOperationException(
        CameraFailureKind.dependencyMissing,
        'CanonBridge not found',
        scope: CameraKind.canonEos,
        // Retrying only helps after the operator installs the SDK bridge.
        retryable: false,
      );
    }
  }

  CameraOperationException _sdkError(String op) {
    final msg = _available ? _lastError().toDartString() : 'bridge missing';
    return CameraOperationException(
      op == 'connect' ? CameraFailureKind.connectionFailed : CameraFailureKind.captureFailed,
      'EDSDK $op failed: $msg',
      scope: CameraKind.canonEos,
    );
  }

  List<CameraDevice> _parseDevices(String json) {
    // Bridge returns a compact JSON array: [{"id":"...","name":"EOS 60D"}]
    // Parsed defensively; malformed output yields an empty list rather than a
    // crash so the UI can show "no device" (FR-12).
    final out = <CameraDevice>[];
    final matches = RegExp(r'"id"\s*:\s*"([^"]+)".*?"name"\s*:\s*"([^"]+)"')
        .allMatches(json);
    for (final m in matches) {
      out.add(CameraDevice(
        id: m.group(1)!,
        name: m.group(2) ?? 'Canon EOS',
        kind: CameraKind.canonEos,
        capabilities: const CameraCapabilities(
          supportsPreview: false,
          supportsCapture: true,
          supportsFullResStills: true,
        ),
      ));
    }
    return out;
  }
}
