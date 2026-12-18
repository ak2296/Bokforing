import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bokforing/domain/bank_check.dart';
import 'package:bokforing/domain/bank_match.dart';
import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/pay_method.dart';
import 'package:bokforing/domain/report_period.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/export/redovisar_package.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/bank_match_store.dart';
import 'package:bokforing/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _meta = RecordMeta(source: RecordSource.manual);

DailySales _day(String date, int card) => DailySales(
      businessDate: date,
      reportedTotal: Money.kr(card),
      items: [SalesItem(categoryName: 'Mat', vat: VatRate.twelve, amount: Money.kr(card))],
      card: Money.kr(card),
      cash: Money.zero,
      meta: _meta,
    );

BankRow _bank(String date, num kr) => BankRow(date: date, text: 'x', amount: Money((kr * 100).round()));

Invoice _receipt(int kr, String date) => Invoice(
      id: 1,
      invoiceDate: date,
      supplier: 'Test AB',
      total: Money.kr(kr),
      vatTotal: Money.zero,
      paid: true,
      paidDate: date,
      payMethod: PayMethod.bank,
      meta: _meta,
    );

void main() {
  final today = DateTime(2026, 12, 20);

  String why(List<DailySales> sales, List<BankRow> rows) {
    final l = ZBankMatcher.matchZ(sales, rows, today: today).single;
    return BankCheckNotes.z(l, rows, fileFrom: '2026-11-01', fileTo: '2026-12-15');
  }

  test('a deposit with a fee over 6 % says how far off it is', () {
    final n = why([_day('2026-11-08', 1000)], [_bank('2026-11-10', 900)]);
    expect(n, contains('lägre'));
    expect(n, contains('6 %'));
    expect(n, contains('10,0 %'));
  });

  test('a deposit above the takings says the Z-report may be wrong', () {
    final n = why([_day('2026-11-08', 1000)], [_bank('2026-11-10', 1001)]);
    expect(n, contains('högre'));
  });

  test('no deposit at all, and a file that ends too early, are told apart', () {
    expect(why([_day('2026-11-08', 1000)], [_bank('2026-11-10', -50)]), contains('Inga insättningar'));
    final l = ZBankMatcher.matchZ([_day('2026-12-10', 1000)], [_bank('2026-12-11', -50)], today: today).single;
    expect(BankCheckNotes.z(l, [_bank('2026-12-11', -50)], fileFrom: '2026-12-01', fileTo: '2026-12-11'), contains('slutar'));
  });

  test('a receipt with no payment of that amount names the nearest payment', () {
    final n = BankCheckNotes.invoice(_receipt(500, '2026-11-08'), [_bank('2026-11-08', -480)], fileFrom: '2026-11-01', fileTo: '2026-11-30');
    expect(n, contains('Ingen utbetalning'));
    expect(n, contains('Närmast'));
  });

  test('the same amount on a date too far away is explained', () {
    final n = BankCheckNotes.invoice(_receipt(500, '2026-11-08'), [_bank('2026-11-28', -500)], fileFrom: '2026-11-01', fileTo: '2026-11-30');
    expect(n, contains('exakt'));
    expect(n, contains('för långt'));
  });

  test('the answer survives being saved and read back', () {
    final r = BankCheckResult(
      readAt: '2026-12-17',
      from: '2026-11-01',
      to: '2026-11-30',
      z: [ZCheckLine(const ['2026-11-08'], Money.kr(1000), false, false, null, Money.zero, 'varför')],
      invoices: [InvoiceCheckLine(7, 'Test AB', '2026-11-08', Money.kr(500), true, '')],
      games: [GameCheckLine('Svenska Spel 1', '2026-11-09', Money.kr(100), false, 'nära')],
    );
    final back = BankCheckResult.fromJson(jsonDecode(r.toJson()) as Map)!;
    expect(back.z.single.note, 'varför');
    expect(back.z.single.matched, isFalse);
    expect(back.invoices.single.found, isTrue);
    expect(back.games.single.title, 'Svenska Spel 1');
    expect(back.to, '2026-11-30');
  });

  test('a file the owner attaches goes into the package ZIP and the readme', () async {
    final d = PackageData(
        ReportPeriod.containing(PeriodKind.month, DateTime(2026, 11, 1), 1), const BusinessProfile(name: 'Test AB', orgNumber: '5560000167', address: '', postCode: '', city: ''), null, const [], false);
    d.attachments.add(('bank_november.csv', Uint8List.fromList(utf8.encode('datum;belopp\n'))));
    final zip = ZipDecoder().decodeBytes(await zipPackage(d, readme: packageReadme(d)));
    expect(zip.files.map((f) => f.name), contains('${d.folderName}/bank_november.csv'));
    expect(packageReadme(d), contains('bank_november.csv (bifogad av ägaren)'));
  });

  test('an approved day stays found, and taking the approval back makes it not found again', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    await setBankApproval(repo, days: ['2026-12-31'], ids: [3], ok: true);
    var f = await loadBankMatch(repo);
    expect(f.z['2026-12-31'], isTrue);
    expect(f.invoices[3], isTrue);
    expect((await loadBankApprovals(repo)).days, {'2026-12-31'});
    await setBankApproval(repo, days: ['2026-12-31'], ok: false);
    f = await loadBankMatch(repo);
    expect(f.z['2026-12-31'], isFalse);
    expect((await loadBankApprovals(repo)).days, isEmpty);
    await repo.db.close();
  });

  test('a file where nothing is found counts as the wrong file', () {
    final miss = ZCheckLine(const ['2026-11-08'], Money.kr(1000), false, false, null, Money.zero, 'x');
    final wait = ZCheckLine(const ['2026-11-30'], Money.kr(1000), false, true, null, Money.zero, 'x');
    BankCheckResult r(List<ZCheckLine> z) => BankCheckResult(readAt: '', from: '', to: '', z: z);
    expect(r([miss]).nothingFound, isTrue);
    expect(r([wait]).nothingFound, isFalse);
    expect(r(const []).nothingFound, isFalse);
  });
}
