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

  test('the count is due in the last week of the year, until it is counted or left out', () {
    expect(stockCountDue(DateTime(2026, 12, 24), '2026-01-01', const []), isNull);
    expect(stockCountDue(DateTime(2026, 12, 25), '2026-01-01', const []), '2026-12-31');
    expect(stockCountDue(DateTime(2026, 12, 31), '2026-01-01', const []), '2026-12-31');
    expect(stockCountDue(DateTime(2026, 12, 28), '2026-01-01', [_count('2026-12-31', 5)]), isNull);
    expect(stockCountDue(DateTime(2026, 12, 28), '2026-01-01', [_count('2026-12-31', 5, skipped: true)]), isNull);
    expect(stockCountDue(DateTime(2026, 6, 28), '2025-07-01', const []), '2026-06-30');
  });

  test('the SIE file holds the stock voucher as the standard asks', () {
    const profile = BusinessProfile(name: 'Exempel AB', orgNumber: '556000-0167', address: 'Storgatan 1');
    final text = SieExport.build(
        profile: profile, fromIso: '2026-01-01', toIso: '2026-12-31', yearStartIso: '2026-01-01', yearEndIso: '2026-12-31',
        sales: const [], invoices: const [], stock: [const StockChange('2026-12-31', Money(20000)), const StockChange('2027-12-31', Money(-5050))]);
    final lines = text.split('\r\n');
    expect(lines, contains('#KONTO 1460 "Lager av handelsvaror"'));
    expect(lines, contains('#KONTO 4960 "Förändring av lager av handelsvaror"'));
    final i = lines.indexOf('#VER I 1 20261231 "Förändring av varulager"');
    expect(i, greaterThan(0));
    expect(lines.sublist(i + 1, i + 5), ['{', '   #TRANS 1460 {} 200.00', '   #TRANS 4960 {} -200.00', '}']);
    // 2027 is outside the file's year.
    expect(text.contains('20271231'), isFalse);
    // PC8 turns the letters into single bytes.
    expect(SieExport.encode('Förändring').length, 'Förändring'.length);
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
