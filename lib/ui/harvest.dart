import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../domain/closed_days.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/reports.dart';
import 'app_icons.dart';
import 'incomplete_page.dart';
import 'theme.dart';
import 'widgets/blur_overlay.dart';

// HARVEST: the small reward layer. Everything lives in this file. Other files use
// it only on lines marked "HARVEST":
//   dashboard_page.dart    the month-done check, the "no bills waiting" note,
//                          the year in review (and
//                          its fold-out under Jämför år), and the bills pill label
//   sales_page.dart        the day dots in the hero corner (via SummaryHero.corner)
//   unpaid_page.dart       the badge when there is nothing left to pay
//   moms_kontroll.dart     the "Klar för Skatteverket" meter on the Moms tab
//   moms_file_page.dart    the coins dialog after the moms file is saved or shared
//   result_view.dart       the folder dialog after the SIE file is saved or shared
//   package_page.dart      the parcel dialog after the Redovisarpaket is saved or sent
//   z_review_page.dart     the month's progress in the message after saving
//   review_common.dart     the extra text parameter of showSaved
//   hints_page.dart        the "learned" line at the top of Inlärda fält
// To remove it all: undo those lines, delete this file and test/harvest_test.dart.

/// The reckoning behind the reward layer.
class HarvestProgress {
  /// True when every open day of a month that has passed has a Z-report.
  static bool monthDone(int year, int month, Set<String> scanned, ClosedDays closed, DateTime today) {
    if (DateTime(year, month + 1).isAfter(today)) return false;
    final c = ZCoverage.of(year: year, month: month, today: today, scannedDates: scanned, closed: closed);
    return c.scanned > 0 && c.missing.isEmpty;
  }

  /// Open days in a row with a Z-report, counted back from today (or from
  /// yesterday while today has none yet). Closed days neither count nor break it.
  static int streak(Set<String> scanned, ClosedDays closed, DateTime today) {
    var day = DateTime(today.year, today.month, today.day);
    if (!scanned.contains(SwedishDates.iso(day))) day = DateTime(day.year, day.month, day.day - 1);
    var n = 0;
    for (var i = 0; i < 62; i++, day = DateTime(day.year, day.month, day.day - 1)) {
      if (scanned.contains(SwedishDates.iso(day))) {
        n++;
      } else if (!closed.isClosed(day)) {
        break;
      }
    }
    return n;
  }

  /// The checks behind "Klar för Skatteverket" for a period, each with whether it holds.
  static List<(String, bool)> readyChecks({
    required List<(int, int)> months,
    required String to,
    required List<DailySales> sales,
    required List<Invoice> invoices,
    required ClosedDays closed,
    required DateTime today,
  }) {
    final end = SwedishDates.parseIso(to);
    final scanned = {for (final s in sales) s.businessDate};
    final allDays = months.every((m) =>
        ZCoverage.of(year: m.$1, month: m.$2, today: today, scannedDates: scanned, closed: closed).missing.isEmpty);
    return [
      ('Perioden är slut', end != null && end.isBefore(DateTime(today.year, today.month, today.day))),
      if (!closed.noTill) ...[
        ('Z-rapport för alla öppna dagar', scanned.isNotEmpty && allDays),
        ('Z-rapporterna stämmer med raderna', !sales.any((s) => !s.reportedTotal.isZero && !s.difference.isZero)),
      ],
      ('Fakturorna är ifyllda', !invoices.any((i) => i.isIncomplete)),
    ];
  }
}

/// The text added to "Registreringen har sparats" after a Z-report: how far
/// that month has come. Empty when it cannot be read.
Future<String> harvestSavedLine(AppController c, String date) async {
  final d = SwedishDates.parseIso(date);
  if (d == null) return '';
  try {
    final key = SwedishDates.monthKey(d.year, d.month);
    final days = await c.repo.dailySalesBetween('$key-01', '$key-31');
    // Up to today in the current month, the whole month for one that has passed.
    final p = ZCoverage.of(
        year: d.year, month: d.month, today: DateTime.now(), scannedDates: {for (final s in days) s.businessDate}, closed: await c.repo.closedDays());
    return p.days == 0 ? '' : ' ${p.scanned} av ${p.days} öppna dagar hittills har Z-rapport.';
  } on Object {
    return '';
  }
}

