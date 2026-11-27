import 'dart:typed_data';

import 'package:bokforing/imaging/preprocess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A 400 x 1000 photo: white, with the lowest 120 rows black.
Uint8List _photo() {
  final image = img.Image(width: 400, height: 1000);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));
  img.fillRect(image, x1: 0, y1: 880, x2: 399, y2: 999, color: img.ColorRgb8(0, 0, 0));
  return img.encodeJpg(image, quality: 95);
}

void main() {
  test('the strip is the bottom of the paper, 720 wide and about a quarter as high', () {
    final strip = img.decodeJpg(paperTail(PaperTail(_photo()))!)!;
    expect(strip.width, 720);
    expect(strip.height, closeTo(720 * 0.26, 3));
    // The 104 source rows of the strip are all inside the black end.
    expect(strip.getPixel(360, strip.height ~/ 2).r, lessThan(40));
    expect(strip.getPixel(360, 2).r, lessThan(40));
  });

  test('with corners, the end is the end of the paper inside them, not of the photo', () {
    // The paper ends at 80 % of the photo, above the black part.
    final strip = img.decodeJpg(paperTail(PaperTail(_photo(), corners: const [0, 0, 1, 0, 1, 0.8, 0, 0.8]))!)!;
    expect(strip.getPixel(360, strip.height ~/ 2).r, greaterThan(215));
  });

  test('a file that is not a picture gives no strip', () {
    expect(paperTail(PaperTail(Uint8List.fromList([1, 2, 3]))), isNull);
  });
}
