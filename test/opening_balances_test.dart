import 'dart:convert';

import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/balances_store.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/data/year_ledger.dart';
import 'package:bokforing/domain/balances.dart';
import 'package:bokforing/domain/cash_summary.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/sie_import.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:bokforing/export/table_export.dart';
import 'package:bokforing/ui/settings/balances_page.dart';
import 'package:bokforing/ui/settings/stock_count_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _file = '''
#FLAGGA 0
#FORMAT PC8
#SIETYP 4
#RAR 0 20260101 20261231
#KONTO 1220 "Inventarier"
#KONTO 1229 "Ackumulerade avskrivningar"
#KONTO 1930 "Företagskonto"
#IB 0 1220 100000.00
#IB 0 1229 -60000.00
#IB 0 1930 50000.00
#IB 0 2081 -20000.00
#IB 0 2440 -12000.00
#UB 0 1930 75000.00
#VER A 1 20261115 "Insättning"
{
   #TRANS 1930 {} 5000.00
   #TRANS 3001 {} -5000.00
}
#VER A 2 20261202 "Senare"
{
   #TRANS 1930 {} 9000.00
}
''';

void main() {
  int of(SieOpening o, int account) => o.entries.firstWhere((e) => e.account == account).amount.ore;

  test('a SIE file gives the balances of the wanted day, without equity and result accounts', () {
    final o = readSieOpening(SieExport.encode(_file), wanted: '2026-12-01');
    expect(o.date, '2026-12-01');
    expect(o.entries.map((e) => e.account), [1220, 1229, 1930, 2440]);
    expect(of(o, 1930), 5500000);
    expect(of(o, 1229), -6000000);
    expect(of(o, 2440), 1200000);
    final sheet = BalanceSheet.build(OpeningBalances(o.date, o.entries), Ledger.of(const []), o.date);
    expect(sheet.assetRows.first.amount, Money.kr(40000), reason: 'write-off nets against the equipment');
    expect(sheet.equityDebtRows.firstWhere((r) => r.label == 'Leverantörsskulder').amount, Money.kr(12000));
    expect(sheet.balances, isTrue);
  });

  test('after the file year the closing balances are used, and UTF-8 is read too', () {
    final o = readSieOpening(utf8.encode(_file), wanted: '2027-01-01');
    expect(o.date, '2027-01-01');
    expect(o.entries.map((e) => e.name), ['Företagskonto']);
    expect(of(o, 1930), 7500000);
    expect(() => readSieOpening(utf8.encode('hej'), wanted: '2026-01-01'), throwsFormatException);
  });

  test('buildings and other receivables have their own lines', () {
    final b = OpeningBalances('2026-01-01', [
      BalanceEntry(id: '1', kind: BalanceKind.building, name: '', amount: Money.kr(900000)),
      BalanceEntry(id: '2', kind: BalanceKind.otherReceivable, name: '', amount: Money.kr(7000)),
    ]);
    final sheet = BalanceSheet.build(b, Ledger.of(const []), b.date);
    expect(sheet.assetRows.map((r) => r.label), ['Byggnader och mark', 'Fordringar']);
    expect(sheet.balances, isTrue);
    expect(BalanceKind.forAccount(1110), BalanceKind.building);
    expect(BalanceKind.forAccount(1630), BalanceKind.otherReceivable);
  });

  test('an asset keeps 20 percent less for each year, nothing after five', () {
    final cost = Money.kr(50000);
    expect(writtenDownValue(cost, 2026, 2026), cost);
    expect(writtenDownValue(cost, 2025, 2026), Money.kr(40000));
    expect(writtenDownValue(cost, 2022, 2026), Money.kr(10000));
    expect(writtenDownValue(cost, 2016, 2026), Money.zero);
  });

  test('counted cash is worked back over deposits, and a deposit moves cash to the bank', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    await saveDeposits(repo, [CashDeposit('2026-11-10', Money.kr(3000))]);
    await saveBalances(
        repo,
        OpeningBalances('2026-11-01', [
          BalanceEntry(
              id: '1', kind: BalanceKind.cash, name: '', amount: Money.kr(2000), counted: Money.kr(2000), countDate: '2026-11-30'),
        ]));
    expect((await loadBalances(repo)).entries.single.amount, Money.kr(5000));
    final ledger = await loadLedgerBetween(repo, '2026-11-01', '2026-11-30');
    expect(ledger.balanceOf(SieExport.bank), Money.kr(3000));
    expect(ledger.vouchers.single.series, 'H');
    final cash = CashSummary.of(const [], const [], deposits: await loadDeposits(repo));
    expect(cash.cashLeft, Money.kr(-3000));
    expect(cash.bankNet, Money.kr(3000));
  });

  testWidgets('the stock list is saved while it is typed, and an imported negative row can be saved', (t) async {
    sqfliteFfiInit();
    late Repository repo;
    await t.runAsync(() async {
      repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
      await saveBalances(repo, OpeningBalances('2026-11-01', [
        BalanceEntry(id: 'sie1229', kind: BalanceKind.asset, account: 1229, name: 'Avskrivningar', amount: Money.kr(-600)),
      ]));
    });
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Future<OpeningBalances> stored() async => (await t.runAsync(() => loadBalances(repo)))!;
    Future<void> show(Widget page) async {
      await t.pumpWidget(AppScope(controller: AppController(repo), child: MaterialApp(key: UniqueKey(), home: page)));
      await settle();
    }

    t.view.physicalSize = const Size(1200, 2400);
    addTearDown(t.view.reset);
    await show(const BalancesPage());
    await t.tap(find.text('Avskrivningar'));
    await settle();
    await t.ensureVisible(find.text('Spara'));
    await t.tap(find.text('Spara'));
    await settle();
    expect((await stored()).entries.single.amount, Money.kr(-600));
    expect((await stored()).entries.single.accountNumber, 1229);

    await show(const StockCountPage(id: 'lager'));
    await t.enterText(find.byType(TextField).at(0), 'Kaffebönor');
    await t.enterText(find.byType(TextField).at(1), '12');
    await t.enterText(find.byType(TextField).at(2), '180,50');
    await settle();
    final stock = (await stored()).entries.firstWhere((e) => e.id == 'lager');
    expect(stock.amount, const Money(216600));
    expect(stockCountTable(stock, '2026-11-01').rows.single.take(2), ['Kaffebönor', '12']);
  });
}
