import 'dart:typed_data';

import 'package:bokforing/imaging/preprocess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('a transparent PDF page becomes white, its text stays dark', () {
    final page = img.Image(width: 20, height: 10, numChannels: 4)..clear(img.ColorRgba8(0, 0, 0, 0));
    page.setPixelRgba(5, 5, 0, 0, 0, 255);
    final out = img.decodeJpg(onWhiteJpeg(img.encodePng(page))!)!;
    expect(out.getPixel(15, 2).r, greaterThan(240));
    expect(out.getPixel(5, 5).r, lessThan(60));
  });

  test('a file that is not a picture gives null', () {
    expect(onWhiteJpeg(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
