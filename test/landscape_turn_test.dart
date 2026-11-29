import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/ocr/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lines across the page; [angle] 180 is text standing on its head.
OcrResult _page({required double angle, bool sideways = false}) {
  final lines = [
    for (var i = 0; i < 12; i++)
      OcrLine('Periodens försäljning rad $i   1 234,00',
          sideways ? OcrBox(i * 20.0, 0, i * 20.0 + 16, 400) : OcrBox(0, i * 20.0, 400, i * 20.0 + 16),
          angle: angle),
  ];
  return OcrResult(text: lines.map((l) => l.text).join('\n'), blocks: [for (final l in lines) OcrBlock(l.text, l.box, [l])]);
}

void main() {
  test('a landscape photo: of the two quarter turns, the one that is not upside down is kept', () {
    final first = _page(angle: 90, sideways: true);
    final headDown = _page(angle: 180);
    final upright = _page(angle: 0);
    expect(OcrService.pickTurn(first, [headDown, upright], upsideDown: false), 1);
    expect(OcrService.pickTurn(first, [upright, headDown], upsideDown: false), 0);
  });

  test('a paper upside down is turned only when it then runs the right way', () {
    final first = _page(angle: 180);
    expect(OcrService.pickTurn(first, [_page(angle: 0)], upsideDown: true), 0);
    expect(OcrService.pickTurn(first, [_page(angle: 180)], upsideDown: true), isNull);
  });
}
