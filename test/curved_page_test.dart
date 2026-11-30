import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 3, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Vin', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Cider', vat: VatRate.twentyFive),
];

/// A Z-report photographed on a curved page: the amount column drifts further below its
/// names the further down the page it is, by about a line at the bottom.
OcrResult _curved({double drift = 0.2, bool stacked = false}) {
  const h = 20.0, gap = 30.0;
  final lines = <OcrLine>[];
  var row = 0;
  void label(String t, {String? amount, double extra = 0}) {
    final top = 40 + row * gap;
    lines.add(OcrLine(t, OcrBox(20, top, 20 + t.length * 9.0, top + h)));
    if (amount != null) {
      if (stacked) {
        final below = top + gap;
        lines.add(OcrLine(amount, OcrBox(20, below, 100, below + h)));
        row++;
      } else {
        final down = top + extra;
        lines.add(OcrLine(amount, OcrBox(400, down, 480, down + h)));
      }
    }
    row++;
  }

  label('Z-RAPPORT');
  label('Datum 2026-11-27');
  label('Försäljning per varugrupp');
  const rows = [('Mat', '2 085,00'), ('Tobak', '1 593,00'), ('Öl', '4 874,00'), ('Vin', '267,00'), ('Sprit', '344,00'), ('Cider', '413,00')];
  for (final (i, (n, a)) in rows.indexed) {
    label(n, amount: a, extra: i * drift * gap * 1.4);
  }
  label('Försäljning per momsgrupp');
  label('Periodens försäljning   9 576,00');
  return OcrResult(text: lines.map((l) => l.text).join('\n'), blocks: [for (final l in lines) OcrBlock(l.text, l.box, [l])]);
}

Money? _amount(ZReportDraft d, String name) => d.lines.where((l) => l.label == name).firstOrNull?.amount;

void main() {
  test('on a curved page every amount stays with its own name', () {
    final d = const ZReportParser(_cats).parse(_curved(drift: 0.13));
    expect(_amount(d, 'Mat'), Money.kr(2085));
    expect(_amount(d, 'Tobak'), Money.kr(1593));
    expect(_amount(d, 'Öl'), Money.kr(4874));
    expect(_amount(d, 'Cider'), Money.kr(413));
  });

  test('a stacked layout (amount below its name) reads too', () {
    final ocr = _curved(stacked: true);
    final d = const ZReportParser(_cats).parse(ocr);
    expect(_amount(d, 'Mat'), Money.kr(2085));
    expect(_amount(d, 'Cider'), Money.kr(413));
  });

  test('a straight page reads as before', () {
    final d = const ZReportParser(_cats).parse(_curved(drift: 0));
    expect(_amount(d, 'Vin'), Money.kr(267));
    expect(d.notes.join(' '), isNot(contains('parats ihop')));
  });
}
