/// The ML WiFi kind must flow through the shared manager/state machine with
/// zero special-casing (constitution Principle I: adapter isolation).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_booth/camera/adapters/mock_adapter.dart';
import 'package:photo_booth/camera/camera_manager.dart';
import 'package:photo_booth/domain/camera_models.dart';
import 'package:photo_booth/domain/camera_state.dart';

import '../support/test_doubles.dart';

void main() {
  test('Magic Lantern mock behaves like any other adapter family', () async {
    final m = CameraManager(diagnostics: quietDiagnostics());
    await m.useAdapter(mockMagicLantern());

    final devices = await m.enumerate();
    expect(devices.single.kind, CameraKind.magicLantern);

    await m.connect(devices.first);
    expect(m.phase, CameraPhase.ready);

    await m.startPreview();
    expect(m.phase, CameraPhase.previewing);

    final photo = await m.capture();
    expect(photo.bytes, isNotEmpty);
    expect(m.phase, CameraPhase.ready);
    await m.dispose();
  });

  test('kind label is operator-facing and truthful', () {
    expect(CameraKind.magicLantern.label, contains('Magic Lantern'));
  });
}