/// Nothing on screen: on the overview it checks once whether last month is
/// complete, and if so says it once (see [showHarvestMonthDone]).
class HarvestMonthDone extends StatefulWidget {
  const HarvestMonthDone({super.key});

  @override
  State<HarvestMonthDone> createState() => _HarvestMonthDoneState();
}

class _HarvestMonthDoneState extends State<HarvestMonthDone> {
  static const _shownKey = 'harvest_month_done_shown';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final c = AppScope.read(context);
    final now = DateTime.now();
    final prev = DateTime(now.year, now.month - 1);
    final key = SwedishDates.monthKey(prev.year, prev.month);
    if (await c.repo.setting(_shownKey) == key) return;
    final closed = await c.repo.closedDays();
    final days = await c.repo.dailySalesBetween('$key-01', '$key-31');
    final scanned = {for (final d in days) d.businessDate};
    if (!HarvestProgress.monthDone(prev.year, prev.month, scanned, closed, now)) return;
    await c.repo.setSetting(_shownKey, key);
    final total = Money.sum(days.map((d) => d.detailedTotal));
    if (mounted) showHarvestMonthDone(context, SwedishDates.monthTitle(prev.year, prev.month), scanned.length, total);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The month's days as dots in the corner of the Försäljning hero: four rows
/// of seven and a fifth for the rest. Filled pumpkin when the day has a
/// Z-report, a ring when an open day before today has none, faint for days to
/// come, a short dash for closed days. A tap says how far the month has come.
class HarvestDays extends StatelessWidget {
  final int year;
  final int month;
  final Set<String> scanned;
  final ClosedDays closed;
  final DateTime? today;
  const HarvestDays({super.key, required this.year, required this.month, required this.scanned, required this.closed, this.today});

  @override
  Widget build(BuildContext context) {
    final now = today ?? DateTime.now();
    final day0 = DateTime(now.year, now.month, now.day);
    final last = DateTime(year, month + 1, 0).day;
    final states = <HarvestDay>[
      for (var d = 1; d <= last; d++)
        () {
          final date = DateTime(year, month, d);
          if (scanned.contains(SwedishDates.iso(date))) return HarvestDay.booked;
          if (closed.isClosed(date)) return HarvestDay.closed;
          if (date.isAfter(day0)) return HarvestDay.future;
          return date == day0 ? HarvestDay.today : HarvestDay.missing;
        }(),
    ];
    final c = ZCoverage.of(year: year, month: month, today: now, scannedDates: scanned, closed: closed);
    final current = year == now.year && month == now.month;
    final streak = current ? HarvestProgress.streak(scanned, closed, now) : 0;
    final text = [
      '${c.scanned} av ${c.days} öppna dagar${current ? ' hittills' : ''} har Z-rapport',
      if (streak >= 2) '$streak dagar i rad',
    ].join(' · ');
    return Semantics(
      button: true,
      label: text,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showHarvestNote(context, text),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CustomPaint(size: const Size(7 * 9 + 6 * 3.5, 5 * 9 + 4 * 3.5), painter: HarvestDaysPainter(states)),
        ),
      ),
    );
  }
}

enum HarvestDay { booked, missing, today, future, closed }

class HarvestDaysPainter extends CustomPainter {
  final List<HarvestDay> days;
  const HarvestDaysPainter(this.days);

  @override
  void paint(Canvas canvas, Size size) {
    const d = 9.0, gap = 3.5, r = d / 2;
    final white = Colors.white;
    for (final (i, s) in days.indexed) {
      final c = Offset((i % 7) * (d + gap) + r, (i ~/ 7) * (d + gap) + r);
      final p = Paint()..isAntiAlias = true;
      switch (s) {
        case HarvestDay.booked:
          canvas.drawCircle(c, r, p..color = AppTheme.pumpkinLight);
        case HarvestDay.missing:
          canvas.drawCircle(c, r - 0.8, p
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = white.withValues(alpha: 0.6));
        case HarvestDay.today:
          canvas.drawCircle(c, r - 0.8, p
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = white);
        case HarvestDay.future:
          canvas.drawCircle(c, r, p..color = white.withValues(alpha: 0.16));
        case HarvestDay.closed:
          canvas.drawLine(c.translate(-r + 1.5, 0), c.translate(r - 1.5, 0), p
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..color = white.withValues(alpha: 0.35));
      }
    }
  }

