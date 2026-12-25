/// Wire codec for the Magic Lantern TCP JSON protocol.
///
/// ML network modules (e.g. the wifi remote-shooting integrations) speak
/// newline-delimited JSON commands evaluated through the camera's Lua engine,
/// and optionally stream live-view JPEGs delimited by byte markers. Exact
/// framing varies between ML builds/modules, so every constant here is
/// configurable via [MagicLanternProtocol] and injected by settings — the app
/// never hard-codes one guessed variant (constitution: capability-gated
/// claims, verify on hardware).
library;

import 'dart:convert';
import 'dart:typed_data';

/// Connection + protocol parameters for the ML network path (FR-14 exposed).
///
/// The deployed body is an EOS 60D, which has no built-in WiFi; host/port are
/// therefore operator-supplied rather than assumed to be the camera's own AP.
class MagicLanternProtocol {
  const MagicLanternProtocol({
    this.host = '192.168.0.1',
    this.port = 49152,
    this.commandDelimiter = 0x0A, // '\n' framed JSON commands
    this.liveViewStart = const [0xFF, 0xD8], // SOI (JPEG start)
    this.liveViewEnd = const [0xFF, 0xD9], // EOI (JPEG end)
    this.triggerExpression = 'press("SHUTTER_1");release("SHUTTER_1")',
    this.enableLiveViewExpression = 'return lv.start()',
    this.disableLiveViewExpression = 'return lv.stop()',
    this.connectTimeout = const Duration(seconds: 8),
    this.commandTimeout = const Duration(seconds: 10),
  });

  final String host;
  final int port;
  final int commandDelimiter;
  final List<int> liveViewStart;
  final List<int> liveViewEnd;

  /// Lua expression evaluated on the camera to fire the shutter.
  final String triggerExpression;

  /// Lua expressions that start/stop live-view streaming on the module.
  final String enableLiveViewExpression;
  final String disableLiveViewExpression;

  final Duration connectTimeout;
  final Duration commandTimeout;
}

/// Splits a byte stream into complete delimited JSON messages and re-encodes
/// outbound ones. Pure + synchronous so it is trivially unit-testable.
class MessageFramer {
  MessageFramer(this.delimiter);

  final int delimiter;
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  /// Feed raw socket chunks; returns every complete message payload
  /// (delimiter excluded). Partial messages are retained for the next chunk.
  List<String> addChunk(List<int> chunk) {
    _buffer.add(chunk);
    final bytes = _buffer.toBytes();
    final messages = <String>[];
    var start = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] == delimiter) {
        if (i > start) {
          messages.add(utf8.decode(bytes.sublist(start, i), allowMalformed: true));
        }
        start = i + 1;
      }
    }
    // Keep only the unterminated remainder.
    _buffer.clear();
    if (start < bytes.length) _buffer.add(bytes.sublist(start));
    return messages;
  }

  /// Encode an outbound map as a framed message string (no delimiter).
  static String encodeMessage(Map<String, Object?> message) =>
      jsonEncode(message);
}

/// Extracts whole JPEG frames from a live-view byte stream that surrounds each
/// frame with [startMarker] .. [endMarker]. Handles markers split across TCP
/// chunks. Frames are returned WITHOUT re-adding the markers.
class JpegStreamDeframer {
  JpegStreamDeframer({
    required List<int> startMarker,
    required List<int> endMarker,
  })  : _start = startMarker,
        _end = endMarker;

  final List<int> _start;
  final List<int> _end;
  final BytesBuilder _pending = BytesBuilder(copy: false);
  bool _inFrame = false;

  List<Uint8List> addChunk(List<int> chunk) {
    _pending.add(chunk);
    final frames = <Uint8List>[];
    var bytes = _pending.toBytes();

    while (true) {
      if (!_inFrame) {
        final idx = _indexOf(bytes, _start, 0);
        if (idx == -1) {
          // Keep the longest possible partial-marker tail.
          bytes = _tail(bytes, _start.length - 1);
          break;
        }
        bytes = bytes.sublist(idx + _start.length);
        _inFrame = true;
      }
      final endIdx = _indexOf(bytes, _end, 0);
      if (endIdx == -1) break; // frame still incomplete
      frames.add(Uint8List.fromList(bytes.sublist(0, endIdx)));
      bytes = bytes.sublist(endIdx + _end.length);
      _inFrame = false;
    }

    _pending.clear();
    _pending.add(bytes);
    return frames;
  }

  static int _indexOf(List<int> haystack, List<int> needle, int from) {
    outer:
    for (var i = from; i <= haystack.length - needle.length; i++) {
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static Uint8List _tail(List<int> bytes, int maxLen) {
    if (bytes.length <= maxLen) return Uint8List.fromList(bytes);
    return Uint8List.fromList(bytes.sublist(bytes.length - maxLen));
  }
}
