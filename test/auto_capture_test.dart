import 'dart:typed_data';

import 'package:bokforing/imaging/auto_capture.dart';
import 'package:bokforing/imaging/preprocess.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';

/// A luminance plane with vertical black and white stripes [width] pixels wide.
Uint8List stripes(int w, int h, int width, {int blur = 0}) {
  final b = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      b[y * w + x] = (x ~/ width).isEven ? 235 : 20;
    }
  }
  // A crude blur: average with the neighbours, [blur] times.
  for (var k = 0; k < blur; k++) {
    final c = Uint8List.fromList(b);
    for (var y = 0; y < h; y++) {
      for (var x = 1; x < w - 1; x++) {
        b[y * w + x] = ((c[y * w + x - 1] + c[y * w + x] * 2 + c[y * w + x + 1]) / 4).round();
      }
    }
  }
  return b;
}

void main() {
  test('sharp print scores higher than the same print blurred; a flat sheet scores 0', () {
    final sharp = centreSharpness(stripes(200, 200, 3), 200, 200, 200);
    final soft = centreSharpness(stripes(200, 200, 3, blur: 3), 200, 200, 200);
    final flat = centreSharpness(Uint8List(200 * 200)..fillRange(0, 200 * 200, 200), 200, 200, 200);
    expect(sharp, greaterThan(soft * 2));
    expect(flat, 0);
  });

  group('autoShutterReady', () {
    bool ready({bool on = true, bool armed = true, bool steady = true, bool busy = false, double sharp = 40, double best = 40}) =>
        autoShutterReady(on: on, armed: armed, steady: steady, busy: busy, sharp: sharp, best: best);

    test('takes the photo when everything holds', () => expect(ready(), isTrue));
    test('never when Auto is off', () => expect(ready(on: false), isFalse));
    test('not again before the view has moved', () => expect(ready(armed: false), isFalse));
    test('not while the document moves', () => expect(ready(steady: false), isFalse));
    test('not while a photo is being made', () => expect(ready(busy: true), isFalse));
    test('not while the focus is still settling (well below the best so far)', () => expect(ready(sharp: 20, best: 40), isFalse));
    test('once the focus has settled (within 15 % of the best)', () => expect(ready(sharp: 36, best: 40), isTrue));
    test('not on a flat or empty view, even if it is the best seen', () => expect(ready(sharp: 3, best: 3), isFalse));
    test('a sharp reading after blurred ones passes at once', () => expect(ready(sharp: 60, best: 60), isTrue));
  });

  group('the sharpest of a burst', () {
    test('a clearly sharp first photo needs no more', () {
      expect(needsMoreFrames(420), isFalse);
      expect(needsMoreFrames(300), isFalse);
      expect(needsMoreFrames(120), isTrue);
    });
    test('one clearly sharper photo wins', () => expect(pickSharpest([100, 380, 150]), 1));
    test('the first is kept unless another is 10 % sharper', () {
      expect(pickSharpest([200, 215, 205]), 0);
      expect(pickSharpest([200, 221]), 1);
    });
    test('when the first is the sharpest, or all are equal or unreadable, it stays', () {
      expect(pickSharpest([300, 100, 120]), 0);
      expect(pickSharpest([100, 100, 100]), 0);
      expect(pickSharpest([0, 0]), 0);
      expect(pickSharpest([250]), 0);
    });
    test('a sharp photo measures higher than the same photo blurred', () {
      final sharp = img.Image(width: 400, height: 400);
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 400; x++) {
          sharp.setPixelRgb(x, y, (x ~/ 3).isEven ? 235 : 20, (x ~/ 3).isEven ? 235 : 20, (x ~/ 3).isEven ? 235 : 20);
        }
      }
      final soft = img.gaussianBlur(img.Image.from(sharp), radius: 3);
      final a = jpegSharpness(Uint8List.fromList(img.encodeJpg(sharp, quality: 92)));
      final b = jpegSharpness(Uint8List.fromList(img.encodeJpg(soft, quality: 92)));
      expect(a, greaterThan(b * 2));
      expect(jpegSharpness(Uint8List.fromList([1, 2, 3])), 0);
    });
  });

  group('enlarging small print', () {
    test('big enough print is left alone', () {
      expect(enlargeFactor(null), isNull);
      expect(enlargeFactor(26), isNull);
      expect(enlargeFactor(40), isNull);
      expect(enlargeFactor(0), isNull);
    });
    test('small print is enlarged towards about 30 px lines', () {
      expect(enlargeFactor(15), 2.0);
      expect(enlargeFactor(20), 1.5);
    });
    test('the factor stays between 1.3 and 3', () {
      expect(enlargeFactor(25), 1.3);
      expect(enlargeFactor(6), 3.0);
    });
  });
}
