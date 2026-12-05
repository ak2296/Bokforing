import 'package:bokforing/domain/closed_days.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/ui/harvest.dart';
import 'package:flutter_test/flutter_test.dart';

DailySales _day(String date, int kr, {int? reported}) => DailySales(
      businessDate: date,
      reportedTotal: Money.kr(reported ?? kr),
      items: [SalesItem(categoryName: 'Mat', vat: VatRate.twelve, amount: Money.kr(kr))],
      meta: const RecordMeta(source: RecordSource.manual),
    );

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

  test('streak counts back over closed days and waits for today', () {
    final today = DateTime(2026, 12, 5); // a Saturday; Sunday 2026-11-29 closed
    final booked = {'2026-12-04', '2026-12-03', '2026-12-02', '2026-12-01', '2026-11-30', '2026-11-28', '2026-11-26'};
    expect(HarvestProgress.streak(booked, closed, today), 6);
    expect(HarvestProgress.streak({...booked, '2026-12-05'}, closed, today), 7);
    expect(HarvestProgress.streak({}, closed, today), 0);
  });

  test('ready checks for a month', () {
    final sales = [for (final d in open) _day(d, 100)];
    List<(String, bool)> run(List<DailySales> s, DateTime today) => HarvestProgress.readyChecks(
        months: const [(2026, 11)], to: '2026-11-30', sales: s, invoices: const [], closed: closed, today: today);
    expect(run(sales, DateTime(2026, 12, 5)).every((c) => c.$2), isTrue);
    expect(run(sales, DateTime(2026, 11, 30)).first.$2, isFalse);
    final off = [...sales.skip(1), _day(sales.first.businessDate, 100, reported: 120)];
    expect(run(off, DateTime(2026, 12, 5)).where((c) => !c.$2).map((c) => c.$1), ['Z-rapporterna stämmer med raderna']);
    expect(run(sales.skip(1).toList(), DateTime(2026, 12, 5)).where((c) => !c.$2).map((c) => c.$1),
        ['Z-rapport för alla öppna dagar']);
  });

  test('strongest weekday is the best average', () {
    expect(HarvestYearData.strongestWeekday([_day('2026-11-06', 500), _day('2026-11-07', 900), _day('2026-11-14', 50)]),
        'Fredag');
    expect(HarvestYearData.strongestWeekday(const []), isNull);
  });
}
