/// Magic Lantern wire codec tests — framing must survive TCP chunking.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_booth/camera/adapters/magic_lantern_protocol.dart';

void main() {
  group('MessageFramer', () {
    test('splits complete newline-framed messages', () {
      final framer = MessageFramer(0x0A);
      final msgs = framer.addChunk(utf8.encode('{"id":1}\n{"id":2}\n'));
      expect(msgs, ['{"id":1}', '{"id":2}']);
    });

    test('retains partial messages across chunks', () {
      final framer = MessageFramer(0x0A);
      expect(framer.addChunk(utf8.encode('{"id":')), isEmpty);
      expect(framer.addChunk(utf8.encode('3,"a":"b"}\n')),
          ['{"id":3,"a":"b"}']);
    });

    test('empty frames between consecutive delimiters are ignored', () {
      final framer = MessageFramer(0x0A);
      expect(framer.addChunk(utf8.encode('\n{"id":4}\n\n')), ['{"id":4}']);
    });

    test('message split byte-by-byte still reassembles', () {
      final framer = MessageFramer(0x0A);
      final full = utf8.encode('{"hello":"world"}\n');
      final out = <String>[];
      for (final b in full) {
        out.addAll(framer.addChunk([b]));
      }
      expect(out, ['{"hello":"world"}']);
    });
  });

  group('JpegStreamDeframer', () {
    /// Build a real JPEG and wrap it in ML-style SOI..EOI framing markers.
    Uint8List lvFrame(int seed, {int w = 64, int h = 48}) {
      final image = img.Image(width: w, height: h);
      img.fill(image, color: img.ColorUint8.rgb(seed, seed, seed));
      return img.encodeJpg(image, quality: 50);
    }

    test('extracts a whole frame from one chunk', () {
      final deframer = JpegStreamDeframer(
          startMarker: [0xAA, 0xAA], endMarker: [0xBB, 0xBB]);
      final jpeg = lvFrame(10);
      final frames = deframer
          .addChunk([0xAA, 0xAA, ...jpeg, 0xBB, 0xBB]);
      expect(frames, hasLength(1));
      // Extracted payload must still be a decodable JPEG (markers stripped).
      expect(img.decodeJpg(frames.single), isNotNull);
    });

    test('handles start marker split across chunks', () {
      final deframer = JpegStreamDeframer(
          startMarker: [0xAA, 0xAA], endMarker: [0xBB, 0xBB]);
      final jpeg = lvFrame(20);
      expect(deframer.addChunk([0x00, 0xAA]), isEmpty); // partial marker
      final frames = deframer.addChunk([0xAA, ...jpeg, 0xBB, 0xBB]);
      expect(frames, hasLength(1));
      expect(img.decodeJpg(frames.single), isNotNull);
    });

    test('handles end marker split across chunks', () {
      final deframer = JpegStreamDeframer(
          startMarker: [0xAA, 0xAA], endMarker: [0xBB, 0xBB]);
      final jpeg = lvFrame(30);
      expect(deframer.addChunk([0xAA, 0xAA, ...jpeg, 0xBB]), isEmpty);
      final frames = deframer.addChunk([0xBB]);
      expect(frames, hasLength(1));
      expect(img.decodeJpg(frames.single), isNotNull);
    });

    test('yields multiple frames from one chunk and drops leading garbage',
        () {
      final deframer = JpegStreamDeframer(
          startMarker: [0xAA, 0xAA], endMarker: [0xBB, 0xBB]);
      final a = lvFrame(40);
      final b = lvFrame(50);
      final frames = deframer.addChunk([
        0x77, 0x77, // junk before first marker
        0xAA, 0xAA, ...a, 0xBB, 0xBB,
        0xAA, 0xAA, ...b, 0xBB, 0xBB,
      ]);
      expect(frames, hasLength(2));
      expect(img.decodeJpg(frames[0]), isNotNull);
      expect(img.decodeJpg(frames[1]), isNotNull);
    });
  });

  group('MagicLanternProtocol defaults', () {
    test('is const-constructible with sane defaults', () {
      const p = MagicLanternProtocol();
      expect(p.port, greaterThan(0));
      expect(p.commandDelimiter, 0x0A);
      expect(p.triggerExpression, isNotEmpty);
    });
  });
}
