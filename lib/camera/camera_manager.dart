/// Application-level Camera Manager (BRD §7 "Application / Camera Manager").
///
/// Responsibilities:
///  - adapter selection (FR-01), one serialized in-flight camera operation;
///  - explicit state machine driven ONLY by adapter results (§11, NFR-02);
///  - per-operation timeouts (FR-12);
///  - bounded preview stream: latest frame wins, stale frames dropped (NFR-01);
///  - error normalization into [CameraOperationException] (FR-11).
library;

import 'dart:async';

import '../domain/camera_adapter.dart';
import '../domain/camera_errors.dart';
import '../domain/camera_models.dart';
import '../domain/camera_state.dart';
import '../pipeline/diagnostics.dart';

class CameraManager {
  CameraManager({required this.diagnostics});

  final DiagnosticsLog diagnostics;

  CameraAdapter? _adapter;
  CameraDevice? _device;
  CameraPhase _phase = CameraPhase.disconnected;
  CameraOperationException? _lastError;

  Future<void>? _inFlight;
  StreamSubscription<PreviewFrame>? _previewSub;
  StreamSubscription<CameraEvent>? _eventSub;
  final StreamController<PreviewFrame> _previewOut =
      StreamController<PreviewFrame>.broadcast();

  final _stateController = StreamController<CameraPhase>.broadcast();

  /// Latest-wins preview: only the most recent frame is ever pending delivery.
  PreviewFrame? _latestFrame;
  bool _frameScheduled = false;

  static const connectTimeout = Duration(seconds: 15);
  static const captureTimeout = Duration(seconds: 30);
  static const previewStartTimeout = Duration(seconds: 10);

  CameraPhase get phase => _phase;
  CameraAdapter? get adapter => _adapter;
  CameraDevice? get device => _device;
  CameraOperationException? get lastError => _lastError;
  bool get hasDevicePreview => _adapter?.supportsPreviewWidget ?? false;

  /// Preview frames re-emitted on a bounded, latest-wins broadcast stream.
  Stream<PreviewFrame> get preview => _previewOut.stream;
  Stream<CameraPhase> get phases => _stateController.stream;

  /// FR-01: switch the active adapter family. Tears the previous adapter down
  /// deterministically (NFR-03) so repeated switching cannot leak handles
  /// (AC-07).
  Future<void> useAdapter(CameraAdapter adapter) => _guard(() async {
        await _teardownAdapter();
        _adapter = adapter;
        _device = null; // a new adapter family owns a different device set
        _lastError = null;
        _setPhase(CameraPhase.disconnected);
        diagnostics.log('adapter.selected', {'adapter': adapter.adapterName});
        await _reconnectCurrentDevice();
      }, opName: 'useAdapter');

  /// Reconnect the previously selected device of the new adapter (used after
  /// toggling mock/real implementations for the same [CameraKind]).
  Future<void> _reconnectCurrentDevice() async {
    // No implicit auto-connect: the operator explicitly connects (AC-01 flow).
    // Enumerating early gives the selector screen a device list (FR-02).
    if (_adapter == null) return;
    try {
      await _enumerateUnsafe();
    } on CameraOperationException {
      // Enumeration failures are surfaced by enumerate() calls from the UI.
    }
  }

  /// FR-02: list devices of the active adapter.
  Future<List<CameraDevice>> enumerate() =>
      _guard(_enumerateUnsafe, opName: 'enumerate');

  Future<List<CameraDevice>> _enumerateUnsafe() async {
    final a = _requireAdapter();
    final sw = Stopwatch()..start();
    try {
      final devices = await a
          .enumerate()
          .timeout(const Duration(seconds: 12), onTimeout: () {
        throw CameraOperationException(
            CameraFailureKind.timeout, 'enumerate timed out',
            scope: a.kind);
      });
      sw.stop();
      diagnostics.log('enumerate.ok',
          {'adapter': a.adapterName, 'count': devices.length, 'ms': sw.elapsedMilliseconds});
      return devices;
    } on Object catch (error) {
      diagnostics.logError('enumerate.failed', a.adapterName, error);
      throw normalizeCameraError(error, a.kind);
    }
  }

