/// MagicLanternAdapter behavior against a scripted fake ML module
/// (in-memory transport; no hardware, deterministic — Principle III).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_booth/camera/adapters/magic_lantern_adapter.dart';
import 'package:photo_booth/camera/adapters/magic_lantern_protocol.dart';
import 'package:photo_booth/domain/camera_errors.dart';
import 'package:photo_booth/domain/camera_models.dart';

/// In-memory stand-in for the camera-side ML network module: decodes
/// newline-JSON commands and can push replies / streamed JPEGs back.
class FakeMLCamera {
  FakeMLCamera({this.deviceName = 'Canon EOS 60D (ML)'});

  final String deviceName;
  // Broadcast so the same fake camera can serve enumerate()'s ephemeral
  // transport and connect()'s persistent one (real modules use 2 sockets).
  final _out = StreamController<List<int>>.broadcast(); // to adapter

  /// Commands the adapter has sent (decoded).
  final List<Map<String, Object?>> received = [];

  /// Optional hook to override automatic command responses.
  void Function(Map<String, Object?> cmd)? onCommand;

  Map<String, Object?>? Function(Map<String, Object?> cmd)? responder;

  MlTransport transport() => MlTransport(
        connect: () => _out.stream,
        write: (bytes) => _onBytes(bytes),
        close: () async {},
      );

  void _onBytes(List<int> bytes) {
    _inbound.add(bytes);
    for (final msg in _framer.addChunk(bytes)) {
      final cmd = jsonDecode(msg) as Map<String, Object?>;
      received.add(cmd);
      final reply = (responder != null ? responder!(cmd) : null) ??
          _autoReply(cmd);
      if (reply != null) push(reply);
      onCommand?.call(cmd);
    }
  }

  final BytesBuilder _inbound = BytesBuilder();
  final MessageFramer _framer = MessageFramer(0x0A);

  Map<String, Object?>? _autoReply(Map<String, Object?> cmd) {
    final id = cmd['id'];
    if (id == null) return null;
    final expr = cmd['expr'] as String? ?? '';
    if (expr.contains('camera.model')) {
      return {'id': id, 'success': true, 'ret': [deviceName]};
    }
    return {'id': id, 'success': true, 'ret': []};
  }

  /// Push an arbitrary JSON message to the adapter.
  void push(Map<String, Object?> message) {
    _out.add([...utf8.encode(jsonEncode(message)), 0x0A]);
  }

  /// Push a base64 JPEG payload like the module streams captured frames.
  void pushJpeg(Uint8List jpeg) {
    push({'jpeg': base64Encode(jpeg)});
  }

  Future<void> close() => _out.close();
}

Uint8List _jpeg(int seed) {
  final image = img.Image(width: 120, height: 80);
  img.fill(image, color: img.ColorUint8.rgb(seed, seed, seed));
  return img.encodeJpg(image, quality: 60);
}

