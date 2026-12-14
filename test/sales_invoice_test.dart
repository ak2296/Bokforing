import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/reports.dart';
import 'package:bokforing/domain/result_report.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/export/backup.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Made-up: 1 000 kr + 25 % moms, invoiced in November and paid in December.
const _sale = SalesInvoice(
  invoiceDate: '2026-11-20',
  dueDate: '2026-12-20',
  customer: 'Kund AB',
  invoiceNumber: '1001',
  total: Money(125000),
  vatLines: [InvoiceVatLine(rate: VatRate.twentyFive, vat: Money(25000))],
  paidDate: '2026-12-05',
  meta: RecordMeta(source: RecordSource.manual),
);

void main() {
  test('a sales invoice is income with moms on its date, and money in the bank when paid', () {
    List<SieVoucher> of(String from, String to) =>
        SieExport.vouchers(fromIso: from, toIso: to, sales: const [], invoices: const [], billed: const [_sale]);
    Map<int, int> rows(SieVoucher v) => {for (final r in v.rows) r.account: r.amount.ore};
    final november = of('2026-11-01', '2026-11-30').single;
    expect(rows(november), {1510: 125000, 3001: -100000, 2611: -25000});
    final december = of('2026-12-01', '2026-12-31').single;
    expect(rows(december), {1930: 125000, 1510: -125000});
  });

  test('it counts in the month, the year and the result, and never as a cost', () {
    final month = const ReportGenerator()
        .monthly(year: 2026, month: 11, categories: const [], sales: const [], invoices: const [], billed: const [_sale]);
    expect((month.totalBilled.ore, month.totalAllSales.ore, month.totalOutputVat.ore, month.totalExpenses.ore),
        (125000, 125000, 25000, 0));
    final year = const ReportGenerator().yearly(year: 2026, sales: const [], invoices: const [], billed: const [_sale]);
    expect((year.rows[10].sales.ore, year.rows[10].outputVat.ore), (125000, 25000));
    final result = ResultReport.build(
        title: 'x', fromIso: '2026-11-01', toIso: '2026-11-30', sales: const [], invoices: const [], billed: const [_sale]);
    expect((result.sales.ore, result.result.ore), (100000, 100000));
  });

  test('a sales invoice is saved, seen in the history and survives a backup', () async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    final repo = Repository(db);
    await repo.saveSalesInvoice(_sale);
    expect((await repo.recentRegistrations(limit: 5)).single.typeLabel, 'Försäljningsfaktura');
    final backup = await Backup.collect(db);
    await repo.deleteSalesInvoice((await repo.salesInvoicesBetween('2026-01-01', '2026-12-31')).single.id!);
    await Backup.restore(db, backup);
    final back = (await repo.salesInvoicesBetween('2026-01-01', '2026-12-31')).single;
    expect((back.customer, back.total.ore, back.vatTotal.ore, back.paidDate), ('Kund AB', 125000, 25000, '2026-12-05'));
    await db.close();
  });
}
