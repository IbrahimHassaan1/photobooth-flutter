/// Screen-facing coordinator. Owns the [CameraManager], the current device
/// list, and re-applies the selected adapter when settings change (adapter
/// family or mock toggle). Keeps UI widgets thin and the wiring in one testable
/// place.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/settings_store.dart';
import '../camera/adapter_factory.dart';
import '../camera/camera_manager.dart';
import '../domain/camera_errors.dart';
import '../domain/camera_models.dart';
import '../domain/camera_state.dart';

class AppState extends ChangeNotifier {
  AppState({required this.settings, required this.manager}) {
    _phaseSub = manager.phases.listen((_) => notifyListeners());
    // Boot with the saved adapter family.
    _applyAdapter(settings.adapterKind);
  }

  final AppSettings settings;
  final CameraManager manager;

  StreamSubscription<CameraPhase>? _phaseSub;

  CameraKind _kind = CameraKind.webcam;
  CameraKind get kind => _kind;

  List<CameraDevice> _devices = const [];
  List<CameraDevice> get devices => _devices;

  CameraDevice? _selected;
  CameraDevice? get selected => manager.device ?? _selected;

  bool _busy = false;
  bool get busy => _busy;

  bool _bootstrapped = false;

  CameraPhase get phase => manager.phase;
  CameraOperationException? get lastError => manager.lastError;

  /// Called once after construction so the initial adapter is applied and the
  /// first enumeration runs without doing async work in the constructor.
  void bootstrap() {
    if (_bootstrapped) return;
    _bootstrapped = true;
    refreshDevices();
  }

  /// FR-01: switch adapter family; tears down the previous adapter cleanly.
  Future<void> selectKind(CameraKind kind) async {
    if (_kind == kind) return;
    _applyAdapter(kind);
    await refreshDevices();
  }

  void _applyAdapter(CameraKind kind) {
    _kind = kind;
    final adapter = buildAdapter(kind, settings);
    // useAdapter is async; kick it and refresh once it settles.
    unawaited(manager.useAdapter(adapter).then((_) => refreshDevices()));
  }

  /// FR-02: enumerate devices for the active adapter.
  Future<void> refreshDevices() async {
    _setBusy(true);
    try {
      _devices = await manager.enumerate();
      _selected = null;
    } on CameraOperationException {
      _devices = const [];
    } finally {
      _setBusy(false);
    }
  }

  /// FR-03: connect the tapped device, then start preview if it is supported.
  Future<void> connect(CameraDevice device) async {
    _setBusy(true);
    try {
      await manager.connect(device);
      _selected = device;
      if (device.capabilities.supportsPreview) {
        // Preview failure is non-fatal for capture; swallow into lastError.
        try {
          await manager.startPreview();
        } on CameraOperationException {
          // state already reflects the error; keep the connected camera.
        }
      }
    } on CameraOperationException {
      // surfaced via manager.lastError / error banner (FR-11)
    } finally {
      _setBusy(false);
    }
  }

  Future<void> disconnect() async {
    _setBusy(true);
    try {
      await manager.disconnect();
      _selected = null;
    } finally {
      _setBusy(false);
    }
  }

  /// Recoverable-error retry (AC-06): reset and re-enumerate.
  Future<void> retry() async {
    _setBusy(true);
    try {
      await manager.retry();
      await refreshDevices();
    } on CameraOperationException {
      // ignore; banner still shows lastError
    } finally {
      _setBusy(false);
    }
  }

  /// Rebuild the adapter after the mock toggle changed in settings.
  Future<void> reloadAdapterFromSettings() async {
    _applyAdapter(settings.adapterKind);
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _phaseSub?.cancel();
    super.dispose();
  }
}
