import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/report_period.dart';
import 'package:bokforing/domain/tax_dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime? due(PeriodKind k, DateTime end, {CompanyForm? form}) => vatDueDate(k, end, form: form);

  test('month: the 12th of the second month after, the 17th in January and August', () {
    expect(due(PeriodKind.month, DateTime(2026, 12, 31)), DateTime(2027, 2, 12));
    expect(due(PeriodKind.month, DateTime(2026, 11, 30)), DateTime(2027, 1, 18)); // the 17th is a Sunday
    expect(due(PeriodKind.month, DateTime(2026, 6, 30)), DateTime(2026, 8, 17));
    expect(due(PeriodKind.month, DateTime(2026, 3, 31)), DateTime(2026, 5, 12));
  });

  test('quarter: Skatteverket\'s own example, January to March is due 12 May', () {
    expect(due(PeriodKind.quarter, DateTime(2026, 3, 31)), DateTime(2026, 5, 12));
    expect(due(PeriodKind.quarter, DateTime(2026, 6, 30)), DateTime(2026, 8, 17));
    expect(due(PeriodKind.quarter, DateTime(2026, 9, 30)), DateTime(2026, 11, 12));
    expect(due(PeriodKind.quarter, DateTime(2026, 12, 31)), DateTime(2027, 2, 12));
  });

  test('a weekend moves to Monday', () {
    // 12 July 2026 is a Sunday (month: May 2026).
    expect(due(PeriodKind.month, DateTime(2026, 5, 31)), DateTime(2026, 7, 13));
    // 12 Nov 2027 is a Friday, 17 Aug 2027 a Tuesday.
    expect(due(PeriodKind.quarter, DateTime(2027, 9, 30)), DateTime(2027, 11, 12));
    expect(due(PeriodKind.quarter, DateTime(2027, 6, 30)), DateTime(2027, 8, 17));
  });

  test('year: enskild firma 12 May; aktiebolag by the year end', () {
    expect(due(PeriodKind.year, DateTime(2026, 12, 31), form: CompanyForm.enskildFirma), DateTime(2027, 5, 12));
    expect(due(PeriodKind.year, DateTime(2026, 12, 31), form: CompanyForm.aktiebolag), DateTime(2027, 8, 17));
    expect(due(PeriodKind.year, DateTime(2026, 4, 30), form: CompanyForm.aktiebolag), DateTime(2026, 12, 14)); // the 12th is a Saturday
    expect(due(PeriodKind.year, DateTime(2026, 6, 30), form: CompanyForm.aktiebolag), DateTime(2027, 1, 18));
    expect(due(PeriodKind.year, DateTime(2026, 8, 31), form: CompanyForm.aktiebolag), DateTime(2027, 4, 12));
  });

  test('half-year has no rule', () => expect(due(PeriodKind.half, DateTime(2026, 6, 30)), isNull));
}
