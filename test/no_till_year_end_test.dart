import 'package:bokforing/domain/closed_days.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/report_period.dart';
import 'package:bokforing/export/redovisar_package.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('without a cash register no day is missing its Z-report', () {
    final c = ZCoverage.of(year: 2026, month: 10, today: DateTime(2026, 11, 2), scannedDates: {}, closed: const ClosedDays(noTill: true));
    expect(c.missing, isEmpty);
    expect(c.days, 0);
    expect(const ClosedDays(noTill: true).withDate('2026-10-01').noTill, isTrue);
  });

  test('the package that ends the year asks for the closing documents', () {
    PackageData data(PeriodKind kind, DateTime day, int start) =>
        PackageData(ReportPeriod.containing(kind, day, start), const BusinessProfile(), null, [], true);
    expect(data(PeriodKind.month, DateTime(2026, 12, 3), 1).yearEnd, isTrue);
    expect(data(PeriodKind.month, DateTime(2026, 11, 3), 1).yearEnd, isFalse);
    expect(data(PeriodKind.quarter, DateTime(2026, 5, 3), 7).yearEnd, isTrue);
    final body = packageMailBody(data(PeriodKind.year, DateTime(2026, 1, 1), 1), greeting: '', ownerEmail: '');
    expect(body, contains(PackageData.yearEndDocs.first));
  });
}