  @override
  bool shouldRepaint(HarvestDaysPainter old) => old.days.length != days.length || !Iterable.generate(days.length).every((i) => old.days[i] == days[i]);
}

/// A small dark note at the top middle of the screen for three seconds.
void showHarvestNote(BuildContext context, String text) {
  final overlay = Overlay.of(context);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned(
      top: MediaQuery.paddingOf(context).top + 12,
      left: 24,
      right: 24,
      child: IgnorePointer(child: Center(child: HarvestNote(text))),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(seconds: 3), () {
    if (entry.mounted) entry.remove();
  });
}

class HarvestNote extends StatelessWidget {
  final String text;
  const HarvestNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 180),
        builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, -8 * (1 - v)), child: child)),
        child: Material(
          color: const Color(0xF0222B27),
          elevation: 6,
          shape: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
            child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
          ),
        ),
      );
}

/// Shown once, when every open day of last month has a Z-report.
void showHarvestMonthDone(BuildContext context, String title, int days, Money total) {
  showBlurDialog<void>(
    context: context,
    builder: (context) => HarvestMonthDoneDialog(title: title, days: days, total: total),
  );
}

class HarvestMonthDoneDialog extends StatelessWidget {
  final String title;
  final int days;
  final Money total;
  const HarvestMonthDoneDialog({super.key, required this.title, required this.days, required this.total});

  @override
  Widget build(BuildContext context) => AlertDialog(
        icon: const Center(child: SizedBox(width: 56, height: 56, child: CustomPaint(painter: HarvestPumpkinPainter(1)))),
        title: Text('$title är klar'),
        content: Text('Alla $days öppna dagar har en Z‑rapport. Försäljning ${total.format()}.',
            style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Stäng'))],
      );
}

/// "Klar för Skatteverket" on the Moms tab: how many of the checks for the
/// period hold, as a bar and a short list.
class HarvestReadyMeter extends StatelessWidget {
  final List<(int, int)> months;
  final String from;
  final String to;
  final String title;
  const HarvestReadyMeter({super.key, required this.months, required this.from, required this.to, required this.title});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<(String, bool)>>(
        future: () async {
          final c = AppScope.read(context);
          return HarvestProgress.readyChecks(
            months: months,
            to: to,
            sales: await c.repo.dailySalesBetween(from, to),
            // Only invoices: payslips have no moms and would never count as filled in.
            invoices: await c.repo.invoicesBetween(from, to),
            closed: await c.repo.closedDays(),
            today: DateTime.now(),
          );
        }(),
        builder: (context, snap) =>
            snap.data == null ? const SizedBox.shrink() : HarvestReadyView(snap.data!, from: from, to: to, title: title),
      );
}

class HarvestReadyView extends StatelessWidget {
  final List<(String, bool)> checks;
  final String from;
  final String to;
  final String title;

  /// Own hints for checks that do not hold, by check text.
  final Map<String, String> hints;
  const HarvestReadyView(this.checks, {super.key, this.from = '', this.to = '', this.title = '', this.hints = const {}});

  /// What to do about a check that does not hold yet.
  String _hint(String label) => hints[label] ?? switch (label) {
        'Perioden är slut' => 'Perioden slutar $to.',
        'Z-rapport för alla öppna dagar' => 'Skanna dagarna som saknas, eller markera dem som stängda. Se fliken Kontroll.',
        'Z-rapporterna stämmer med raderna' => 'Öppna rapporten under fliken Kontroll och rätta raderna.',
        _ => 'Tryck för att fylla i det som saknas.',
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final done = checks.where((c) => c.$2).length;
    final all = done == checks.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(all ? 'Klar för Skatteverket' : 'Inför Skatteverket', style: t.titleSmall)),
              Text('$done av ${checks.length}', style: t.labelLarge?.copyWith(color: AppTheme.muted)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: checks.isEmpty ? 0 : done / checks.length,
                minHeight: 6,
                color: all ? AppTheme.seed : AppTheme.pumpkin,
                backgroundColor: AppTheme.hairline,
              ),
            ),
            const SizedBox(height: 8),
            for (final (label, ok) in checks)
              InkWell(
                onTap: ok || label != 'Fakturorna är ifyllda'
                    ? null
                    : () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => IncompletePage(from: from, to: to, period: title))),
                child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ok
                      ? Icon(AppIcons.checkCircle, size: 18, color: AppTheme.seed)
                      : Container(
                          width: 18,
                          height: 18,
                          padding: const EdgeInsets.all(2),
                          child: DecoratedBox(
                              decoration: BoxDecoration(
                                  shape: BoxShape.circle, border: Border.all(color: AppTheme.fieldBorder, width: 1.5))),
                        ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: t.bodySmall?.copyWith(color: ok ? AppTheme.muted : AppTheme.ink)),
                      if (!ok) Text(_hint(label), style: t.bodySmall?.copyWith(color: AppTheme.muted, fontSize: 11.5)),
                    ]),
                  ),
                  if (!ok && label == 'Fakturorna är ifyllda') Icon(AppIcons.chevronRight, size: 16, color: AppTheme.muted),
                ]),
              ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A short note on the overview where the bills pill was, after the last
