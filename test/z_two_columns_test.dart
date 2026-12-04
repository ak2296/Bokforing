import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Konfektyr', vat: VatRate.twelve),
  Category(id: 3, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

// A Z-report printed on A4 from the till's web page (shop details changed): sales and
// payments at the left, the account list at the right, row by row at the same height.
const _left = [
  ['Z-rapport', ''],
  ['2026-12-01 11:16', ''],
  ['2026-12-01 22:00', ''],
  ['Periodens försäljning', '7 755.00 kr'],
  ['BETALMETODER', ''],
  ['Kort', '6 548.00 kr'],
  ['Kontanter', '1 207.00 kr'],
  ['Försäljning per varugrupp', ''],
  ['Drycka', '120.00 kr'],
  ['Mat', '1 143.00 kr'],
  ['Öl', '3 410.00 kr'],
  ['Sprit', '566.00 kr'],
  ['Tobak', '849.00 kr'],
  ['Mat avhämtning', '1 240.00 kr'],
  ['Drycka avhämtning', '427.00 kr'],
];
const _right = [
  ['Bokföringsunderlag', ''],
  ['', ''],
  ['', ''],
  ['', ''],
  ['', ''],
  ['129999 Avräkningskonto Kontanter', '1 207.00 kr'],
  ['129998 Avräkningskonto Kort', '6 548.00 kr'],
  ['150001 Försäljning Drycka', '-107.14 kr'],
  ['150002 Försäljning Mat', '-1 020.54 kr'],
  ['150004 Försäljning Öl', '-2 728.00 kr'],
  ['150005 Försäljning Sprit', '-452.80 kr'],
  ['150008 Försäljning Tobak', '-679.20 kr'],
  ['150009 Försäljning Mat avhämtning', '-1 169.81 kr'],
  ['150010 Försäljning Drycka avhämtning', '-402.83 kr'],
  ['170001 Moms Drycka', '-12.86 kr'],
];

OcrResult _page() {
  final lines = <OcrLine>[];
  void add(String t, double x, double y) {
    if (t.isNotEmpty) lines.add(OcrLine(t, OcrBox(x, y, x + t.length * 22, y + 30)));
  }

  for (var i = 0; i < _left.length; i++) {
    final y = 300.0 + i * 55;
    add(_left[i][0], 300, y);
    add(_left[i][1], 1500, y);
    add(_right[i][0], 2100, y);
    add(_right[i][1], 3300, y);
  }
  return OcrResult(
    text: lines.map((l) => l.text).join('\n'),
    blocks: [for (final l in lines) OcrBlock(l.text, l.box, [l])],
    imageWidth: 3600,
    imageHeight: 1300,
  );
}

void main() {
  test('two columns on an A4 print are read one after the other, not row by row', () {
    final d = const ZReportParser(_cats, aliases: {'drycka': 2, 'mat avhämtning': 8, 'drycka avhämtning': 8}).parse(_page());
    expect(d.total.value, const Money(775500));
    expect(d.cash.card.value, const Money(654800));
    expect(d.cash.cash.value, const Money(120700));
    expect(Money.sum([for (final l in d.lines) l.amount]), const Money(775500));
    expect({for (final l in d.lines) l.amount.ore: l.categoryId}, {
      12000: 2, 114300: 1, 341000: 4, 56600: 5, 84900: 3, 124000: 8, 42700: 8,
    });
  });

  test('a thermal slip, names at the left and only amounts at the right, keeps its rows', () {
    const rows = [
      ['Z-RAPPORT', ''], ['2026-12-01 22:00', ''], ['Försäljning per varugrupp', ''],
      ['Mat', '1 143,00'], ['Öl', '3 410,00'], ['Sprit', '566,00'], ['Tobak', '849,00'],
      ['Totalt', '5 968,00'], ['Kort', '5 000,00'], ['Kontant', '968,00'],
    ];
    final lines = <OcrLine>[];
    for (var k = 0; k < 4; k++) {
      // The same slip four times over, so the page has as many lines as an A4 print.
      for (var i = 0; i < rows.length; i++) {
        final y = (k * rows.length + i) * 40.0;
        lines.add(OcrLine(rows[i][0], OcrBox(50, y, 50 + rows[i][0].length * 18, y + 30)));
        if (rows[i][1].isNotEmpty) lines.add(OcrLine(rows[i][1], OcrBox(800, y, 960, y + 30)));
      }
    }
    final ocr = OcrResult(text: '', blocks: [for (final l in lines) OcrBlock(l.text, l.box, [l])]);
    final d = const ZReportParser(_cats).parse(ocr);
    expect(d.cash.card.value, const Money(500000));
    expect(d.lines.firstWhere((l) => l.label == 'Mat').amount, const Money(114300));
  });
}
