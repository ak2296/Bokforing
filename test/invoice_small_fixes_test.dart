import 'package:bokforing/domain/own_invoice.dart';
import 'package:bokforing/domain/classifier.dart';
import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDraft _read(String t) => const InvoiceParser().parse(OcrResult.fromPlainText(t));

void main() {
  test('VAT printed apart from its heading is found when it is exactly the VAT of the total', () {
    final d = _read('''
ELBOLAGET
Fakturadatum: 2026-10-01
Belopp att betala:   838,76 kr
Oss tillhanda senast:   2026-10-28
Summa momspliktigt   Moms 25%
Fakturering   67101 kr   167,75 kr
''');
    expect(d.total.value, Money(83876));
    expect(d.vatTotal.value, Money(16775));
    expect(d.dueDate.value, '2026-10-28');
  });

  test('"393.00-kr" is 393,00, not minus', () {
    final d = _read('''
Försäkringsbolaget
Faktura
Ej momspliktigt belopp   -0.25 kr
Momspliktigt belopp   393.00-kr
Moms 25%   98.25 kr
Belopp att betala   491.00 kr
''');
    expect(d.total.value, Money(49100));
    expect(d.vatTotal.value, Money(9825));
    expect(d.notes.join(' '), isNot(contains('-393')));
  });

  test('"-l 535.08": the l is the leading 1', () {
    expect(OcrResult.cleanOcrText('GRAND TOTAL FEES: -l 535.08'), 'GRAND TOTAL FEES: -1 535.08');
  });

  test('invoice date and due date come out in their own fields', () {
    final sk = _read('''
Elhandlaren
FAKTURA
Fakturadatum:   Förfallodag:
2026-10-09   2026-10-27
Totalbelopp att betala   1 203,00 kr
Varav moms   240,43 kr
Exempel AB
Storgatan 1 A   Oss tillhanda 2026-10-27
''');
    expect(sk.date.value, '2026-10-09');
    expect(sk.dueDate.value, '2026-10-27');
    final sm = _read('''
A-kassan
Utskriftsdag
2026-10-12
Period   Förfallodatum   Belopp
Oktober 2026   2026-10-31   159,00 kr
November 2026   2026-11-30   159,00 kr
''');
    expect(sm.date.value, '2026-10-12');
    expect(sm.dueDate.value, '2026-10-31');
  });

  test("a statement with the owner's name and org number at the top: the owner is not the supplier", () {
    final d = const InvoiceParser(ownName: 'Exempel restaurang & pizzeria', ownOrgNumber: '556000-0175').parse(OcrResult.fromPlainText('''
EXempel pub o pizzerta
Storgatan REGISTRATION NUMBER
5560000175
Monthly Financial statement
PERIOD: 2026-10-01 - 2026-10-31
GRAND TOTAL FEES: -l 535.08
'''));
    expect(d.supplier.value ?? '', isNot(contains('pizzer')));
    expect(d.ownNameQuestion, isNull);
  });

  test("a card company's fee statement is a cost without moms, never the owner's sale", () {
    const paper = '''
Exempel pub o pizzeria
REGISTRATION NUMBER 5560000175
Monthly Financial Statement - Debit Note
Debit Note in accordance with Greek Law. Exempted from VAT in accordance with Greek Law
PERIOD: 2026-10-01 - 2026-10-31
GRAND TOTAL FEES: -1 535,08
MasterCard 183 300,50 1 577 -922,06
TOTAL -304 942,51 5 -6,00
GRAND TOTAL FEES -1 535,08
VIVABANK BANKING S.A.
Issued on 2026-10-31
''';
    final d = const InvoiceParser(ownName: 'Exempel pub o pizzeria', ownOrgNumber: '556000-0175').parse(OcrResult.fromPlainText(paper));
    expect(const DocumentClassifier().classify(paper).type, DocumentType.invoice);
    expect(const DocumentClassifier().classify(paper).isCertain, isTrue);
    expect(looksOwnInvoice(paper, orgNumber: '556000-0175', ownNames: const ['Exempel pub o pizzeria']), isFalse);
    expect(d.total.value, const Money(153508));
    expect(d.vatTotal.value, Money.zero);
    expect(d.date.value, '2026-10-31');
    expect(d.supplier.value, contains('VIVABANK'));
    expect(d.isCredit, isFalse);
    // The camera may miss a heading: any two of the three still settle the type.
    for (final missed in ['Debit Note', 'Financial Statement', 'GRAND TOTAL FEES']) {
      final c = const DocumentClassifier().classify(paper.replaceAll(missed, ''));
      expect((c.type, c.isCertain), (DocumentType.invoice, true), reason: missed);
    }
  });

  test("the customer's org number row is never the supplier", () {
    final d = _read('''
KONTANTNOTA   1
Fakturanummer   814859
Fakturadatum   2026-11-28
G
Leveransadress
Exempel AB
Storgatan 1
111 11 Staden
Ert OrgnrNAT:   5560000175
Summa   2 116,00
''');
    expect(d.supplier.value ?? '', isNot(contains('Orgnr')));
  });
}