/// unpaid bill has been paid. It shows on the first overview after that, then
/// not again until bills come back.
class HarvestBillsCleared extends StatefulWidget {
  final int unpaid;
  const HarvestBillsCleared(this.unpaid, {super.key});

  @override
  State<HarvestBillsCleared> createState() => _HarvestBillsClearedState();
}

class _HarvestBillsClearedState extends State<HarvestBillsCleared> {
  static const _key = 'harvest_bills_last';
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(HarvestBillsCleared old) {
    super.didUpdateWidget(old);
    if (old.unpaid != widget.unpaid) _check();
  }

  Future<void> _check() async {
    final repo = AppScope.read(context).repo;
    final last = int.tryParse(await repo.setting(_key) ?? '') ?? 0;
    await repo.setSetting(_key, '${widget.unpaid}');
    if (!mounted) return;
    if (last > 0 && widget.unpaid == 0) {
      setState(() => _show = true);
    } else if (widget.unpaid > 0 && _show) {
      setState(() => _show = false);
    }
  }

  @override
  Widget build(BuildContext context) => _show ? const HarvestBillsClearedView() : const SizedBox.shrink();
}

class HarvestBillsClearedView extends StatelessWidget {
  const HarvestBillsClearedView({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
            decoration: ShapeDecoration(
                color: AppTheme.tint, shape: StadiumBorder(side: BorderSide(color: AppTheme.seed.withValues(alpha: 0.3)))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 22, height: 22, child: CustomPaint(painter: HarvestPumpkinPainter(1))),
              const SizedBox(width: 6),
              Text('Inga räkningar väntar',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: AppTheme.seed, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

/// The bills page when nothing is left to pay: an earned badge, a medal with a
/// ripe pumpkin, in the middle of the page.
class HarvestPaidBadge extends StatelessWidget {
  const HarvestPaidBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 64),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 140, height: 170, child: CustomPaint(painter: HarvestMedalPainter())),
          const SizedBox(height: 18),
          Text('Allt är betalt', style: t.titleLarge?.copyWith(color: AppTheme.ink)),
          const SizedBox(height: 4),
          Text('Inga obetalda fakturor.', style: t.bodyMedium?.copyWith(color: AppTheme.muted)),
        ]),
      ),
    );
  }
}

/// Last year in short: a card on the overview in January until closed. Once
/// closed, [folded] shows it for a week as a fold-out under Jämför år.
class HarvestYearReview extends StatefulWidget {
  final YearReport lastYear;
  final bool folded;
  const HarvestYearReview(this.lastYear, {super.key, this.folded = false});

  @override
  State<HarvestYearReview> createState() => _HarvestYearReviewState();
}

/// What the year in review shows.
class HarvestYearData {
  final int year;
  final String bestMonth;
  final Money bestSales;
  final String? bestWeekday;
  final int documents;
  const HarvestYearData(this.year, this.bestMonth, this.bestSales, this.bestWeekday, this.documents);

  /// Minutes saved per document compared with typing it in by hand.
  static const minutesPerDocument = 4;
  int get hoursSaved => documents * minutesPerDocument ~/ 60;

  static const _weekdays = ['Måndag', 'Tisdag', 'Onsdag', 'Torsdag', 'Fredag', 'Lördag', 'Söndag'];

