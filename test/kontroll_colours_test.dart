import 'package:bokforing/data/bank_match_store.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/export/redovisar_package.dart';
import 'package:bokforing/ui/reports/moms_kontroll.dart';
import 'package:flutter_test/flutter_test.dart';

const _meta = RecordMeta(source: RecordSource.manual);

DailySales _day(String date) => DailySales(
      businessDate: date,
      reportedTotal: Money.kr(1000),
      items: const [SalesItem(categoryName: 'Mat', vat: VatRate.twelve, amount: Money(100000))],
      card: Money.kr(1000),
      meta: _meta,
    );

void main() {
  test('missing documents are yellow, fields to fill in violet, wrong figures red', () {
    expect(issueStatus(const ReviewIssue('Z-rapport saknas för 2026-11-03', IssueTarget.none)), CheckStatus.missing);
    expect(issueStatus(const ReviewIssue('Leverantör: fyll i summa', IssueTarget.invoice)), CheckStatus.fill);
    expect(issueStatus(const ReviewIssue('Z-rapport 2026-11-04: raderna skiljer 5,00 kr', IssueTarget.zReport, id: 1)), CheckStatus.wrong);
    expect(issueStatus(const ReviewIssue('Balansräkning (utkast): Saknas: ingående balanser', IssueTarget.balances)), CheckStatus.missing);
    expect(issueStatus(const ReviewIssue('Balansräkning (utkast): Summorna stämmer inte, kontrollera balanserna', IssueTarget.balances)),
        CheckStatus.wrong);
  });

  test('no bank file is yellow, a deposit not found red, all found green', () {
    final sales = [_day('2026-11-02'), _day('2026-11-03')];
    expect(bankCheck(const BankMatchFlags(), sales).$1, CheckStatus.missing);
    expect(bankCheck(const BankMatchFlags(z: {'2026-11-02': true, '2026-11-03': false}), sales).$1, CheckStatus.wrong);
    expect(bankCheck(const BankMatchFlags(z: {'2026-11-02': true}), sales).$1, CheckStatus.missing);
    expect(bankCheck(const BankMatchFlags(z: {'2026-11-02': true, '2026-11-03': true}), sales).$1, CheckStatus.ok);
  });
}