  /// FR-03: connect a selected device. State advances only on real success.
  Future<void> connect(CameraDevice device) => _guard(() async {
        final a = _requireAdapter();
        _setPhase(CameraPhase.connecting);
        diagnostics.log('connect.begin', {'device': device.id});
        try {
          await a.connect(device.id).timeout(connectTimeout,
              onTimeout: () => throw CameraOperationException(
                  CameraFailureKind.timeout, 'connect timed out',
                  scope: a.kind));
          _device = device;
          _lastError = null;
          _setPhase(CameraPhase.ready);
          diagnostics.log('connect.ok', {'device': device.id});
          _listenEvents(a);
        } on Object catch (e) {
          final failure = normalizeCameraError(e, a.kind);
          _fail(failure);
          diagnostics.logError('connect.failed', device.id, e);
          rethrow;
        }
      }, opName: 'connect');

  /// FR-03/AC-07: disconnect cleanly; always allowed from any settle-able state.
  Future<void> disconnect() => _guard(() async {
        final a = _adapter;
        diagnostics.log('disconnect.begin', {'adapter': a?.adapterName});
        await _teardownAdapter();
        _device = null;
        _setPhase(CameraPhase.disconnected);
        diagnostics.log('disconnect.ok', {});
      }, opName: 'disconnect');

  /// Retry after a recoverable error (AC-06): reset to disconnected so the
  /// operator can connect again without an app restart.
  Future<void> retry() => _guard(() async {
        if (_phase != CameraPhase.error) {
          throw CameraOperationException(
              CameraFailureKind.illegalState, 'retry only from error',
              scope: _adapter?.kind ?? CameraKind.webcam);
        }
        await _teardownAdapter();
        _setPhase(CameraPhase.disconnected);
      }, opName: 'retry');

  /// FR-04: start preview when the capability exists.
  Future<void> startPreview() => _guard(() async {
        final a = _requireAdapter();
        final d = _requireDevice();
        if (!d.capabilities.supportsPreview) {
          throw CameraOperationException(
              CameraFailureKind.illegalState,
              '${d.name} does not advertise preview',
              scope: a.kind,
              retryable: false);
        }
        if (_phase == CameraPhase.previewing) return;
        _transitionTo(CameraPhase.previewing, illegalMessage: 'cannot preview from ${_phase.name}');
        try {
          await a.startPreview().timeout(previewStartTimeout,
              onTimeout: () => throw CameraOperationException(
                  CameraFailureKind.timeout, 'startPreview timed out',
                  scope: a.kind));
          _previewSub = a.previewStream.listen(_offerFrame,
              onError: (Object e) => _fail(normalizeCameraError(e, a.kind)));
          diagnostics.log('preview.started', {'device': d.id});
        } on Object catch (e) {
          final failure = normalizeCameraError(e, a.kind);
          _fail(failure);
          rethrow;
        }
      }, opName: 'startPreview');

  Future<void> stopPreview() => _guard(() async {
        await _previewSub?.cancel();
        _previewSub = null;
        await _adapter?.stopPreview();
        if (_phase == CameraPhase.previewing) _setPhase(CameraPhase.ready);
        diagnostics.log('preview.stopped', {});
      }, opName: 'stopPreview');

  /// FR-05..07: capture a still. Returns the normalized photo; transitions
  /// capturing -> processing -> ready.
  Future<CapturedPhoto> capture() => _guard(() async {
        final a = _requireAdapter();
        _requireDevice();
        if (!allowsCapture(_phase)) {
          throw CameraOperationException(
              CameraFailureKind.illegalState,
              'capture not allowed from ${_phase.name}',
              scope: a.kind);
        }
        _transitionTo(CameraPhase.capturing, illegalMessage: 'capture race');
        final sw = Stopwatch()..start();
        try {
          final photo = await a.capture().timeout(captureTimeout,
              onTimeout: () => throw CameraOperationException(
                  CameraFailureKind.timeout, 'capture timed out',
                  scope: a.kind));
          sw.stop();
          _transitionTo(CameraPhase.processing,
              illegalMessage: 'capture result arrived late');
          diagnostics.log('capture.ok', {
            'source': photo.source,
            'bytes': photo.sizeBytes,
            'ms': sw.elapsedMilliseconds,
          });
          return photo;
        } on Object catch (e) {
          final failure = normalizeCameraError(e, a.kind);
          _fail(failure);
          diagnostics.logError('capture.failed', a.adapterName, e);
          rethrow;
        } finally {
          // Processing is a synchronous hand-off to the pipeline; once the
          // future completes the manager returns the camera to ready.
          if (_phase == CameraPhase.processing) _setPhase(CameraPhase.ready);
        }
      }, opName: 'capture');

