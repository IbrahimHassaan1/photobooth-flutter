/// State machine legality tests (AC-02, BRD §11).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/domain/camera_state.dart';

void main() {
  group('kLegalTransitions', () {
    test('happy path walk is legal end to end', () {
      expect(canTransition(CameraPhase.disconnected, CameraPhase.connecting), isTrue);
      expect(canTransition(CameraPhase.connecting, CameraPhase.ready), isTrue);
      expect(canTransition(CameraPhase.ready, CameraPhase.previewing), isTrue);
      expect(canTransition(CameraPhase.previewing, CameraPhase.capturing), isTrue);
      expect(canTransition(CameraPhase.capturing, CameraPhase.processing), isTrue);
      expect(canTransition(CameraPhase.processing, CameraPhase.ready), isTrue);
    });

    test('skipping session setup is rejected', () {
      expect(canTransition(CameraPhase.disconnected, CameraPhase.capturing), isFalse);
      expect(canTransition(CameraPhase.disconnected, CameraPhase.previewing), isFalse);
      expect(canTransition(CameraPhase.connecting, CameraPhase.capturing), isFalse);
    });

    test('no transition out of disconnected except connecting', () {
      for (final to in CameraPhase.values) {
        if (to == CameraPhase.disconnected) continue;
        expect(canTransition(CameraPhase.disconnected, to), to == CameraPhase.connecting,
            reason: 'disconnected -> ${to.name}');
      }
    });

    test('every live phase can drop to disconnected (unplug) or error', () {
      const livePhases = [
        CameraPhase.connecting,
        CameraPhase.ready,
        CameraPhase.previewing,
        CameraPhase.capturing,
        CameraPhase.processing,
      ];
      for (final phase in livePhases) {
        expect(kLegalTransitions[phase], contains(CameraPhase.disconnected),
            reason: '${phase.name} must allow unplug');
        expect(kLegalTransitions[phase], contains(CameraPhase.error),
            reason: '${phase.name} must allow failure');
      }
    });

    test('error recovers only via retry or reset (AC-06)', () {
      expect(canTransition(CameraPhase.error, CameraPhase.connecting), isTrue);
      expect(canTransition(CameraPhase.error, CameraPhase.disconnected), isTrue);
      expect(canTransition(CameraPhase.error, CameraPhase.ready), isFalse);
      expect(canTransition(CameraPhase.error, CameraPhase.capturing), isFalse);
    });

    test('enum members cannot transition to themselves (no self-loops)', () {
      for (final phase in CameraPhase.values) {
        expect(canTransition(phase, phase), isFalse, reason: phase.name);
      }
    });
  });

  group('operation guards', () {
    test('capture allowed from ready and previewing only', () {
      expect(allowsCapture(CameraPhase.ready), isTrue);
      expect(allowsCapture(CameraPhase.previewing), isTrue);
      for (final phase in CameraPhase.values.where((p) => p != CameraPhase.ready && p != CameraPhase.previewing)) {
        expect(allowsCapture(phase), isFalse, reason: phase.name);
      }
    });

    test('preview start allowed from ready and previewing (idempotent)', () {
      expect(allowsPreviewStart(CameraPhase.ready), isTrue);
      expect(allowsPreviewStart(CameraPhase.previewing), isTrue);
      expect(allowsPreviewStart(CameraPhase.capturing), isFalse);
      expect(allowsPreviewStart(CameraPhase.disconnected), isFalse);
    });
  });
}
