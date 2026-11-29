import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/pay_method.dart';
import 'package:flutter_test/flutter_test.dart';

PayMethod? _method(String text) => const InvoiceParser().parse(OcrResult.fromPlainText(text)).payment?.method;

void main() {
  test('a creased receipt paid in cash: "tottaget Kontant", "ter Kontant -6,00"', () {
    const receipt = '''
Butiken
Datum: 2026-10-15
Tomback, 15-buteljs
B1501   10 * 28,00   280,00
Tota]   4 954,00 kr
Moms%   Moms   Netto Totalt
25,00   990,80   3963,20   4954,00
[otalt   990,80 3963,20   4954,00
4960,00
tottaget Kontant
ter   Kontant   -6,00
''';
    expect(_method(receipt), PayMethod.cash);
  });

  test('a kontantnota that says "Betalning med kort" was paid by card', () {
    const note = '''
KONTANTNOTA   1
Fakturanummer   814859
Fakturadatum   2026-11-28
Grossisten
Summa   2 116,00
Betalning med kort
Mottaget SEK 2 116,00
Tilbaka: SEK 0,00
''';
    expect(_method(note), PayMethod.bank);
  });
}
