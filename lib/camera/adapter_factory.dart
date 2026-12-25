/// Chooses a concrete adapter for the selected [CameraKind] and the operator's
/// "use mock devices" preference. This is the single place that decides
/// mock-vs-real, keeping that knowledge out of the UI and the manager
/// (Principle I).
library;

import '../app/settings_store.dart';
import '../domain/camera_adapter.dart';
import '../domain/camera_models.dart';
import 'adapters/canon_adapter.dart';
import 'adapters/magic_lantern_adapter.dart';
import 'adapters/mock_adapter.dart';
import 'adapters/webcam_adapter.dart';

CameraAdapter buildAdapter(CameraKind kind, AppSettings settings) {
  if (settings.useMockDevices) {
    return switch (kind) {
      CameraKind.webcam => mockWebcam(),
      CameraKind.canonEos => mockCanon(),
      CameraKind.magicLantern => mockMagicLantern(),
    };
  }
  return switch (kind) {
    CameraKind.webcam => WebcamAdapter(),
    CameraKind.canonEos => CanonEosAdapter(),
    CameraKind.magicLantern =>
      MagicLanternAdapter(protocol: settings.magicLanternProtocol),
  };
}
