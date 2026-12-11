import 'dart:io';

import 'package:bokforing/domain/agi.dart';
import 'package:bokforing/domain/dates.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';

Payslip slip(String name, String pnr, int gross, int fee, int tax) => Payslip(
      employeeName: name,
      personnummer: pnr,
      payoutDate: '2026-11-25',
      gross: Money(gross * 100),
      employerFee: Money(fee * 100),
      tax: Money(tax * 100),
      meta: const RecordMeta(source: RecordSource.manual),
    );

void main() {
  int fee(int gross, int born, [int year = 2026, int month = 11]) => employerFee(Money(gross * 100), birthYear: born, year: year, month: month).ore;

  test('rates by age and month', () {
    expect(fee(28500, 1982), 895470);
    expect(fee(10000, 1958), 102100);
    expect(fee(10000, 1959), 314200);
    expect(fee(10000, 1937), 0);
    expect(fee(30000, 2005), 677350); // 25 000 at 20.81 %, 5 000 at 31.42 %
    expect(fee(10000, 2005, 2026, 3), 314200);
    expect(fee(10000, 2005, 2027, 10), 314200);
    expect(fee(10000, 2002), 314200);
  });

  test('ids', () {
    expect(personnummer12('820225-2386', 2026), '198202252386');
    expect(personnummer12('050225-2386', 2026), '200502252386');
    expect(personnummer12('1234', 2026), isNull);
    expect(employerId('556026-9986', 2026), '165560269986');
  });

  test('file name with the save date', () {
    expect(SwedishDates.datedFileName('momsdeklaration_202611.xml', DateTime(2026, 12, 11)), 'momsdeklaration_202611_2026-12-11.xml');
  });

  test('due date', () {
    AgiReturn r(int y, int m) => AgiReturn(y, m, const []);
    expect(r(2026, 7).dueDate, DateTime(2026, 8, 17));
    expect(r(2026, 11).dueDate, DateTime(2026, 12, 14));
    expect(r(2026, 12).dueDate, DateTime(2027, 1, 18));
  });

  test('adds up per person and writes the file', () {
    // Personnummer from Skatteverket's published example file.
    final r = AgiReturn.fromPayslips(2026, 11, [
      slip('Testperson Ett', '198202252386', 20000, 6284, 4500),
      slip('Testperson Ett', '820225-2386', 8500, 2670, 1900),
      slip('Testperson Två', '198301302397', 31000, 9000, 7440),
    ]);
    expect(r.persons.map((p) => p.gross.ore), [2850000, 3100000]);
    expect(r.persons.map((p) => p.feeDiffers), [false, true]);
    expect(r.totalFee, (895470 + 974020) ~/ 100);
    expect(r.totalTax, 13840);
    final xml = r.toXml(
      employer: '165560269986',
      contact: const AgiContact(name: 'Test <Kontakt>', phone: '08-000000', email: 'test@example.com'),
      numbers: {'198202252386': 1, '198301302397': 2},
      created: DateTime(2026, 12, 1, 9),
    );
    expect(xml, contains('<agd:SummaArbAvgSlf faltkod="487">18694</agd:SummaArbAvgSlf>'));
    expect(xml, contains('Test &lt;Kontakt&gt;'));
    expect(RegExp('<agd:IU>').allMatches(xml).length, 2);
    final out = Platform.environment['AGI_OUT'];
    if (out != null) File(out).writeAsStringSync(xml);
  });
}
