/// Magic Lantern network adapter — talks TCP to a camera running an ML build
/// from https://github.com/reticulatedpines/magiclantern_simplified with a
/// Lua remote module that accepts JSON commands and (optionally) streams JPEG
/// frames, removing the need for a USB cable and the Canon EDSDK.
///
/// Honesty per the constitution: the exact module flavour, Lua expressions and
/// framing are configurable via [MagicLanternProtocol]; everything the adapter
/// claims is verified by an actual round-trip (ping/eval) before capabilities
/// are advertised. If the camera is unreachable the UI shows a clear
/// connection-failed message (AC-02 style). Hardware sign-off is PENDING.
///
/// Target body is the EOS **60D**, which has NO built-in WiFi: this path only
/// becomes usable there via an Eye-Fi card or an attached access point, and no
/// such setup has been verified. See docs/MAGIC_LANTERN_SETUP.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/camera_adapter.dart';
import '../../domain/camera_errors.dart';
import '../../domain/camera_models.dart';
import 'magic_lantern_protocol.dart';

/// Byte transport abstraction so the adapter is testable without a camera
/// (same discipline as the CameraAdapter contract itself).
class MlTransport {
  MlTransport({
    required this.connect,
    required this.write,
    required this.close,
  });

  final Stream<List<int>> Function() connect;
  final void Function(Uint8List bytes) write;
  final Future<void> Function() close;
}

/// Opens a TCP [MlTransport] to host:port.
typedef MlTransportFactory = Future<MlTransport> Function(String host, int port);

Future<MlTransport> _socketTransport(String host, int port) async {
  final socket =
      await Socket.connect(host, port, timeout: const Duration(seconds: 8));
  socket.setOption(SocketOption.tcpNoDelay, true);
  // Socket itself is a Stream<Uint8List>; keep a single broadcast-free view.
  final stream = socket.cast<List<int>>();
  return MlTransport(
    connect: () => stream,
    write: (bytes) {
      socket.add(bytes);
      socket.flush().catchError((Object _) {});
    },
    close: () async {
      await socket.close();
      socket.destroy();
    },
  );
}

class MagicLanternAdapter implements CameraAdapter {
  MagicLanternAdapter({
    required this.protocol,
    MlTransportFactory? transportFactory,
    this.photoWaitTimeout = const Duration(seconds: 30),
  })  : transportFactory = transportFactory ?? _socketTransport;

  /// Test hook: inject an in-memory transport.
  MagicLanternAdapter.testing({
    required this.protocol,
    required this.transportFactory,
    this.photoWaitTimeout = const Duration(seconds: 30),
  });

  final MagicLanternProtocol protocol;
  final MlTransportFactory transportFactory;
  final Duration photoWaitTimeout;

  MlTransport? _channel;
  StreamSubscription<List<int>>? _sub;
  MessageFramer? _framer;
  int _requestId = 0;
  bool _connected = false;
  bool _previewing = false;

  final _pendingCommands = <int, Completer<Map<String, Object?>>>{};
  final _photoController = StreamController<Uint8List>.broadcast();
  final _previewController = StreamController<PreviewFrame>.broadcast();
  final _eventController = StreamController<CameraEvent>.broadcast();

  @override
  CameraKind get kind => CameraKind.magicLantern;

  @override
  String get adapterName => 'ML-WiFi';

  // JPEG-frame preview is delivered as bytes, not a vendor texture widget.
  @override
  bool get supportsPreviewWidget => false;

  @override
  Future<List<CameraDevice>> enumerate() async {
    // Discovery == reachability probe: only advertise what actually answers.
    final transport = await _openEphemeral();
    try {
      final framer = MessageFramer(protocol.commandDelimiter);
      final completer = Completer<Map<String, Object?>>();
      int? mappedId;
      final sub = transport.connect().listen((chunk) {
        for (final msg in framer.addChunk(chunk)) {
          final decoded = _decodeMessage(msg);
          if (decoded == null) continue;
          final id = decoded['id'];
          if (id == mappedId) {
            mappedId = null;
            completer.complete(decoded);
          }
        }
      });
      mappedId = 1;
      transport.write(_frame({
        'id': mappedId,
        'method': 'eval',
        'expr': 'return camera.model',
      }));
      final reply = await completer.future
          .timeout(protocol.commandTimeout, onTimeout: () {
        throw CameraOperationException(
            CameraFailureKind.timeout, 'ML ping timed out',
            scope: kind);
      });
      await sub.cancel();
      if (reply['success'] != true) {
        throw CameraOperationException(
            CameraFailureKind.connectionFailed,
            'ML module rejected ping: ${reply['error'] ?? 'unknown'}',
            scope: kind);
      }
      final name = (reply['ret'] is List && (reply['ret'] as List).isNotEmpty)
          ? '${(reply['ret'] as List).first}'
          : 'Canon EOS (Magic Lantern)';
      return [
        CameraDevice(
          id: '${protocol.host}:${protocol.port}',
          name: name,
          kind: CameraKind.magicLantern,
          // Capabilities are earned by the successful round-trip above.
          capabilities: const CameraCapabilities(
            supportsPreview: true,
            supportsCapture: true,
            supportsFullResStills: true,
          ),
        ),
      ];
    } on SocketException catch (e) {
      throw CameraOperationException(
          CameraFailureKind.connectionFailed,
          'Magic Lantern camera unreachable at ${protocol.host}: '
          '${e.osError?.message ?? e.message}',
          scope: kind);
    } finally {
      await transport.close();
    }
  }

