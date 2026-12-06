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
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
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
  // One photo, badly read: the sales rows have no names, one sales amount is misread
  // but its row keeps the kronor the moms gives, and one row's amount is lost.
  test('a misread account list still adds up to the day', () {
    const text = '''
Z-RAPPORT
Periodens försäljning   2 200,00
Varor (40)   2 200,00
Försäljning per varugrupp
1   200,00
500,00
300,00
200,00
Bokföringsunderlag
150001 Försäljning Mat   -1   071,43
150004 Försäljning Öl   400,00
150000 Försäljning Vuu   240 1.00
150008 Försäljning Avhumtning   l00,37
170001 Moms Mat   128 57
170004 Moms Öl   100,00
170006 Moms Vin   60,00
170008 Moms Avhumtning   903
''';
    final d = ZReportParser(_cats, today: DateTime(2026, 12, 4)).parse(OcrResult.fromPlainText(text));
    expect({for (final l in d.lines) l.categoryId: l.amount}, {1: Money.kr(1200), 4: Money.kr(500), 6: Money.kr(300), 8: Money.kr(200)});
  });
}