  /// The weekday with the highest average sales, or null without sales.
  static String? strongestWeekday(List<DailySales> days) {
    final sums = List<int>.filled(7, 0), counts = List<int>.filled(7, 0);
    for (final d in days) {
      final date = SwedishDates.parseIso(d.businessDate);
      if (date == null) continue;
      sums[date.weekday - 1] += d.detailedTotal.ore;
      counts[date.weekday - 1]++;
    }
    var best = -1;
    var top = 0.0;
    for (var i = 0; i < 7; i++) {
      if (counts[i] == 0) continue;
      final avg = sums[i] / counts[i];
      if (avg > top) (best, top) = (i, avg);
    }
    return best < 0 ? null : _weekdays[best];
  }
}

class _HarvestYearReviewState extends State<HarvestYearReview> {
  /// "year|date closed", e.g. "2026|2027-01-09".
  static const _key = 'harvest_review_closed';
  Future<HarvestYearData?>? _future;
  int? _revision;

  Future<HarvestYearData?> _load(AppController c) async {
    final repo = c.repo;
    final y = widget.lastYear.year;
    final now = DateTime.now();
    final closed = (await repo.setting(_key) ?? '').split('|');
    final closedOn = closed.length == 2 && closed[0] == '$y' ? SwedishDates.parseIso(closed[1]) : null;
    if (widget.folded) {
      if (closedOn == null || now.difference(closedOn).inDays >= 7) return null;
    } else if (now.month != 1 || closedOn != null) {
      return null;
    }
    final docs = await repo.documentCount(fromIso: '$y-01-01', toIso: '$y-12-31');
    final best = widget.lastYear.rows.fold<YearRow?>(null, (a, r) => a == null || r.sales > a.sales ? r : a);
    if (best == null || (best.sales.isZero && docs == 0)) return null;
    final days = await repo.dailySalesBetween('$y-01-01', '$y-12-31');
    return HarvestYearData(y, best.monthName, best.sales, HarvestYearData.strongestWeekday(days), docs);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (_future == null || _revision != c.revision) {
      _revision = c.revision;
      _future = _load(c);
    }
    return FutureBuilder<HarvestYearData?>(
      future: _future,
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) return const SizedBox.shrink();
        return HarvestYearView(data, folded: widget.folded, onClose: () async {
          await c.repo.setSetting(_key, '${data.year}|${SwedishDates.iso(DateTime.now())}');
          c.dataChanged();
        });
      },
    );
  }
}

class HarvestYearView extends StatelessWidget {
  final HarvestYearData data;
  final VoidCallback onClose;
  final bool folded;
  const HarvestYearView(this.data, {super.key, required this.onClose, this.folded = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(label, style: t.bodyMedium?.copyWith(color: AppTheme.muted))),
            Text(value, style: t.bodyMedium?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w600)),
          ]),
        );
    final rows = Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(children: [
        row('Bästa månad', '${data.bestMonth} · ${data.bestSales.format(compact: true)}'),
        if (data.bestWeekday != null) row('Starkaste veckodag', data.bestWeekday!),
        row('Dokument registrerade', '${data.documents}'),
        if (data.hoursSaved > 0) row('Sparad tid', 'minst ${data.hoursSaved} ${data.hoursSaved == 1 ? 'timme' : 'timmar'}'),
        if (data.hoursSaved > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                'Räknat med ${HarvestYearData.minutesPerDocument} minuter per dokument jämfört med att skriva in det för hand.',
                style: t.bodySmall),
          ),
      ]),
    );
    const mark = SizedBox(width: 26, height: 26, child: CustomPaint(painter: HarvestPumpkinPainter(1)));
    if (folded) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: mark,
              title: Text('${data.year} i korthet', style: t.titleSmall),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 4, 12),
              children: [rows],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              mark,
              const SizedBox(width: 8),
              Expanded(child: Text('${data.year} i korthet', style: t.titleSmall)),
              IconButton(tooltip: 'Stäng', icon: Icon(AppIcons.close, size: 18, color: AppTheme.muted), onPressed: onClose),
            ]),
            rows,
          ]),
        ),
      ),
    );
  }
}

/// One line at the top of Inlärda fält: how much the app has learned.
class HarvestLearned extends StatelessWidget {
  final int count;
  const HarvestLearned(this.count, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const SizedBox(width: 28, height: 28, child: CustomPaint(painter: HarvestPumpkinPainter(0.6))),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Quee har lärt sig $count ${count == 1 ? 'sak' : 'saker'} från dina rättningar och läser dina papper bättre för varje gång.',
                style: t.bodySmall?.copyWith(color: AppTheme.ink)),
          ),
        ]),
      ),
    );
  }
}

