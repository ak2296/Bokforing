import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 3, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Vin', vat: VatRate.twentyFive),
];

void main() {
  // A photo with the left edge cut off: the account numbers lose their first figures,
  // the sales rows are paired wrongly, and card and cash are misread.
  test('a cropped account list names rows that add up but are paired wrongly', () {
    const text = '''
Z-RAPPORT
2026-11-20 10:00:00
Periodens försäljning   3 250,00
Kunl anter (3)   880,00
Kul (12)   2 370,00
Försäljning per varugrupp
Uat
1 120,00
Tot.k   1 250,00
630,00
250,00
Bokföringsunderlag
9998 Avrakningskontu Kort   2 37,00
s001 Forsaljning Mat   1 000,00
1 000,00
00t6 Fot sljning Tutuk   504,00
9007 Forsaljing vi   200 00
OC01 Moms Mat   120,00
0C04 Moms Ol   250,00
u06 Mu:s Totuk   126,00
70u07 Muts vi1   50,00
''';
    final d = ZReportParser(_cats, today: DateTime(2026, 12, 4)).parse(OcrResult.fromPlainText(text));
    expect({for (final l in d.lines) l.categoryId: l.amount}, {1: Money.kr(1120), 4: Money.kr(1250), 3: Money.kr(630), 6: Money.kr(250)});
    expect(d.cash.card.value, Money.kr(2370));
    expect(d.cash.cash.value, Money.kr(880));
  });
}
