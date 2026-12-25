/// BoothController session workflow (FR-08/09/10/13, US2/US3).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/camera/adapters/mock_adapter.dart';
import 'package:photo_booth/camera/camera_manager.dart';
import 'package:photo_booth/domain/camera_state.dart';
import 'package:photo_booth/pipeline/booth_controller.dart';
import 'package:photo_booth/pipeline/photo_repository.dart';
import 'package:photo_booth/pipeline/strip_renderer.dart';

import '../support/test_doubles.dart';

void main() {
  late Directory tempDir;
  late PhotoRepository repo;
  late CameraManager manager;
  late MockCameraAdapter adapter;

  Future<BoothController> buildController({
    BoothConfig config = const BoothConfig(
        countdownSeconds: 3, shotCount: 3, enablePhotoStrip: true),
  }) async {
    return BoothController(
      manager: manager,
      repository: repo,
      diagnostics: quietDiagnostics(),
      stripRenderer: const StripRenderer(),
      template: StripTemplate(cellWidth: 240, margin: 12, gap: 8),
      initialConfig: config,
      // Zero-length countdown so tests never wait on the wall clock.
      countdownTicker: (_) => Duration.zero,
    );
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('photobooth_booth_test');
    repo = await PhotoRepository.open(tempDir.path);
    manager = CameraManager(diagnostics: quietDiagnostics());
    adapter = mockWebcam();
    await manager.useAdapter(adapter);
    final devices = await manager.enumerate();
    await manager.connect(devices.first);
    expect(manager.phase, CameraPhase.ready);
  });

  tearDown(() async {
    await manager.dispose();
    await repo.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('canStartSession only when connected and idle', () async {
    final booth = await buildController();
    expect(booth.canStartSession, isTrue);
    booth.dispose();
  });

  test('capture pass produces shotCount saved shots and enters review',
      () async {
    final booth = await buildController(
        config: const BoothConfig(
            countdownSeconds: 1, shotCount: 3, enablePhotoStrip: true));

    await booth.runCapturePass();

    expect(booth.stage, ShotStage.reviewing);
    expect(booth.shots, hasLength(3));
    expect(adapter.captureCount, 3);
    // Each shot is persisted with verified non-zero dimensions (AC-05).
    for (final s in booth.shots) {
      expect(s.stored.width, greaterThan(0));
    }
    booth.dispose();
  });

  test('finalize composes a strip and completes the session', () async {
    final booth = await buildController(
        config: const BoothConfig(
            countdownSeconds: 1, shotCount: 2, enablePhotoStrip: true));
    await booth.runCapturePass();
    await booth.finalize();

    expect(booth.stage, ShotStage.done);
    expect(booth.strip, isNotNull);
    expect(File(booth.strip!.filePath).existsSync(), isTrue);
    expect(booth.strip!.source, 'strip');
    booth.dispose();
  });

  test('finalize without strip enabled just completes the session', () async {
    final booth = await buildController(
        config: const BoothConfig(
            countdownSeconds: 1, shotCount: 2, enablePhotoStrip: false));
    await booth.runCapturePass();
    await booth.finalize();

    expect(booth.stage, ShotStage.done);
    expect(booth.strip, isNull);
    booth.dispose();
  });

  test('retakeShot replaces a single shot, keeping order and count', () async {
    final booth = await buildController(
        config: const BoothConfig(
            countdownSeconds: 1, shotCount: 3, enablePhotoStrip: false));
    await booth.runCapturePass();
    final originalCount = adapter.captureCount;

    await booth.retakeShot(2);

    expect(adapter.captureCount, originalCount + 1);
    expect(booth.shots, hasLength(3));
    expect(booth.shots.map((s) => s.number).toList(), [1, 2, 3]);
    expect(booth.stage, ShotStage.reviewing);
    booth.dispose();
  });

  test('capture failure surfaces error and leaves session idle', () async {
    await manager.disconnect();
    await manager.useAdapter(mockWebcam(captureFails: true));
    final devices = await manager.enumerate();
    await manager.connect(devices.first);

    final booth = await buildController(
        config: const BoothConfig(
            countdownSeconds: 1, shotCount: 3, enablePhotoStrip: true));
    await booth.runCapturePass();

    expect(booth.error, isNotNull);
    expect(booth.stage, ShotStage.idle);
    booth.dispose();
  });
}