/// Flat drawing: a seed below 10 %, then a pumpkin that grows from half size
/// and goes from pale to full pumpkin orange. The stem is the logo's light green.
class HarvestPumpkinPainter extends CustomPainter {
  final double share;
  const HarvestPumpkinPainter(this.share);

  static const _stem = Color(0xFF6FE0B2);
  static const _pale = Color(0xFFF7DDBE);
  static const _paleSide = Color(0xFFEBC497);
  static const _deepSide = Color(0xFFB84A06);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..isAntiAlias = true;
    if (share < 0.1) {
      // A seed lying on its side, with a sprout once the first day is booked.
      canvas.save();
      canvas.translate(w / 2, h * 0.8);
      canvas.rotate(-0.35);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: w * 0.3, height: h * 0.18), fill..color = _pale);
      canvas.restore();
      if (share > 0) {
        final sprout = Path()
          ..moveTo(w * 0.52, h * 0.74)
          ..quadraticBezierTo(w * 0.5, h * 0.58, w * 0.6, h * 0.5);
        canvas.drawPath(
            sprout,
            Paint()
              ..color = _stem
              ..style = PaintingStyle.stroke
              ..strokeWidth = w * 0.05
              ..strokeCap = StrokeCap.round);
      }
      return;
    }
    final g = ((share - 0.1) / 0.9).clamp(0.0, 1.0);
    final scale = 0.5 + 0.5 * g;
    final body = Color.lerp(_pale, AppTheme.pumpkin, g)!;
    final side = Color.lerp(_paleSide, _deepSide, g)!;
    final pw = w * 0.92 * scale, ph = h * 0.66 * scale;
    final bottom = h * 0.95;
    final c = Offset(w / 2, bottom - ph / 2);
    // Stem first, so the body overlaps its foot.
    final stem = Path()
      ..moveTo(c.dx - pw * 0.04, c.dy - ph * 0.38)
      ..quadraticBezierTo(c.dx - pw * 0.02, c.dy - ph * 0.62, c.dx + pw * 0.1, c.dy - ph * 0.72)
      ..lineTo(c.dx + pw * 0.14, c.dy - ph * 0.64)
      ..quadraticBezierTo(c.dx + pw * 0.06, c.dy - ph * 0.56, c.dx + pw * 0.06, c.dy - ph * 0.38)
      ..close();
    canvas.drawPath(stem, fill..color = _stem);
    for (final dx in [-0.2, 0.2]) {
      canvas.drawOval(Rect.fromCenter(center: c.translate(pw * dx, 0), width: pw * 0.6, height: ph), fill..color = side);
    }
    canvas.drawOval(Rect.fromCenter(center: c, width: pw * 0.5, height: ph), fill..color = body);
  }

  @override
  bool shouldRepaint(HarvestPumpkinPainter old) => old.share != share;
}

/// What a file is on its way to, and the small animation that goes with it.
enum HarvestDone {
  /// The moms file for Skatteverket: coins drop into a money box.
  coins,

  /// The SIE file for the accountant: a sheet slides into a folder that closes.
  folder,

  /// The Redovisarpaket: papers drop into a parcel whose flaps fold shut.
  parcel,
}

/// After a file for Skatteverket or the accountant is saved or shared: a small
/// dialog with an animation that fits the file. It stands still when the phone
/// asks for less motion.
Future<void> showHarvestDone(BuildContext context, HarvestDone kind, {required String title, required String text}) =>
    showBlurDialog<void>(context: context, builder: (context) => HarvestDoneDialog(kind: kind, title: title, text: text));

class HarvestDoneDialog extends StatelessWidget {
  final HarvestDone kind;
  final String title;
  final String text;

  /// Where the animation starts; 1 shows it finished (previews, less motion).
  final double start;
  const HarvestDoneDialog({super.key, required this.kind, required this.title, required this.text, this.start = 0});

