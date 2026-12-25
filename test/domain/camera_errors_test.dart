/// Error taxonomy + normalization tests (FR-11, AC-02 safe-fail).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/domain/camera_errors.dart';
import 'package:photo_booth/domain/camera_models.dart';

void main() {
  group('userMessage', () {
    test('every failure kind yields a non-empty operator-facing message', () {
      for (final kind in CameraFailureKind.values) {
        final e = CameraOperationException(kind, 'detail text');
        expect(e.userMessage, isNotEmpty);
        // `unknown` intentionally echoes the raw detail; every other kind must
        // present curated text instead of leaking internal detail.
        if (kind != CameraFailureKind.unknown) {
          expect(e.userMessage, isNot(contains('detail text')),
              reason: '${kind.name} should not leak raw detail to operator');
        }
      }
    });

    test('unknown kind falls back to a message that includes the detail', () {
      final e = CameraOperationException(CameraFailureKind.unknown, 'boom');
      expect(e.userMessage, contains('boom'));
    });

    test('dependencyMissing points at the setup guide and is not retryable',
        () {
      final e = CameraOperationException(
          CameraFailureKind.dependencyMissing, 'CanonBridge not found',
          retryable: false);
      expect(e.userMessage, contains('CANON_SETUP'));
      expect(e.retryable, isFalse);
    });
  });

  group('normalizeCameraError', () {
    test('passes through an already-classified exception unchanged', () {
      final original = CameraOperationException(
          CameraFailureKind.timeout, 't', scope: CameraKind.canonEos);
      expect(identical(normalizeCameraError(original, CameraKind.webcam), original),
          isTrue);
    });

    test('wraps a TimeoutException as timeout', () async {
      Object? caught;
      try {
        await Future<void>.delayed(const Duration(seconds: 5))
            .timeout(const Duration(milliseconds: 1));
      } on Object catch (e) {
        caught = e;
      }
      expect(caught, isNotNull);
      final e = normalizeCameraError(caught!, CameraKind.webcam);
      expect(e.kind, CameraFailureKind.timeout);
    });

    test('maps an OS "device removed/not found" string to deviceRemoved', () {
      final e = normalizeCameraError(Exception('Camera device not found'), CameraKind.webcam);
      expect(e.kind, CameraFailureKind.deviceRemoved);
    });

    test('unrecognized errors become unknown, scoped to the passed kind', () {
      final e = normalizeCameraError(StateError('weird'), CameraKind.canonEos);
      expect(e.kind, CameraFailureKind.unknown);
      expect(e.scope, CameraKind.canonEos);
    });
  });
}
