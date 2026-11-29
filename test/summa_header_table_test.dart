import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// A wholesaler's cash note (kontantnota) as a phone read it (names changed). The
/// sum stands in a table: the column names on one row, the amounts on the rows below,
/// with "Summa" last. The truth: Summa 2 116,00, of it 6 % moms 119,78 and pant 316,98.
const _note = '''
KONTANTNOTA
Fakturanummer   814859
Fakturadatum   2026-11-28
Grossisten
Leveransadress   Exempelbutiken
Storgatan 1
111 11 Staden
Rad Produktnr   Benämning   Antal   Ápris
Rabatt %   VIkt   SummaSEK
102-37962   ÖL Lager 3,5% 24 X 50 CL
7.00   239,90   1679,30 kr
Vikt (KG)   Volym (L)   Netto   Momspl. belopp   Moms 25%   Momspl. belopp   Moms 6%   Antal   Pant   Öresut.   Summa
25%   6%
0,00   84,00   1679,30   0,00   0,00   1 996,28   119,78   7,00   316,98   -0,06   2 116,00
Utdelningsadress   Styrelsens säte   Org-nr
Bankgiro
Betalning med kort
Mottaget SEK 2 116,00
Tilbaka: SEK 0,00
''';

void main() {
  test('"Summa" last in a table header takes the last amount of the rows below it', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(_note));
    expect(d.total.value, Money.kr(2116));
    expect(d.vatTotal.value, Money(11978));
  });

  test('the same table as the phone read it: some headings in one cell, a thousands dot', () {
    final phone = _note.replaceFirst(
        RegExp(r'Vikt \(KG\).*\n25%   6%\n0,00.*\n'),
        'Vikt (KG) Volym (L)   Netto   Momspl. belopp Moms 25%   Momspl. belopp   Moms 6%   Antal   Pant   Öresuti.   Summa\n'
        '25%   6%\n'
        '0,00 84,00   1.679,30   0,00   0,00   1 996,28   119,78   7,00 316.98   -0,06   2 116,00\n');
    expect(phone, isNot(_note));
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(phone));
    expect(d.total.value, Money.kr(2116));
    expect(d.vatTotal.value, Money(11978));
  });

  test('a received cash amount alone is not taken as the sum', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(
        _note.replaceAll(RegExp(r'Vikt \(KG\).*\n25%   6%\n0,00.*\n'), '')));
    expect(d.total.value, isNot(Money.kr(2116)));
  });
}