  CustomPainter _painter(double t) => switch (kind) {
        HarvestDone.coins => HarvestCoinsPainter(t),
        HarvestDone.folder => HarvestFolderPainter(t),
        HarvestDone.parcel => HarvestParcelPainter(t),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context) || start >= 1;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 120,
              height: 104,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : start, end: 1),
                duration: const Duration(milliseconds: 2200),
                builder: (context, v, _) => CustomPaint(painter: _painter(v)),
              ),
            ),
            const SizedBox(height: 14),
            Text(title, style: t.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(text, style: t.bodyMedium?.copyWith(color: AppTheme.muted), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Stäng')),
            ),
          ]),
        ),
      ),
    );
  }
}

const _gold = Color(0xFFF2A93B);
const _goldDeep = Color(0xFFC77A12);
const _paper = Color(0xFFF3F5F1);

/// Three coins fall one after the other through the slot of a green money box.
class HarvestCoinsPainter extends CustomPainter {
  final double t;
  const HarvestCoinsPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final box = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.12, h * 0.46, w * 0.76, h * 0.5), const Radius.circular(14));
    final slotY = box.top;
    // Coins first: the box is drawn over them, so they disappear into it.
    for (var i = 0; i < 3; i++) {
      final s = ((t - i * 0.22) / 0.4).clamp(0.0, 1.0);
      if (s <= 0 || s >= 1) continue;
      final c = Offset(w / 2, -12 + (slotY + 14) * Curves.easeIn.transform(s));
      final flip = (1 - (s * 3 % 1 - 0.5).abs() * 2).clamp(0.0, 1.0) * 0.65 + 0.35;
      final rect = Rect.fromCenter(center: c, width: 26 * flip, height: 26);
      canvas.drawOval(rect, Paint()..color = _goldDeep);
      canvas.drawOval(rect.deflate(3), Paint()..color = _gold);
    }
    canvas.drawRRect(box, Paint()..color = AppTheme.seed);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w / 2, slotY + 9), width: w * 0.3, height: 5), const Radius.circular(3)),
        Paint()..color = Colors.black.withValues(alpha: 0.35));
  }

  @override
  bool shouldRepaint(HarvestCoinsPainter old) => old.t != t;
}

/// A sheet slides into an open green folder, then the front closes over it.
class HarvestFolderPainter extends CustomPainter {
  final double t;
  const HarvestFolderPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final left = w * 0.1, right = w * 0.9, bottom = h * 0.96, top = h * 0.36;
    final back = Color.lerp(AppTheme.seed, Colors.black, 0.25)!;
    // Back of the folder with its tab.
    final b = Path()
      ..moveTo(left, bottom)
      ..lineTo(left, top - 8)
      ..lineTo(left + w * 0.28, top - 8)
      ..lineTo(left + w * 0.34, top)
      ..lineTo(right, top)
      ..lineTo(right, bottom)
      ..close();
    canvas.drawPath(b, Paint()..color = back);
    // The sheet, sliding down between back and front.
    final s = Curves.easeOut.transform((t / 0.55).clamp(0.0, 1.0));
    final sheetTop = -h * 0.1 + (top - 4 + h * 0.1) * s;
    final sheet = Rect.fromLTWH(w * 0.24, sheetTop, w * 0.52, h * 0.5);
    canvas.drawRRect(RRect.fromRectAndRadius(sheet, const Radius.circular(3)), Paint()..color = _paper);
    canvas.drawRRect(
        RRect.fromRectAndRadius(sheet, const Radius.circular(3)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = AppTheme.fieldBorder);
    final line = Paint()
      ..color = AppTheme.hairline
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = sheet.top + 12 + i * 9;
      canvas.drawLine(Offset(sheet.left + 8, y), Offset(sheet.right - (i == 2 ? 22 : 8), y), line);
    }
    // The front: open it leans out and stands lower, closing it rises flat.
    final c = Curves.easeInOut.transform(((t - 0.55) / 0.3).clamp(0.0, 1.0));
    final frontTop = bottom - (bottom - top - 6) * (0.45 + 0.55 * c);
    final lean = w * 0.08 * (1 - c);
    final f = Path()
      ..moveTo(left, bottom)
      ..lineTo(left - lean, frontTop)
      ..lineTo(right + lean, frontTop)
      ..lineTo(right, bottom)
      ..close();
    canvas.drawPath(f, Paint()..color = AppTheme.seed);
  }

  @override
  bool shouldRepaint(HarvestFolderPainter old) => old.t != t;
}

