import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/balances_store.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/balances.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/report_period.dart';
import 'package:bokforing/export/redovisar_package.dart';
import 'package:bokforing/export/table_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('the stock list goes with the opening of the year, not every month', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    await saveBalances(repo, const OpeningBalances('2025-12-31', [
      BalanceEntry(id: 'l', kind: BalanceKind.stock, name: 'Lager', amount: Money(100), rows: [StockRow('Mjöl', 1, Money(100))]),
    ]));
    Future<bool> has(int month) async => (await loadPackage(AppController(repo), ReportPeriod.containing(PeriodKind.month, DateTime(2026, month, 1), 1)))
        .items
        .any((i) => i.title == 'Ingående lagerlista' && i.table!.fileName == 'lagerlista_ingaende_2025-12-31');
    expect(await has(1), isTrue);
    expect(await has(11), isFalse);
  });

  const profile = BusinessProfile(name: 'Test AB', orgNumber: '556123-4567', address: '');
  const a = ReportTable(title: 'A', fileName: 'a', headers: ['x', 'y'], rows: [['1', '2']]);
  final many = ReportTable(title: 'B', fileName: 'b', headers: const ['x', 'y'], rows: [for (var i = 0; i < 120; i++) ['$i', '$i']]);

  test('the year end package lists what was unpaid on the last day and the counted cash', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    Invoice inv(String no, String date, {bool paid = false, String? paidDate}) => Invoice(
        invoiceDate: date, supplier: 'Grossisten', invoiceNumber: no, total: Money.kr(100), vatTotal: Money.zero, paid: paid, paidDate: paidDate, meta: const RecordMeta(source: RecordSource.manual));
    await repo.saveInvoice(inv('obetald', '2026-12-20'));
    await repo.saveInvoice(inv('betald-efter', '2026-12-21', paid: true, paidDate: '2027-01-05'));
    await repo.saveInvoice(inv('betald', '2026-12-22', paid: true, paidDate: '2026-12-23'));
    await repo.saveInvoice(inv('nasta-ar', '2027-01-02'));
    await repo.saveInvoice(const Invoice(
        invoiceDate: '2026-12-28', dueDate: '2027-01-10', supplier: 'Grossisten', invoiceNumber: 'forfaller-januari', total: Money(10000), vatTotal: Money.zero, meta: RecordMeta(source: RecordSource.manual)));
    await repo.setSetting(countedCashKey('2026-12-31'), '123450');
    final d = await loadPackage(AppController(repo), ReportPeriod.containing(PeriodKind.month, DateTime(2026, 12, 1), 1));
    final unpaid = d.items.firstWhere((i) => i.id == 'obetalda').table!;
    expect([for (final r in unpaid.rows) r[2]], unorderedEquals(['obetald', 'betald-efter']));
    expect(d.items.firstWhere((i) => i.id == 'raknadkassa').table!.rows.first, ['Räknad', '1234,50']);
    expect(d.yearEndMissing, isNot(contains(PackageData.cashDoc)));
    d.attachedDocs.add(PackageData.yearEndDocs.first);
    expect(d.yearEndMissing, isNot(contains(PackageData.yearEndDocs.first)));
    expect(packageMailBody(d, greeting: '', ownerEmail: ''), isNot(contains(PackageData.yearEndDocs.first)));
    expect(d.items.map((i) => i.id), contains('balans'));
    final november = await loadPackage(AppController(repo), ReportPeriod.containing(PeriodKind.month, DateTime(2026, 11, 1), 1));
    expect(november.items.map((i) => i.id), isNot(contains('balans')));
  });

  test('a short report is one page and a long one takes several', () async {
    expect(await a.pageCount(profile), 1);
    expect(await many.pageCount(profile), greaterThan(1));
  });

  test('several reports become one PDF with all their pages', () async {
    final bytes = await combinedPdf([a, many], profile);
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
