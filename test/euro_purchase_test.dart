import 'package:bokforing/domain/cost_types.dart';
import 'package:bokforing/domain/euro.dart';
import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/report_period.dart';
import 'package:bokforing/export/moms_xml.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an English euro invoice: supplier, whole number, amounts', () {
    final d = const InvoiceParser().parse(OcrResult.fromPlainText(_english));
    expect(looksLikeEuro(_english), true);
    expect(looksLikeEuro('Summa 22,50 euro'), true);
    expect(d.supplier.value, 'Example Software, Limited');
    expect(d.invoiceNumber.value, 'ABCD1234-00012345');
    expect(d.total.value?.ore, 2250);
    expect(d.vatTotal.value?.ore, 450);
    expect(d.date.value, '2026-10-31');
  });

  test('a euro paper is recognised, an IBAN note is not', () {
    expect(looksLikeEuro('Total €22.50'), isTrue);
    expect(looksLikeEuro('Amount due 18,00 EUR'), isTrue);
    expect(looksLikeEuro('Att betala 250,00 kr\nBetalning i EUR till IBAN'), isFalse);
  });

  test('the Riksbank answer gives the latest rate and its bank day', () {
    final r = parseEuroRate('[{"date":"2026-10-29","value":10.9},{"date":"2026-10-30","value":10.978}]');
    expect(r, (rate: 10.978, date: '2026-10-30'));
    expect(parseEuroRate(''), isNull);
    expect(parseEuroRate('[]'), isNull);
  });

  test('an EU service gives boxes 21, 30 and 48 and nothing extra to pay', () {
    final invoice = Invoice(
      invoiceDate: '2026-10-31',
      supplier: 'Example Software Ltd',
      total: const Money(100000),
      vatTotal: Money.zero,
      euPurchase: 'service:2500',
      paid: true,
      meta: const RecordMeta(source: RecordSource.manual),
    );
    final ledger = Ledger.of(SieExport.vouchers(
        fromIso: '2026-10-01', toIso: '2026-10-31', sales: const [], invoices: [invoice], online: const []));
    final v = VatReturn.fromLedger(
        ledger, ReportPeriod.containing(PeriodKind.month, DateTime(2026, 10, 1), 1), '556000-0000');
    expect((v.box(21), v.box(30), v.box(48), v.toPay), (1000, 250, 250, 0));
    // The cost stays in its own type; base and contra cancel.
    expect(ledger.balanceOf(CostType.other.account), invoice.total);
    expect(ledger.balanceOf(4535) + ledger.balanceOf(4599), Money.zero);
  });
}

/// The layout of an English invoice in euro, with invented names and numbers.
const _english = '''
Invoice
Invoice number ABCD1234-00012345
Date of issue October 31, 2026
Date due October 31, 2026
Example Software, Limited                         Bill to
1 Example Street                                  Ditt Företag
Dublin                                            Exempelgatan 1
Ireland
€22.50 due October 31, 2026
Description                    Qty    Unit price    Tax    Amount
Example Pro                    1      €18.00        25%    €18.00
Subtotal                                                   €18.00
Total excluding tax                                        €18.00
VAT - Sweden (25% on €18.00)                               €4.50
Total                                                      €22.50
Amount due                                                 €22.50
''';
