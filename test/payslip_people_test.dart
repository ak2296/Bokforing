import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/payslip_people.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Payslip slip(String date, String name, String pnr, {int gross = 100, Map<String, String> details = const {}}) => Payslip(
      payoutDate: date, employeeName: name, personnummer: pnr, gross: Money(gross), employerFee: const Money(0),
      tax: const Money(0), details: details, meta: const RecordMeta(source: RecordSource.manual));

  test('one person per personnummer or name, latest amounts, number and address kept', () {
    final people = payslipPeople([
      slip('2026-09-25', 'Bo Prov', '850505-0000'),
      slip('2026-10-25', 'Anna Exempel', '19900101-0000', details: {'anstnr': '12', 'skattesats': '30'}),
      slip('2026-11-25', 'anna exempel ', '', gross: 200),
      slip('2026-11-25', '', ''),
    ]);
    expect([for (final p in people) p.employeeName], ['anna exempel', 'Bo Prov']);
    expect((people.first.gross.ore, people.first.personnummer), (200, '19900101-0000'));
    expect(people.first.details, {'anstnr': '12'});
  });
}
