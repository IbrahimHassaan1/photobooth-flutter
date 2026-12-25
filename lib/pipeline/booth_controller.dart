/// Photo booth session orchestration (FR-08, FR-09, FR-10, FR-13).
///
/// [SessionShot] / [BoothConfig] are pure data. [BoothController] wires
/// CameraManager + repository + strip renderer into the app workflow
/// (BRD §10) and is a ChangeNotifier so any UI can bind to it.
///
/// Flow: runCapturePass (countdown+capture+save per shot) -> review stage
/// where the guest may retake any shot -> finalize (compose strip, close
/// session). This satisfies FR-09 "review/retake before finalizing".
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../camera/camera_manager.dart';
import '../domain/camera_errors.dart';
import '../domain/camera_models.dart';
import '../domain/camera_state.dart';
import 'diagnostics.dart';
import 'photo_repository.dart';
import 'strip_renderer.dart';

enum ShotStage { idle, countdown, capturing, reviewing, composing, done }

class SessionShot {
  SessionShot({
    required this.number,
    required this.photo,
    required this.stored,
    this.accepted = true,
  });

  final int number; // 1-based shot index in the session
  final CapturedPhoto photo;
  final StoredPhoto stored;
  bool accepted;
}

class BoothConfig {
  const BoothConfig({
    this.countdownSeconds = 3,
    this.shotCount = 3,
    this.enablePhotoStrip = true,
  });

  final int countdownSeconds;
  final int shotCount;
  final bool enablePhotoStrip;
}

class BoothController extends ChangeNotifier {
  BoothController({
    required this.manager,
    required this.repository,
    required this.diagnostics,
    required this.stripRenderer,
    required this.template,
    BoothConfig initialConfig = const BoothConfig(),
    Duration Function(int seconds)? countdownTicker,
  })  : _config = initialConfig,
        _countdownDelay = countdownTicker ?? _wallClock;

  static Duration _wallClock(int seconds) => Duration(seconds: seconds);

  final CameraManager manager;
  final PhotoRepository repository;
  final DiagnosticsLog diagnostics;
  final StripRenderer stripRenderer;
  final StripTemplate template;

  /// Injectable countdown pacing so tests run fast (superpowers: no wall-clock
  /// sleeps in unit tests).
  final Duration Function(int seconds) _countdownDelay;

  BoothConfig _config;
  BoothConfig get config => _config;
  set config(BoothConfig value) {
    _config = value;
    notifyListeners();
  }

  ShotStage _stage = ShotStage.idle;
  ShotStage get stage => _stage;

  int _countdownRemaining = 0;
  int get countdownRemaining => _countdownRemaining;

  final List<SessionShot> _shots = [];
  List<SessionShot> get shots => List.unmodifiable(_shots);

  StoredPhoto? _strip;
  StoredPhoto? get strip => _strip;

  CameraOperationException? _error;
  CameraOperationException? get error => _error;

  int _sessionId = 0;
  bool _disposed = false;

  bool get canStartSession =>
      (_stage == ShotStage.idle || _stage == ShotStage.done) &&
      manager.device != null &&
      (manager.phase == CameraPhase.ready ||
          manager.phase == CameraPhase.previewing);

  /// BRD §10 steps 4–6: for each configured shot, run the countdown, capture,
  /// save and record. Ends in the reviewing stage.
  Future<void> runCapturePass() async {
    if (!canStartSession) return;
    _error = null;
    _shots.clear();
    _strip = null;
    _sessionId = await repository.startSession(
        manager.device?.name ?? 'unknown', _config.shotCount);
    diagnostics.log('session.start',
        {'shots': _config.shotCount, 'countdown': _config.countdownSeconds});

    for (var i = 1; i <= _config.shotCount; i++) {
      await _captureOne(i);
      if (_error != null) break;
    }
    _setStage(_error == null ? ShotStage.reviewing : ShotStage.idle);
  }

  /// FR-09: retake a specific shot during review, replacing its saved entry.
  Future<void> retakeShot(int number) async {
    if (_stage != ShotStage.reviewing || _error != null) return;
    final idx = _shots.indexWhere((s) => s.number == number);
    if (idx == -1) return;
    _shots.removeAt(idx);
    diagnostics.log('session.retake', {'shot': number});
    await _captureOne(number, insertAt: idx);
    _setStage(_error == null ? ShotStage.reviewing : ShotStage.idle);
  }

  /// Steps 6–7: compose the strip and close the session.
  Future<void> finalize() async {
    if (_stage != ShotStage.reviewing) return;
    if (_config.enablePhotoStrip && _shots.isNotEmpty) {
      await _composeStrip();
    } else {
      await repository.completeSession(_sessionId);
    }
    _setStage(_error == null ? ShotStage.done : ShotStage.reviewing);
  }

  Future<void> _captureOne(int number, {int? insertAt}) async {
    await _runCountdown();
    if (_error != null) return;
    _setStage(ShotStage.capturing);
    try {
      final photo = await manager.capture();
      final stored = await repository.savePhoto(photo, sessionId: _sessionId);
      final shot = SessionShot(
          number: number, photo: photo, stored: stored);
      if (insertAt != null) {
        _shots.insert(insertAt, shot);
      } else {
        _shots.add(shot);
      }
      diagnostics.log('session.shot.saved',
          {'shot': number, 'path': stored.filePath});
    } on CameraOperationException catch (e) {
      _setError(e);
    }
  }

  Future<void> _runCountdown() async {
    _setStage(ShotStage.countdown);
    _countdownRemaining = _config.countdownSeconds;
    notifyListeners();
    // Step down once per tick using the injectable pacing.
    while (_countdownRemaining > 0 && _error == null) {
      await Future.delayed(_countdownDelay(1));
      _countdownRemaining--;
      notifyListeners();
    }
  }

  Future<void> _composeStrip() async {
    _setStage(ShotStage.composing);
    try {
      final bytes = stripRenderer.render(
          _shots.map((s) => s.photo.bytes).toList(), template);
      final stored = await repository.savePhoto(
        CapturedPhoto(
          bytes: bytes,
          format: 'png',
          capturedAt: DateTime.now(),
          width: 0,
          height: 0,
          source: 'strip',
        ),
        sessionId: _sessionId,
      );
      _strip = stored;
      await repository.completeSession(_sessionId);
      diagnostics.log('session.strip.saved', {'path': stored.filePath});
    } on Object catch (e) {
      _setError(CameraOperationException(
          CameraFailureKind.storageFailed, 'strip composition failed: $e',
          scope: manager.adapter?.kind ?? CameraKind.webcam));
    }
  }

  void _setStage(ShotStage stage) {
    _stage = stage;
    if (!_disposed) notifyListeners();
  }

  void _setError(CameraOperationException e) {
    _error = e;
    diagnostics.logError('session.failed', 'booth', e);
  }

  void resetSession() {
    _error = null;
    _shots.clear();
    _strip = null;
    _setStage(ShotStage.idle);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