void main() {
  const protocol = MagicLanternProtocol(host: 'ml-test.local', port: 1234);

  MagicLanternAdapter buildAdapter(
    FakeMLCamera camera, {
    Duration photoWaitTimeout = const Duration(seconds: 5),
  }) =>
      MagicLanternAdapter.testing(
        protocol: protocol,
        transportFactory: (host, port) async => camera.transport(),
        photoWaitTimeout: photoWaitTimeout,
      );

  group('enumerate (reachability probe)', () {
    test('reports the device ONLY when the ML module answers the ping',
        () async {
      final camera = FakeMLCamera();
      final adapter = buildAdapter(camera);
      final devices = await adapter.enumerate();

      expect(devices, hasLength(1));
      expect(devices.single.name, 'Canon EOS 60D (ML)');
      expect(devices.single.kind, CameraKind.magicLantern);
      expect(devices.single.capabilities.supportsCapture, isTrue);
      expect(camera.received, isNotEmpty);
      await adapter.dispose();
      await camera.close();
    });

    test('unreachable camera yields a classified connectionFailed', () async {
      final adapter = MagicLanternAdapter.testing(
        protocol: protocol,
        transportFactory: (host, port) async =>
            throw SocketException('connection refused'),
      );
      await expectLater(
          adapter.enumerate(),
          throwsA(isA<CameraOperationException>().having((e) => e.kind, 'kind',
              CameraFailureKind.connectionFailed)));
      await adapter.dispose();
    });
  });

  group('capture flow', () {
    test('trigger command then streamed JPEG becomes a CapturedPhoto',
        () async {
      final camera = FakeMLCamera();
      final adapter = buildAdapter(camera);
      await adapter.connect('ml-test.local:1234');

      final jpeg = _jpeg(7);
      // The module answers the trigger, then streams the photo seconds later.
      camera.onCommand = (cmd) {
        if ((cmd['expr'] as String).contains('SHUTTER')) {
          Future.delayed(const Duration(milliseconds: 20), () {
            camera.pushJpeg(jpeg);
          });
        }
      };

      final photo = await adapter.capture();
      expect(photo.format, 'jpeg');
      expect(photo.source, 'ML-WiFi');
      expect(photo.bytes, jpeg);
      // Adapter never trusts dimensions (repository re-derives, AC-05).
      expect(photo.width, 0);
      expect(img.decodeJpg(photo.bytes), isNotNull);

      await adapter.dispose();
      await camera.close();
    });

    test('no image within the wait window surfaces a timeout error',
        () async {
      final camera = FakeMLCamera();
      final adapter =
          buildAdapter(camera, photoWaitTimeout: const Duration(milliseconds: 40));
      await adapter.connect('x');

      await expectLater(
          adapter.capture(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.timeout)));
      await adapter.dispose();
      await camera.close();
    });

    test('rejected trigger surfaces captureFailed', () async {
      final camera = FakeMLCamera()
        ..responder = (cmd) => (cmd['expr'] as String).contains('SHUTTER')
            ? {'id': cmd['id'], 'success': false, 'error': 'not ready'}
            : null;
      final adapter = buildAdapter(camera);
      await adapter.connect('x');

      await expectLater(
          adapter.capture(),
          throwsA(isA<CameraOperationException>().having((e) => e.kind, 'kind',
              CameraFailureKind.captureFailed)));
      await adapter.dispose();
      await camera.close();
    });

    test('operations before connect are rejected as illegalState', () async {
      final camera = FakeMLCamera();
      final adapter = buildAdapter(camera);
      await expectLater(
          adapter.capture(),
          throwsA(isA<CameraOperationException>().having(
              (e) => e.kind, 'kind', CameraFailureKind.illegalState)));
      await adapter.dispose();
      await camera.close();
    });
  });

  group('preview + events', () {
    test('streamed JPEGs surface on previewStream while previewing',
        () async {
      final camera = FakeMLCamera();
      final adapter = buildAdapter(camera);
      await adapter.connect('x');
      await adapter.startPreview();

      final frames = <PreviewFrame>[];
      final sub = adapter.previewStream.listen(frames.add);
      camera.pushJpeg(_jpeg(1));
      camera.pushJpeg(_jpeg(2));
      await pumpEventQueue();

      expect(frames, hasLength(2));
      expect(img.decodeJpg(frames.first.jpegBytes), isNotNull);

      await sub.cancel();
      await adapter.dispose();
      await camera.close();
    });

    test('frames are NOT treated as preview when preview is off', () async {
      final camera = FakeMLCamera();
      final adapter = buildAdapter(camera);
      await adapter.connect('x');

      final frames = <PreviewFrame>[];
      final sub = adapter.previewStream.listen(frames.add);
      camera.pushJpeg(_jpeg(1));
      await pumpEventQueue();
      expect(frames, isEmpty); // still consumed as photo bytes only

      await sub.cancel();
      await adapter.dispose();
      await camera.close();
    });

    test('socket close emits deviceRemoved so the manager can recover',
        () async {
      final out = StreamController<List<int>>();
      final adapter = MagicLanternAdapter.testing(
        protocol: protocol,
        transportFactory: (host, port) async => MlTransport(
          connect: () => out.stream,
          write: (_) {},
          close: () async {},
        ),
      );
      final events = <CameraEvent>[];
      final sub = adapter.events.listen(events.add);

      await adapter.connect('x');
      await out.close(); // WiFi link dies
      await pumpEventQueue();

      expect(events, contains(predicate<CameraEvent>(
          (e) => e.kind == CameraEventKind.deviceRemoved)));

      await sub.cancel();
      await adapter.dispose();
    });
  });
}
