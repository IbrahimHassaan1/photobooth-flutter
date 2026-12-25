/// Operator settings persistence (FR-14).
///
/// Stored as JSON in the app-data folder (Windows: %APPDATA%). Photos stay in
/// a configurable directory, local by default (NFR-05).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../domain/camera_models.dart';
import '../camera/adapters/magic_lantern_protocol.dart';
import '../pipeline/booth_controller.dart';

class AppSettings extends ChangeNotifier {
  AppSettings._(this._file, this._values);

  final File _file;
  Map<String, Object?> _values;

  static const _defaults = <String, Object?>{
    'adapter': 'webcam', // first boot prefers the path that can work without SDK
    'countdownSeconds': 3,
    'shotCount': 3,
    'enablePhotoStrip': true,
    'useMockDevices': false,
    'mlHost': '192.168.0.1', // Magic Lantern WiFi camera target
    'mlPort': 49152,
  };

  static Future<AppSettings> load({String? overridePath}) async {
    final file = File(overridePath ??
        p.join(
            Platform.environment['APPDATA'] ?? Directory.systemTemp.path,
            'PhotoBooth',
            'settings.json'));
    Map<String, Object?> values = Map.of(_defaults);
    try {
      if (await file.exists()) {
        values = {...values, ...jsonDecode(await file.readAsString())
            as Map<String, Object?>};
      }
    } on Object {
      // Corrupt settings fall back to defaults; never block launch (AC-01).
    }
    return AppSettings._(file, values);
  }

  CameraKind get adapterKind {
    final name = _values['adapter'];
    return CameraKind.values.firstWhere(
      (k) => k.name == name,
      orElse: () => CameraKind.webcam,
    );
  }

  bool get useMockDevices => _values['useMockDevices'] == true;

  /// Connection target for the Magic Lantern WiFi path (FR-14).
  String get mlHost => (_values['mlHost'] as String?) ?? '192.168.0.1';
  int get mlPort => (_values['mlPort'] as num?)?.toInt() ?? 49152;

  MagicLanternProtocol get magicLanternProtocol => MagicLanternProtocol(
        host: mlHost,
        port: mlPort,
      );

  int get countdownSeconds => (_values['countdownSeconds'] as num).toInt();
  int get shotCount => (_values['shotCount'] as num).toInt();
  bool get enablePhotoStrip => _values['enablePhotoStrip'] == true;

  String get photosDir =>
      (_values['photosDir'] as String?) ?? _defaultPhotosDir();

  BoothConfig get boothConfig => BoothConfig(
        countdownSeconds: countdownSeconds,
        shotCount: shotCount,
        enablePhotoStrip: enablePhotoStrip,
      );

  Future<void> setAdapterKind(CameraKind kind) =>
      _persist({'adapter': kind.name});

  Future<void> setCountdownSeconds(int seconds) => _persist({
        'countdownSeconds': seconds.clamp(1, 30),
      });

  Future<void> setShotCount(int shots) =>
      _persist({'shotCount': shots.clamp(1, 8)});

  Future<void> setEnablePhotoStrip(bool enabled) =>
      _persist({'enablePhotoStrip': enabled});

  Future<void> setUseMockDevices(bool enabled) =>
      _persist({'useMockDevices': enabled});

  Future<void> setPhotosDir(String dir) => _persist({'photosDir': dir});

  Future<void> setMlHost(String host) => _persist({'mlHost': host});
  Future<void> setMlPort(int port) => _persist({'mlPort': port});

  Future<void> _persist(Map<String, Object?> changes) async {
    _values = {..._values, ...changes};
    notifyListeners();
    try {
      await _file.parent.create(recursive: true);
      await _file.writeAsString(jsonEncode(_values));
    } on FileSystemException {
      // Settings still apply for this run; persistence failure is non-fatal.
    }
  }
}

String _defaultPhotosDir() {
  final base = Platform.isWindows
      ? (Platform.environment['PUBLIC'] ?? 'C:\\Users\\Public')
      : p.join(Platform.environment['HOME'] ?? Directory.systemTemp.path, 'Pictures');
  return p.join(base, 'PhotoBooth');
}