  /// Mark the camera busy while the pipeline saves/composes; call
  /// [finishProcessing] when done. Kept simple: pipeline work happens in the
  /// UI layer's controller, and capture already returns via processing.
  void _listenEvents(CameraAdapter a) {
    _eventSub?.cancel();
    _eventSub = a.events.listen((event) {
      diagnostics.log('device.event', {'kind': event.kind.name, 'detail': event.detail});
      switch (event.kind) {
        case CameraEventKind.deviceRemoved:
          // FR-12 / AC-06: become recoverable without hanging.
          _adapterSafeCleanup();
          _device = null;
          _fail(CameraOperationException(
              CameraFailureKind.deviceRemoved, 'adapter reported removal',
              scope: a.kind));
        case CameraEventKind.sdkError:
          _fail(CameraOperationException(
              CameraFailureKind.captureFailed,
              event.detail ?? 'SDK error',
              scope: a.kind));
        case CameraEventKind.busy:
        case CameraEventKind.sessionClosed:
          break;
      }
    });
  }

  /// NFR-01: bounded preview delivery — coalesce bursts into one frame.
  void _offerFrame(PreviewFrame frame) {
    _latestFrame = frame;
    if (_frameScheduled) return;
    _frameScheduled = true;
    scheduleMicrotask(() {
      _frameScheduled = false;
      final f = _latestFrame;
      if (f != null && !_previewOut.isClosed) _previewOut.add(f);
    });
  }

  Future<void> _teardownAdapter() async {
    final a = _adapter;
    if (a == null) return;
    await _previewSub?.cancel();
    _previewSub = null;
    await _eventSub?.cancel();
    _eventSub = null;
    try {
      await a.disconnect().timeout(const Duration(seconds: 8));
    } on Object catch (e) {
      diagnostics.logError('disconnect.soft', a.adapterName, e);
    }
    try {
      await a.dispose();
    } on Object catch (e) {
      diagnostics.logError('dispose.soft', a.adapterName, e);
    }
  }

  void _adapterSafeCleanup() {
    _previewSub?.cancel();
    _previewSub = null;
    _eventSub?.cancel();
    _eventSub = null;
  }

  CameraAdapter _requireAdapter() {
    final a = _adapter;
    if (a == null) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'no adapter selected',
          retryable: false);
    }
    return a;
  }

  CameraDevice _requireDevice() {
    final d = _device;
    if (d == null) {
      throw CameraOperationException(CameraFailureKind.illegalState,
          'no device connected',
          scope: _adapter?.kind ?? CameraKind.webcam, retryable: false);
    }
    return d;
  }

  /// Serialize all camera operations: only one in flight at a time (NFR-02).
  Future<T> _guard<T>(Future<T> Function() body, {required String opName}) async {
    if (_inFlight != null) {
      final a = _adapter?.kind ?? CameraKind.webcam;
      throw CameraOperationException(
          CameraFailureKind.illegalState,
          '$opName is not allowed while another camera operation runs',
          scope: a);
    }
    final gate = Completer<void>();
    _inFlight = gate.future;
    try {
      return await body();
    } finally {
      _inFlight = null;
      gate.complete();
    }
  }

  void _transitionTo(
    CameraPhase next, {
    String illegalMessage = 'illegal transition',
  }) {
    if (!canTransition(_phase, next)) {
      throw CameraOperationException(
          CameraFailureKind.illegalState,
          '$illegalMessage (${_phase.name} -> ${next.name})',
          scope: _adapter?.kind ?? CameraKind.webcam);
    }
    _setPhase(next);
  }

  void _setPhase(CameraPhase next) {
    if (_phase == next) return;
    _phase = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  void _fail(CameraOperationException failure) {
    _lastError = failure;
    _setPhase(CameraPhase.error);
  }

  Future<void> dispose() async {
    await _teardownAdapter();
    await _previewOut.close();
    await _stateController.close();
  }
}
