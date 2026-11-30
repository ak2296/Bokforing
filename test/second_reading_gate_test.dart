import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/text_merge.dart';
import 'package:flutter_test/flutter_test.dart';

OcrResult _read(List<(String, double?)> lines) => OcrResult(
      text: lines.map((l) => l.$1).join('\n'),
      blocks: [
        OcrBlock(lines.map((l) => l.$1).join('\n'), const OcrBox(0, 0, 400, 400), [
          for (final (i, (t, c)) in lines.indexed) OcrLine(t, OcrBox(0, i * 20.0, 300, i * 20.0 + 16), confidence: c),
        ]),
      ],
    );

void main() {
  // Text as a turned photo of a thermal Z-report read it on the phone: garbled, with
  // fewer rows, so it could look as if it had fewer doubts.
  final garbled = _read([('TiCe restaurang & pizer1a', 0.52), ('Kuntantu (3) 183,00', 0.48), ('Kart (132) 18 100,00', 0.5)]);
  final first = _read([('Exempel restaurang & pizzeria', 0.91), ('Kontanter (3) 183,00', 0.9), ('Kort (132) 18 106,00', 0.88)]);
  int fewerRowsWin(OcrResult r) => r.lines.length;

  test('a second reading ML Kit is less sure of never replaces the first', () {
    expect(TextMerge.notLessSure(garbled, first), isFalse);
    final (text, _) = TextMerge.bestPages([first, first], [[garbled], []], (r) => r, fewerRowsWin);
    expect(text.text, isNot(contains('TiCe')));
  });

  test('a second reading about as sure can still win', () {
    final straight = _read([('Exempel restaurang & pizzeria', 0.9), ('Kort (132) 18 106,00', 0.9)]);
    expect(TextMerge.notLessSure(straight, first), isTrue);
  });

  test('without confidences the old rule stands', () {
    final none = _read([('a', null)]);
    expect(TextMerge.notLessSure(none, first), isTrue);
  });
}
