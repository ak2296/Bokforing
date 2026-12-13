import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/data/tax_due_finder.dart';
import 'package:bokforing/domain/dates.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/notify/reminders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  group('when a tax reminder fires', () {
    final due = DateTime(2027, 2, 12);
    test('3 days before and on the day, at 09:00', () {
      expect(Reminders.taxTimes(due, 3, DateTime(2027, 1, 1)), [DateTime(2027, 2, 9, 9), DateTime(2027, 2, 12, 9)]);
    });
    test('only those still ahead', () {
      expect(Reminders.taxTimes(due, 3, DateTime(2027, 2, 10)), [DateTime(2027, 2, 12, 9)]);
      expect(Reminders.taxTimes(due, 3, DateTime(2027, 2, 12, 10)), isEmpty);
    });
    test('0 days before gives one reminder', () {
      expect(Reminders.taxTimes(due, 0, DateTime(2027, 1, 1)), [DateTime(2027, 2, 12, 9)]);
    });
  });

  test('open taxes carry their last day, and marking one as paid removes it', () async {
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    final now = DateTime(2026, 12, 20);
    final lastMonth = DateTime(2026, 11, 25);
    await repo.savePayslip(Payslip(
        employeeName: 'Anna Exempel',
        personnummer: '198202252386',
        payoutDate: SwedishDates.iso(lastMonth),
        gross: const Money(2850000),
        employerFee: const Money(895400),
        tax: const Money(640000),
        meta: const RecordMeta(source: RecordSource.manual)));
    await repo.saveProfile(const BusinessProfile(name: 'Exempel AB', orgNumber: '556000-0167'));
    await repo.saveDailySales(DailySales(
        businessDate: '2026-11-10',
        reportedTotal: const Money(1000000),
        items: [SalesItem(categoryName: 'Mat', vat: VatRate.twelve, amount: const Money(1000000))],
        meta: const RecordMeta(source: RecordSource.manual)));

    var dues = await openTaxDues(repo, SwedishDates.iso(now.subtract(const Duration(days: 120))), SwedishDates.iso(now));
    final agi = dues.where((d) => d.kind == TaxPayment.agi).single;
    expect(agi.tag, '2026-11');
    expect(agi.dueDate, '2026-12-14'); // the 12th is a Saturday
    final moms = dues.where((d) => d.kind == TaxPayment.moms).toList();
    expect(moms.map((d) => d.dueDate), contains('2027-01-18')); // November: the 17th is a Sunday

    await repo.saveTaxPayment(const TaxPayment(kind: TaxPayment.agi, tag: '2026-11', paidDate: '2026-12-11', amount: Money(1535400), tax: Money(640000)));
    dues = await openTaxDues(repo, SwedishDates.iso(now.subtract(const Duration(days: 120))), SwedishDates.iso(now));
    expect(dues.where((d) => d.kind == TaxPayment.agi), isEmpty);
    await repo.db.close();
  });
}
