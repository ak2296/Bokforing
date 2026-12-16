import 'package:bokforing/domain/balances.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/result_report.dart';
import 'package:bokforing/domain/stock_count.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:flutter_test/flutter_test.dart';

OpeningBalances _opening(int stockKr) => OpeningBalances('2026-01-01', [
      BalanceEntry(id: 'l', kind: BalanceKind.stock, name: 'Lager', amount: Money(stockKr * 100)),
      if (stockKr == 0) const BalanceEntry(id: 'b', kind: BalanceKind.bank, name: 'Bank', amount: Money(1000000)),
    ]);

ClosingStock _count(String date, int kr, {bool skipped = false, bool r97 = false}) =>
    ClosingStock(date, rows: [StockRow('Vara', 1, Money(kr * 100))], skipped: skipped, reserve97: r97);

void main() {
  test('the first year changes the entered opening stock; the next year starts from that count', () {
    final c = stockChanges(_opening(1000), [_count('2026-12-31', 800), _count('2027-12-31', 900)]);
    expect(c.map((x) => (x.date, x.amount.ore)), [('2026-12-31', -20000), ('2027-12-31', 10000)]);
  });

  test('no count or a count of the same value books nothing', () {
    expect(stockChanges(_opening(1000), const []), isEmpty);
    expect(stockChanges(_opening(1000), [_count('2026-12-31', 1000)]), isEmpty);
  });

  test('a skipped year books nothing and the stock in the books stays as it was', () {
    final c = stockChanges(_opening(1000), [_count('2026-12-31', 5, skipped: true), _count('2027-12-31', 700)]);
    expect(c.map((x) => (x.date, x.amount.ore)), [('2027-12-31', -30000)]);
  });

  test('with no opening stock the first count is all new stock', () {
    expect(stockChanges(_opening(0), [_count('2026-12-31', 400)]).single.amount, const Money(40000));
  });

  test('97 percent of the cost price', () {
    expect(_count('2026-12-31', 1000, r97: true).value, const Money(97000));
    expect(_count('2026-12-31', 1000, skipped: true).value, Money.zero);
  });

  test('the year ends run from the opening date to the year we are in', () {
    expect(yearEnds('2025-01-01', DateTime(2026, 12, 17)), ['2025-12-31', '2026-12-31']);
    expect(yearEnds('2025-07-01', DateTime(2026, 12, 17)), ['2026-06-30', '2027-06-30']);
    expect(yearEnds('2026-01-01', DateTime(2025, 5, 1)), isEmpty);
  });

  test('closing counts are saved and read back', () {
    final back = ClosingStock.decodeAll(ClosingStock.encodeAll([_count('2026-12-31', 1000, r97: true), _count('2027-12-31', 5, skipped: true)]));
    expect(back.length, 2);
    expect(back.first.reserve97, isTrue);
    expect(back.first.rows.single.name, 'Vara');
    expect(back.last.skipped, isTrue);
  });

  test('a larger stock is 1460 debit and 4960 credit, a smaller one the reverse', () {
    for (final (delta, debit) in [(5000, 1460), (-5000, 4960)]) {
      final v = SieExport.vouchers(
          fromIso: '2026-01-01', toIso: '2026-12-31', sales: const [], invoices: const [], stock: [StockChange('2026-12-31', Money(delta))]);
      expect(v.single.series, 'I');
      expect(v.single.date, '2026-12-31');
      final d = v.single.lines.firstWhere((l) => l.debit.ore > 0);
      expect(d.account, debit);
      expect(v.single.lines.fold(0, (s, l) => s + l.debit.ore - l.credit.ore), 0);
    }
  });

  test('the report result equals the ledger result and the balance sheet balances', () {
    const inv = Invoice(
        invoiceDate: '2026-03-05', supplier: 'Grossisten', total: Money(12500), vatTotal: Money(2500), costType: 'varuinkop', paid: true,
        meta: RecordMeta(source: RecordSource.manual));
    final stock = stockChanges(_opening(1000), [_count('2026-12-31', 800)]);
    final report = ResultReport.build(
        title: '2026', fromIso: '2026-01-01', toIso: '2026-12-31', sales: const [], invoices: [inv], stock: stock);
    // Purchases 100 kr, stock down by 200 kr: cost 300 kr.
    expect(report.stockChange, const Money(-20000));
    expect(report.totalCosts, const Money(30000));
    final ledger = Ledger.of(SieExport.vouchers(
        fromIso: '2026-01-01', toIso: '2026-12-31', sales: const [], invoices: [inv], stock: stock));
    expect(ledger.result, report.result);
    final sheet = BalanceSheet.build(_opening(1000), ledger, '2026-12-31');
    expect(sheet.balances, isTrue);
    // The stock on the balance sheet is the counted value, 800 kr.
    expect(sheet.assetRows.firstWhere((r) => r.label == 'Varulager').amount, const Money(80000));
  });
}
