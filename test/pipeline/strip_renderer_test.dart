/// StripRenderer branded composition (FR-13), headless.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_booth/pipeline/strip_renderer.dart';

Uint8List _jpeg(int w, int h, int shade) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorUint8.rgb(shade, shade, shade));
  return img.encodeJpg(image, quality: 60);
}

void main() {
  const renderer = StripRenderer();
  final template = StripTemplate(cellWidth: 300, margin: 20, gap: 10);

  test('renders a decodable PNG strip for multiple photos', () {
    final out = renderer.render([
      _jpeg(400, 300, 40),
      _jpeg(400, 300, 120),
      _jpeg(400, 300, 200),
    ], template);

    expect(out, isA<Uint8List>());
    final decoded = img.decodePng(out);
    expect(decoded, isNotNull, reason: 'strip must be a valid PNG');

    // Width = cell + 2*margin, independent of photo count.
    expect(decoded!.width, template.cellWidth + template.margin * 2);
    // Height grows with each added cell.
    expect(decoded.height, greaterThan(template.cellWidth));
  });

  test('renders a single-photo strip without error', () {
    final out = renderer.render([_jpeg(640, 480, 90)], template);
    expect(img.decodePng(out), isNotNull);
  });

  test('rejects an empty photo list', () {
    expect(() => renderer.render(const [], template),
        throwsA(isA<ArgumentError>()));
  });

  test('ignores undecodable bytes rather than crashing', () {
    final out = renderer.render([
      Uint8List.fromList([0, 1, 2, 3]),
      _jpeg(200, 150, 70),
    ], template);
    // One decodable photo remains, so a strip is produced.
    expect(img.decodePng(out), isNotNull);
  });

  test('taller than wide for a vertical multi-cell layout', () {
    final out = renderer.render([
      _jpeg(300, 200, 10),
      _jpeg(300, 200, 20),
      _jpeg(300, 200, 30),
      _jpeg(300, 200, 40),
    ], template);
    final decoded = img.decodePng(out)!;
    expect(decoded.height, greaterThan(decoded.width));
  });
}
