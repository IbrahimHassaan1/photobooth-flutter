/// Branded photo strip composition (FR-13).
///
/// Pure Dart via package:image so it runs headless in tests and off the UI
/// isolate if needed. No fonts/assets required: branding is drawn as shapes.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

class StripTemplate {
  StripTemplate({
    this.name = 'Classic Strip',
    this.cellWidth = 600,
    this.margin = 36,
    this.gap = 24,
    img.ColorUint8? accent,
    img.ColorUint8? background,
  })  : accent = accent ?? img.ColorUint8.rgb(33, 150, 243),
        background = background ?? img.ColorUint8.rgb(245, 245, 245);

  final String name;
  final int cellWidth;
  final int margin;
  final int gap;

  /// Brand accent color (drawn as a footer bar + frame ticks).
  final img.ColorUint8 accent;
  final img.ColorUint8 background;
}

class StripRenderer {
  const StripRenderer();

  /// Compose [photoBytes] (JPEG/PNG) vertically into a branded strip PNG.
  /// Photos are letterboxed into equal cells; aspect ratios are preserved.
  Uint8List render(List<Uint8List> photoBytes, StripTemplate template) {
    final images =
        photoBytes.map(img.decodeImage).whereType<img.Image>().toList();
    if (images.isEmpty) {
      throw ArgumentError('strip requires at least one decodable photo');
    }

    const cellAspect = 4 / 3; // landscape cells, classic strip look
    final cellHeight = (template.cellWidth / cellAspect).round();
    const footerHeight = 48;
    final totalHeight = template.margin * 2 +
        images.length * cellHeight +
        (images.length - 1) * template.gap +
        footerHeight;

    final strip = img.Image(
      width: template.cellWidth + template.margin * 2,
      height: totalHeight,
    );
    img.fill(strip, color: template.background);

    var y = template.margin;
    for (final photo in images) {
      _letterboxInto(
        strip,
        photo,
        x: template.margin,
        y: y,
        w: template.cellWidth,
        h: cellHeight,
      );
      img.drawRect(
        strip,
        x1: template.margin,
        y1: y,
        x2: template.margin + template.cellWidth - 1,
        y2: y + cellHeight - 1,
        color: template.accent,
        thickness: 2,
      );
      y += cellHeight + template.gap;
    }

    // Footer brand block: accent bar + "perforation" ticks.
    final footerTop = totalHeight - footerHeight + 8;
    img.fillRect(
      strip,
      x1: template.margin,
      y1: footerTop,
      x2: template.margin + template.cellWidth,
      y2: footerTop + 24,
      color: template.accent,
    );
    for (var i = 0; i < 4; i++) {
      final tickX =
          template.margin + 18 + i * ((template.cellWidth - 36) ~/ 3);
      img.fillCircle(
        strip,
        x: tickX,
        y: footerTop + 12,
        radius: 4,
        color: template.background,
      );
    }

    return img.encodePng(strip);
  }

  void _letterboxInto(
    img.Image dst,
    img.Image src, {
    required int x,
    required int y,
    required int w,
    required int h,
  }) {
    final scale =
        (w / src.width).clamp(0.0, h / src.height).toDouble();
    final dw = (src.width * scale).round();
    final dh = (src.height * scale).round();
    final ox = x + (w - dw) ~/ 2;
    final oy = y + (h - dh) ~/ 2;
    final resized = img.copyResize(src, width: dw, height: dh);
    img.compositeImage(dst, resized, dstX: ox, dstY: oy);
  }
}
