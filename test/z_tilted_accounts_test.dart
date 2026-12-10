import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Drycka', vat: VatRate.twelve),
  Category(id: 2, name: 'Mat', vat: VatRate.twelve),
  Category(id: 3, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Drycka avhämtning', vat: VatRate.six),
];

void main() {
  test('a tilted photo pairs each name with its own amount, also when most lines carry no measured angle', () {
    // The amounts at the right sit 27 px higher than their names, so by height alone each
    // name is nearer the next row's amount. Short lines carry angle 0 (not measured); the
    // long lines say the page leans 2.5 degrees.
    OcrLine line(String t, double left, double top, double right, {double angle = 0}) =>
        OcrLine(t, OcrBox(left, top, right, top + 25), angle: angle);
    final lines = [
      line('Försäljning per varugrupp exkl returer', 120, 0, 830, angle: -2.5),
      line('Cider', 90, 100, 180),
      line('Drycka', 90, 142, 190),
      line('Mat', 90, 184, 150),
      line('Tobak', 90, 226, 180),
      line('120,00', 780, 73, 885),
      line('56,00', 790, 115, 885),
      line('1 000,00', 740, 157, 885),
      line('600,00', 780, 199, 885),
      line('Försäljning per momsgrupp exkl returer', 120, 300, 830, angle: -2.4),
      line('Kvitton per dag och kassa', 120, 400, 700, angle: -2.6),
    ];
    final ocr = OcrResult(text: '', blocks: [for (final l in lines) OcrBlock(l.text, l.box, [l])]);
    final rows = ocr.rows().map((r) => r.text).toList();
    expect(rows, containsAll(['Cider   120,00', 'Drycka   56,00', 'Mat   1 000,00', 'Tobak   600,00']));
  });

  // Made-up figures. Truth: Drycka 56, Mat 1 120, Öl 2 500, Sprit 400, Tobak 600 and
  // Drycka avhämtning 212, together 4 888. The sales section and the day's total are
  // misread; the account list has a comma read as a space ("200 00") and a lost first
  // figure ("080,00" for 480,00).
  const slip = '''
Z-RAPPORT
2026-12-09 11:00:00
2026-12-09 22:00:00
Perlodens forsaljning   6 888,00
Kort (30)   4 000,00
Kontanter (10)   888,00
Varor (40)   4 888,00
Försäljning per varugrupp exkl returer
Dr'yckd   56,00
Dryckl aviannLO0g   212,00
Nut   120,00
spril   400,00
Tobak   600.0
o!   2 500,00
Kvitton
Försäljningskvitton (40)   4 888,00
Bokföringsunderlag
129998 Avräkningskonto Kort   4 000,00
129999 Avräkningskonto Kontanter   888,00
150001 Försäljning Dychu   -50,00
150002 Försäljning Mut   1 000,00
150004 Försäljning o!   2 000,00
150005 Försäljning spil   320,00
150008 Försäljning Tobak   080,00
150010 Försäljning Dycka uvham   200 00
170001 Moms Diycha   6,00
170002 Moms Mul   120,00
170004 Moms 01   500,00
170005 Moms spriI   80
170010 Moms Dr ychu avtantnng   -12,00
''';

  test('the account list puts the misread rows right and names them by their categories', () {
    final d = ZReportParser(_cats, today: DateTime(2026, 12, 10)).parse(OcrResult.fromPlainText(slip));
    expect(d.total.value, Money.kr(4888));
    final byName = {for (final l in d.lines) l.label: l.amount};
    expect(byName, {
      'Drycka': Money.kr(56),
      'Mat': Money.kr(1120),
      'Öl': Money.kr(2500),
      'Sprit': Money.kr(400),
      'Tobak': Money.kr(600),
      'Drycka avhämtning': Money.kr(212),
    });
    for (final l in d.lines) {
      expect(_cats.firstWhere((c) => c.id == l.categoryId).name, l.label);
    }
  });
}
