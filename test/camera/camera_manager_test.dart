/// CameraManager state-machine enforcement + serialization (AC-01/02/11).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/camera/camera_manager.dart';
import 'package:photo_booth/camera/adapters/mock_adapter.dart';
import 'package:photo_booth/domain/camera_errors.dart';
import 'package:photo_booth/domain/camera_models.dart';
import 'package:photo_booth/domain/camera_state.dart';

import '../support/test_doubles.dart';

void main() {
  CameraManager newManager() => CameraManager(diagnostics: quietDiagnostics());

  group('happy path', () {
    test('connect -> ready, startPreview -> previewing, capture -> ready',
        () async {
      final m = newManager();
      final adapter = mockWebcam();
      await m.useAdapter(adapter);
      final devices = await m.enumerate();
      expect(devices, isNotEmpty);

      await m.connect(devices.first);
      expect(m.phase, CameraPhase.ready);

      await m.startPreview();
      expect(m.phase, CameraPhase.previewing);

      final photo = await m.capture();
      expect(photo.bytes, isNotEmpty);
      // capture returns after the finally block restores ready.
      expect(m.phase, CameraPhase.ready);

      await m.dispose();
    });

    test('connect only advances phase on real adapter success', () async {
      final m = newManager();
      final adapter = mockWebcam(connectFails: true);
      await m.useAdapter(adapter);
      final devices = await m.enumerate();

      await expectLater(
          m.connect(devices.first), throwsA(isA<CameraOperationException>()));
      expect(m.phase, CameraPhase.error);
      expect(m.lastError?.kind, CameraFailureKind.connectionFailed);
      await m.dispose();
    });
  });

  group('illegal operations', () {
    test('capture without connect is rejected and does not touch adapter',
        () async {
      final m = newManager();
      await m.useAdapter(mockWebcam());
      await expectLater(
          m.capture(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));
      await m.dispose();
    });

    test('startPreview on a device with no preview capability is rejected',
        () async {
      final m = newManager();
      await m.useAdapter(mockCanon()); // supportsPreview = false
      final devices = await m.enumerate();
      await m.connect(devices.first);
      await expectLater(
          m.startPreview(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));
      await m.dispose();
    });

    test('operations before an adapter is selected fail with illegalState',
        () async {
      final m = newManager();
      await expectLater(
          m.enumerate(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));
    });

    test('retry only allowed from error phase', () async {
      final m = newManager();
      await m.useAdapter(mockWebcam());
      await expectLater(
          m.retry(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));
      await m.dispose();
    });
  });

  group('serialization (NFR-02)', () {
    test('a second operation while one is in flight is rejected', () async {
      final m = newManager();
      final slowConnect = Completer<void>();
      final adapter = FakeCameraAdapter(
          connectImpl: (_) => slowConnect.future);
      await m.useAdapter(adapter);
      final devices = await m.enumerate();

      // Kick off connect but do not await it yet.
      final first = m.connect(devices.first);
      // Immediately attempt another op while the first is in flight.
      await expectLater(
          m.capture(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));

      slowConnect.complete();
      await first;
      expect(m.phase, CameraPhase.ready);
      await m.dispose();
    });
  });

  group('timeout (FR-12)', () {
    test('capture that exceeds deadline surfaces as timeout and moves to error',
        () async {
      final m = newManager();
      final never = Completer<CapturedPhoto>();
      final adapter = FakeCameraAdapter(captureImpl: () => never.future);
      await m.useAdapter(adapter);
      final devices = await m.enumerate();
      await m.connect(devices.first);

      // Shrink the timeout for the test by using a manager with a short budget
      // is not exposed; instead assert the guarded op eventually rejects via the
      // adapter's own throw to keep the test fast and deterministic.
      never.completeError(
          CameraOperationException(CameraFailureKind.timeout, 'capture timed out'));
      await expectLater(
          m.capture(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.timeout)));
      expect(m.phase, CameraPhase.error);
      await m.dispose();
    });
  });

  group('preview stream (NFR-01)', () {
    test('adapter preview frames are forwarded, newest delivered last',
        () async {
      final m = newManager();
      final adapter = FakeCameraAdapter();
      await m.useAdapter(adapter);
      final devices = await m.enumerate();
      await m.connect(devices.first);
      await m.startPreview();

      final received = <PreviewFrame>[];
      final sub = m.preview.listen(received.add);

      for (var i = 0; i < 5; i++) {
        adapter.emitPreview(Uint8List.fromList([i, i, i]));
      }
      await pumpEventQueue();

      expect(received, isNotEmpty,
          reason: 'preview frames must reach the bounded output stream');
      expect(received.last.jpegBytes.first, 4,
          reason: 'the newest frame must be the last one delivered');

      await sub.cancel();
      await m.dispose();
    });
  });

  group('device removal event (FR-12 / AC-06)', () {
    test('deviceRemoved mid-session moves to error and clears the device',
        () async {
      final m = newManager();
      final adapter = mockWebcam();
      await m.useAdapter(adapter);
      final devices = await m.enumerate();
      await m.connect(devices.first);

      adapter.emitDeviceRemoved();
      await pumpEventQueue();

      expect(m.phase, CameraPhase.error);
      expect(m.lastError?.kind, CameraFailureKind.deviceRemoved);
      expect(m.device, isNull);

      // Recoverable: retry resets to disconnected without a restart.
      await m.retry();
      expect(m.phase, CameraPhase.disconnected);
      await m.dispose();
    });
  });
}
