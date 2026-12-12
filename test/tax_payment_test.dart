import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/tax_matcher.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

TaxPayment agi({String date = '2026-12-14', int amount = 3253400, int tax = 1384000}) =>
    TaxPayment(kind: TaxPayment.agi, tag: '2026-11', paidDate: date, amount: Money(amount), tax: Money(tax));

void main() {
  setUpAll(sqfliteFfiInit);

  List<SieVoucher> vouchers(List<TaxPayment> pay, {String from = '2026-12-01', String to = '2026-12-31'}) =>
      SieExport.vouchers(fromIso: from, toIso: to, sales: const [], invoices: const [], taxPayments: pay);

  test('AGI payment: the withheld tax and the fee are paid off from the bank', () {
    final v = vouchers([agi()]);
    expect(v, hasLength(1));
    final l = Ledger.of(v);
    expect(l.balances, isTrue);
    expect(l.balanceOf(2710), const Money(1384000));
    expect(l.balanceOf(2731), const Money(1869400));
    expect(l.balanceOf(1930), const Money(-3253400));
  });

  test('moms payment goes against 2650; a refund runs the other way', () {
    final pay = TaxPayment(kind: TaxPayment.moms, tag: '2026-K4', paidDate: '2026-12-10', amount: const Money(500000));
    expect(Ledger.of(vouchers([pay])).balanceOf(2650), const Money(500000));
    expect(Ledger.of(vouchers([pay])).balanceOf(1930), const Money(-500000));
    final back = TaxPayment(kind: TaxPayment.moms, tag: '2026-K4', paidDate: '2026-12-10', amount: const Money(-500000));
    expect(Ledger.of(vouchers([back])).balanceOf(1930), const Money(500000));
  });

  test('a payment outside the period is not in its vouchers', () {
    expect(vouchers([agi(date: '2027-01-12')]), isEmpty);
  });

  test('saved once per kind and period, found by date, removed again', () async {
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    await repo.saveTaxPayment(agi());
    await repo.saveTaxPayment(agi(date: '2026-12-15', amount: 3000000, tax: 1000000));
    final all = await repo.taxPaymentsBetween('2026-01-01', '2026-12-31');
    expect(all, hasLength(1));
    expect(all.single.paidDate, '2026-12-15');
    expect(all.single.tax, const Money(1000000));
    expect((await repo.taxPaymentsOf(TaxPayment.agi)).keys, ['2026-11']);
    await repo.deleteTaxPayment(TaxPayment.agi, '2026-11');
    expect(await repo.taxPayment(TaxPayment.agi, '2026-11'), isNull);
    await repo.db.close();
  });

  test('bank rows match the amount owed, the oldest period first', () {
    const due = [
      TaxDue(kind: 'agi', tag: '2026-10', label: 'AGI okt', amount: Money(3000000), periodEnd: '2026-10-31'),
      TaxDue(kind: 'agi', tag: '2026-11', label: 'AGI nov', amount: Money(3000000), periodEnd: '2026-11-30'),
      TaxDue(kind: 'moms', tag: '2026-K3', label: 'Moms', amount: Money(-120000), periodEnd: '2026-09-30'),
    ];
    final rows = [
      BankRow(date: '2026-11-12', text: 'Skatteverket', amount: const Money(-3000000)),
      BankRow(date: '2026-12-14', text: 'SKATTEVERKET 5678', amount: const Money(-3000000)),
      BankRow(date: '2026-11-20', text: 'Skatteverket', amount: const Money(120000)),
      BankRow(date: '2026-12-01', text: 'Okänd', amount: const Money(-777700)),
    ];
    final m = TaxMatcher.match(rows, due);
    expect(m.map((x) => (x.due.tag, x.row.date, x.sure)).toSet(),
        {('2026-10', '2026-11-12', true), ('2026-11', '2026-12-14', true), ('2026-K3', '2026-11-20', true)});
  });

  test('a payment before the period ended does not match', () {
    const due = [TaxDue(kind: 'agi', tag: '2026-11', label: 'x', amount: Money(100000), periodEnd: '2026-11-30')];
    expect(TaxMatcher.match([BankRow(date: '2026-11-05', text: 'Skatteverket', amount: const Money(-100000))], due), isEmpty);
  });
}