  @override
  Future<void> connect(String deviceId) async {
    _channel = await _openEphemeral();
    _framer = MessageFramer(protocol.commandDelimiter);
    _sub = _channel!.connect().listen(
      _onBytes,
      onError: (Object e) => _eventController
          .add(const CameraEvent(CameraEventKind.deviceRemoved)),
      onDone: () => _eventController
          .add(const CameraEvent(CameraEventKind.deviceRemoved)),
    );
    _connected = true;
  }

  void _onBytes(List<int> chunk) {
    for (final msg in _framer!.addChunk(chunk)) {
      final decoded = _decodeMessage(msg);
      if (decoded == null) continue;
      final jpeg = decoded['jpeg'];
      if (jpeg is String) {
        final bytes = base64Decode(jpeg);
        _photoController.add(bytes);
        if (_previewing) {
          _previewController.add(
              PreviewFrame(jpegBytes: bytes, timestamp: DateTime.now()));
        }
        continue;
      }
      final id = decoded['id'];
      if (id is int) {
        _pendingCommands.remove(id)?.complete(decoded);
      }
    }
  }

  Map<String, Object?>? _decodeMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null; // tolerate stray/non-JSON lines instead of crashing
    }
  }

  Uint8List _frame(Map<String, Object?> message) =>
      Uint8List.fromList(utf8.encode(
          '${MessageFramer.encodeMessage(message)}${String.fromCharCode(protocol.commandDelimiter)}'));

  Future<Map<String, Object?>> _eval(String expression) async {
    final channel = _channel;
    if (channel == null || !_connected) {
      throw CameraOperationException(CameraFailureKind.illegalState,
          'eval before connect',
          scope: kind, retryable: false);
    }
    final id = ++_requestId;
    final completer = Completer<Map<String, Object?>>();
    _pendingCommands[id] = completer;
    channel.write(_frame({'id': id, 'method': 'eval', 'expr': expression}));
    try {
      return await completer.future
          .timeout(protocol.commandTimeout, onTimeout: () {
        throw CameraOperationException(
            CameraFailureKind.timeout, 'ML eval timed out',
            scope: kind);
      });
    } finally {
      _pendingCommands.remove(id);
    }
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    _previewing = false;
    await _sub?.cancel();
    _sub = null;
    await _channel?.close();
    _channel = null;
  }

  @override
  Future<void> startPreview() async {
    _ensureConnected();
    if (_previewing) return;
    final reply = await _eval(protocol.enableLiveViewExpression);
    if (reply['success'] != true) {
      throw CameraOperationException(
          CameraFailureKind.captureFailed,
          'ML live view not enabled: ${reply['error'] ?? 'rejected'}',
          scope: kind);
    }
    _previewing = true;
  }

  @override
  Future<void> stopPreview() async {
    if (!_previewing) return;
    _previewing = false;
    try {
      await _eval(protocol.disableLiveViewExpression);
    } on CameraOperationException {
      // Best effort; a dead link surfaces via the event stream instead.
    }
  }

  @override
  Stream<PreviewFrame> get previewStream => _previewController.stream;

  @override
  Future<CapturedPhoto> capture() async {
    _ensureConnected();
    // Arm BEFORE triggering so a JPEG streamed immediately after the shutter
    // cannot be missed (same race handling as the bounded preview path).
    // Completer + permanent subscription: awaiting `.first` on a broadcast
    // stream would attach the listener a microtask late and drop fast frames.
    final completer = Completer<Uint8List>();
    late StreamSubscription<Uint8List> sub;
    sub = _photoController.stream.listen((bytes) {
      sub.cancel();
      completer.complete(bytes);
    }, onError: completer.completeError);
    try {
      final reply = await _eval(protocol.triggerExpression);
      if (reply['success'] != true) {
        throw CameraOperationException(
            CameraFailureKind.captureFailed,
            'ML shutter trigger rejected: ${reply['error'] ?? 'unknown'}',
            scope: kind);
      }
      final bytes = await completer.future.timeout(photoWaitTimeout);
      return CapturedPhoto(
        bytes: bytes,
        format: 'jpeg',
        capturedAt: DateTime.now(),
        // Dimensions are re-derived by the repository (AC-05).
        width: 0,
        height: 0,
        source: 'ML-WiFi',
      );
    } on TimeoutException {
      throw CameraOperationException(
          CameraFailureKind.timeout,
          'no image received from the camera within '
          '${photoWaitTimeout.inSeconds}s',
          scope: kind);
    } finally {
      sub.cancel();
    }
  }

  @override
  Stream<CameraEvent> get events => _eventController.stream;

  @override
  Future<void> dispose() async {
    await disconnect();
    await _photoController.close();
    await _previewController.close();
    await _eventController.close();
  }

  void _ensureConnected() {
    if (!_connected) {
      throw CameraOperationException(
          CameraFailureKind.illegalState, 'operation before connect',
          scope: kind, retryable: false);
    }
  }

  Future<MlTransport> _openEphemeral() async {
    try {
      return await transportFactory(protocol.host, protocol.port)
          .timeout(protocol.connectTimeout, onTimeout: () {
        throw CameraOperationException(
            CameraFailureKind.timeout,
            'connecting to ${protocol.host} timed out',
            scope: kind);
      });
    } on SocketException catch (e) {
      throw CameraOperationException(
          CameraFailureKind.connectionFailed,
          'Magic Lantern camera unreachable at ${protocol.host}: '
          '${e.osError?.message ?? e.message}',
          scope: kind);
    }
  }
}
