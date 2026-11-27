import 'dart:io';

import 'package:bokforing/domain/balances.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/export/cash_report.dart';
import 'package:bokforing/export/pdf_footer.dart';
import 'package:bokforing/export/table_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the logo asset for the report footer is in the app', () async {
    expect(await loadQueeMark(), isNotNull);
  });

  test('sensitive papers and those for an authority carry no Quee mark', () {
    final l = Ledger.of(const []);
    const o = OpeningBalances('2026-01-01', []);
    final plain = [
      vatBasisTable(l, 'x'),
      voucherListTable(l, 'x'),
      generalLedgerTable(l, 'x'),
      trialBalanceTable(l, 'x'),
      incomeStatementTable(l, 'x'),
      balanceSheetTable(BalanceSheet.build(o, l, '2026-12-31')),
      depreciationTable(o),
      loanTable(o),
    ];
    expect([for (final t in plain) if (t.marked) t.title], isEmpty);
    expect(cashReportTable(const [], 'x').marked, isTrue);
    expect(controlTable(const [], 'x').marked, isTrue);
  });

  test('both footers make a PDF', () async {
    const profile = BusinessProfile(name: 'Din restaurang', orgNumber: '556000-0175');
    final dir = Platform.environment['PDF_OUT'];
    for (final (name, table) in [
      ('marked', controlTable(const [('Z-rapport för alla öppna dagar', '30 av 30', 'OK')], 'november 2026')),
      ('plain', loanTable(const OpeningBalances('2026-01-01', []))),
    ]) {
      final bytes = await table.toPdf(profile, createdAt: DateTime(2026, 11, 28));
      expect(bytes.length, greaterThan(1000));
      if (dir != null) File('$dir/$name.pdf').writeAsBytesSync(bytes);
    }
  });
}
