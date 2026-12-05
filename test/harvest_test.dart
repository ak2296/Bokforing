import 'package:bokforing/domain/closed_days.dart';
import 'package:bokforing/ui/harvest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // November 2026: 30 days, Sundays (weekday 7) closed: 1, 8, 15, 22, 29.
  const closed = ClosedDays(weekdays: {7});
  final open = {
    for (var d = 1; d <= 30; d++)
      if (DateTime(2026, 11, d).weekday != 7) '2026-11-${d.toString().padLeft(2, '0')}'
  };

  test('progress counts open days of the whole month', () {
    final p = HarvestProgress.of(2026, 11, {'2026-11-02', '2026-11-03'}, closed);
    expect(p.booked, 2);
    expect(p.open, 25);
  });

  test('a closed day with a report counts as booked and open', () {
    final p = HarvestProgress.of(2026, 11, {'2026-11-01'}, closed);
    expect((p.booked, p.open), (1, 26));
  });

  test('month is done only when it has passed and no open day is missing', () {
    final today = DateTime(2026, 12, 5);
    expect(HarvestProgress.monthDone(2026, 11, open, closed, today), isTrue);
    expect(HarvestProgress.monthDone(2026, 11, {...open}..remove('2026-11-30'), closed, today), isFalse);
    expect(HarvestProgress.monthDone(2026, 11, open, closed, DateTime(2026, 11, 30)), isFalse);
    expect(HarvestProgress.monthDone(2026, 11, {}, const ClosedDays(weekdays: {1, 2, 3, 4, 5, 6, 7}), today), isFalse);
  });
}
