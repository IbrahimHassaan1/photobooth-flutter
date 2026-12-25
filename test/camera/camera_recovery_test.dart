/// Recovery + teardown guarantees (AC-06 recoverable errors, AC-07 no leaks).
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/camera/adapters/mock_adapter.dart';
import 'package:photo_booth/camera/camera_manager.dart';
import 'package:photo_booth/domain/camera_errors.dart';
import 'package:photo_booth/domain/camera_models.dart';
import 'package:photo_booth/domain/camera_state.dart';

import '../support/test_doubles.dart';

void main() {
  CameraManager newManager() => CameraManager(diagnostics: quietDiagnostics());

  group('unplug recovery (AC-06)', () {
    test('deviceRemoved during an active session is recoverable via retry',
        () async {
      final m = newManager();
      final adapter = mockWebcam();
      await m.useAdapter(adapter);
      final devices = await m.enumerate();
      await m.connect(devices.first);
      await m.startPreview();

      // Guest "unplugs" the camera mid-session.
      adapter.emitDeviceRemoved();
      await pumpEventQueue();

      expect(m.phase, CameraPhase.error);
      expect(m.lastError?.kind, CameraFailureKind.deviceRemoved);
      expect(m.lastError?.retryable, isTrue);
      expect(m.lastError?.userMessage, isNotEmpty);

      // Operator hits Retry: reset, then reconnect a fresh adapter.
      await m.retry();
      expect(m.phase, CameraPhase.disconnected);

      final replacement = mockWebcam();
      await m.useAdapter(replacement);
      final devices2 = await m.enumerate();
      await m.connect(devices2.first);
      expect(m.phase, CameraPhase.ready);

      final photo = await m.capture();
      expect(photo.bytes, isA<Uint8List>());
      await m.dispose();
    });
  });

  group('adapter switching tears down (AC-07)', () {
    test('repeated useAdapter disposes the previous adapter exactly once',
        () async {
      final m = newManager();
      final a1 = FakeCameraAdapter(adapterName: 'a1');
      final a2 = FakeCameraAdapter(adapterName: 'a2');

      await m.useAdapter(a1);
      await m.useAdapter(a2); // should dispose a1
      await m.dispose(); // should dispose a2

      expect(a1.disposeCalls, 1);
      expect(a2.disposeCalls, 1);
      expect(a1.disconnectCalls, greaterThanOrEqualTo(1));
    });

    test('switching adapters clears the connected device and phase', () async {
      final m = newManager();
      final first = mockWebcam();
      await m.useAdapter(first);
      final devices = await m.enumerate();
      await m.connect(devices.first);
      expect(m.device, isNotNull);

      await m.useAdapter(FakeCameraAdapter());
      expect(m.device, isNull);
      expect(m.phase, CameraPhase.disconnected);
      await m.dispose();
    });
  });

  group('dependency-missing is terminal but non-crashing (AC-02)', () {
    test('a failure-kind dependencyMissing is surfaced as non-retryable', () {
      final e = CameraOperationException(
          CameraFailureKind.dependencyMissing, 'bridge missing',
          retryable: false, scope: CameraKind.canonEos);
      expect(e.retryable, isFalse);
      expect(e.userMessage, contains('docs/CANON_SETUP.md'));
    });

    test('connect failure leaves manager usable for a later retry', () async {
      final m = newManager();
      await m.useAdapter(mockCanon(connectFails: true));
      final devices = await m.enumerate();
      await expectLater(m.connect(devices.first),
          throwsA(isA<CameraOperationException>()));
      expect(m.phase, CameraPhase.error);

      await m.retry();
      expect(m.phase, CameraPhase.disconnected);
      await m.dispose();
    });
  });
}
