import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/pay_method.dart';
import 'package:bokforing/domain/text_patterns.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wholesale receipt with 25 % and 6 % goods, as a phone read it (made-up shop):
/// the total was struck over and read as "22001l", the 6 % row came out dirty.
const _receipt = '''
Grossisten AB
BAKVERK RUSTIK X2
325857 lx 109,00   109,00 I
FRUKT X6
106028   1x 75,00   75,00 I
AGG 30-P
556223   1x 65,00   65,00 I
GURKA MINI
73100   1x 69,00   69,00 I
RABATT GURKA
696979   15,00   15,00-I
PARFYM
409751   1x 419,00   419,00 A
44 TOTALT ( INKL MOMS )   22001l
KONTANTER   730,00
VAXEL   8,00
MOMS-kod   Exkl Moms   MOMS
A 25,00   335.20   83.80
I 6,00:!   285,85   17.15
*TOTALT (EXKL MOMS)   621.05
MOMS-belopp   100.95
TOTALT ANTAL SALDA ARTIKLAR -   5
MOMS Punkt: 21/11/2026 18:05
''';

void main() {
  test('two VAT rates with both sums printed: both rates and the real total', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(_receipt));
    expect(d.total.value, const Money(72200));
    // The total could not be read, so it is shown to be checked.
    expect(d.total.confidence, Confidence.medium);
    expect(d.vatTotal.value, const Money(10095));
    expect([for (final l in d.vatLines) '${l.rate.basisPoints} ${l.vat.ore} ${l.net!.ore}'], ['2500 8380 33520', '600 1715 28585']);
  });

  test('cash with change ("VAXEL" without dots) suggests Kontant', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(_receipt));
    expect(d.payment?.method, PayMethod.cash);
  });

  test('with only one of the two sums printed, the rule does not force a computed total', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(_receipt.replaceAll('*TOTALT (EXKL MOMS)   621.05', '')));
    expect(d.total.note ?? '', isNot(contains('enligt momstabellen')));
  });
}
