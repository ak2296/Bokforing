import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InvoiceDraft _read(String t) => const InvoiceParser().parse(OcrResult.fromPlainText(t));

void main() {
  setUpAll(sqfliteFfiInit);

  // Made-up papers: the same two dates in four layouts.
  const papers = {
    'one row': 'Fakturadatum: 2026-10-01   Förfallodatum: 2026-10-31\nAtt betala 1 000,00 kr\n',
    'due first': 'Förfallodatum 2026-10-31\nFakturadatum 2026-10-01\nAtt betala 1 000,00 kr\n',
    'header row': 'Fakturadatum   Förfallodatum\n2026-10-01   2026-10-31\nAtt betala 1 000,00 kr\n',
    'english': 'Invoice date: 2026-10-01\nDue date: 2026-10-31\nTotal 1 000,00 kr\n',
    'datum and förfallodatum': 'Datum 2026-10-01\nFörfallodatum 2026-10-31\nAtt betala 1 000,00 kr\n',
  };
  for (final e in papers.entries) {
    test('both dates are read apart: ${e.key}', () {
      final d = _read(e.value);
      expect(d.date.value, '2026-10-01');
      expect(d.dueDate.value, '2026-10-31');
    });
  }

  test('an expense counts on its due date, else on its own date', () {
    Invoice inv(String? due) => Invoice(
          invoiceDate: '2026-10-01',
          dueDate: due,
          total: Money.kr(100),
          vatTotal: Money.kr(20),
          meta: const RecordMeta(source: RecordSource.manual),
        );
    expect(inv('2026-10-31').bookingDate, '2026-10-31');
    expect(inv(null).bookingDate, '2026-10-01');
    expect(inv('').bookingDate, '2026-10-01');
  });

  test('Historik and Senaste registreringar show an invoice on its due date, like Utgifter', () async {
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    Invoice inv(String no, String? due) => Invoice(
          invoiceDate: '2026-10-01',
          dueDate: due,
          supplier: 'Leverantör $no',
          invoiceNumber: no,
          total: Money.kr(100),
          vatTotal: Money.kr(20),
          meta: const RecordMeta(source: RecordSource.manual),
        );
    await repo.saveInvoice(inv('1', '2026-11-05'));
    await repo.saveInvoice(inv('2', null));
    final byTitle = {for (final r in await repo.recentRegistrations()) r.title: r.date};
    expect(byTitle['Leverantör 1'], '2026-11-05');
    expect(byTitle['Leverantör 2'], '2026-10-01');
    expect((await repo.invoicesBetween('2026-11-01', '2026-11-30')).single.invoiceNumber, '1');
    await repo.db.close();
  });
}