/// Papers drop into an open parcel, the two flaps fold shut and a band of tape
/// goes over them.
class HarvestParcelPainter extends CustomPainter {
  final double t;
  const HarvestParcelPainter(this.t);

  static const _kraft = Color(0xFFE2B47F);
  static const _kraftDeep = Color(0xFFC08A52);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final box = Rect.fromLTWH(w * 0.16, h * 0.5, w * 0.68, h * 0.46);
    // Papers, drawn before the box so they sink into it.
    for (var i = 0; i < 2; i++) {
      final s = Curves.easeIn.transform(((t - i * 0.18) / 0.36).clamp(0.0, 1.0));
      if (s >= 1) continue;
      final y = -h * 0.2 + (box.top + h * 0.06) * s;
      final r = Rect.fromLTWH(w * (0.3 + i * 0.08), y, w * 0.34, h * 0.36);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..color = _paper);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(2)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = AppTheme.fieldBorder);
    }
    canvas.drawRect(box, Paint()..color = _kraft);
    // Flaps: open they stand up and out from the rim, closed they lie flat on top.
    final c = Curves.easeInOut.transform(((t - 0.58) / 0.28).clamp(0.0, 1.0));
    final rise = box.height * 0.42 * (1 - c);
    final half = box.width / 2;
    for (final side in [-1.0, 1.0]) {
      final hinge = side < 0 ? box.left : box.right;
      final tip = hinge - side * half * c - side * (-half * 0.25) * (1 - c);
      final flap = Path()
        ..moveTo(hinge, box.top)
        ..lineTo(tip, box.top - rise)
        ..lineTo(tip, box.top - rise + 7)
        ..lineTo(hinge, box.top + 7)
        ..close();
      canvas.drawPath(flap, Paint()..color = _kraftDeep);
    }
    if (c >= 1) {
      canvas.drawRect(Rect.fromLTWH(w / 2 - 7, box.top, 14, box.height * 0.45), Paint()..color = AppTheme.seed);
    }
  }

  @override
  bool shouldRepaint(HarvestParcelPainter old) => old.t != t;
}

/// A medal: ribbon tails, a notched gold rim, a green face with a ripe pumpkin.
class HarvestMedalPainter extends CustomPainter {
  const HarvestMedalPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final r = w / 2;
    final c = Offset(r, r);
    final fill = Paint()..isAntiAlias = true;
    // Ribbon tails behind the medal, each cut with a notch.
    for (final side in [-1.0, 1.0]) {
      final x = r + side * r * 0.32;
      final tail = Path()
        ..moveTo(x - r * 0.2, r * 1.2)
        ..lineTo(x + r * 0.2, r * 1.2)
        ..lineTo(x + r * 0.2 + side * r * 0.1, size.height)
        ..lineTo(x + side * r * 0.05, size.height - r * 0.16)
        ..lineTo(x - r * 0.2 + side * r * 0.1, size.height)
        ..close();
      canvas.drawPath(tail, fill..color = side < 0 ? AppTheme.seed : Color.lerp(AppTheme.seed, Colors.black, 0.25)!);
    }
    // Notched rim: 24 short teeth.
    final rim = Path();
    const teeth = 24;
    for (var i = 0; i <= teeth * 2; i++) {
      final a = i * 3.141592653589793 / teeth - 3.141592653589793 / 2;
      final rr = i.isEven ? r : r * 0.92;
      final p = c + Offset(rr * _cos(a), rr * _sin(a));
      i == 0 ? rim.moveTo(p.dx, p.dy) : rim.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(rim..close(), fill..color = _gold);
    canvas.drawCircle(c, r * 0.8, fill..color = _goldDeep);
    canvas.drawCircle(c, r * 0.74, fill..color = AppTheme.seed);
    canvas.drawCircle(
        c,
        r * 0.66,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.35));
    canvas.save();
    canvas.translate(c.dx - r * 0.42, c.dy - r * 0.44);
    const HarvestPumpkinPainter(1).paint(canvas, Size(r * 0.84, r * 0.84));
    canvas.restore();
  }

  static double _cos(double a) => Offset.fromDirection(a).dx;
  static double _sin(double a) => Offset.fromDirection(a).dy;

  @override
  bool shouldRepaint(HarvestMedalPainter old) => false;
}
