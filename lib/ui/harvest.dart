import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../domain/closed_days.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/reports.dart';
import 'app_icons.dart';
import 'theme.dart';
import 'widgets/blur_overlay.dart';

// HARVEST: the small reward layer. Everything lives in this file. Other files use
// it only on lines marked "HARVEST":
//   dashboard_page.dart    the pumpkin in the month hero, the "no bills waiting" note,
//                          the year in review (and
//                          its fold-out under Jämför år), and the bills pill label
//   expenses_page.dart     the pumpkin icon when there is nothing left to pay
//   moms_kontroll.dart     the "Klar för Skatteverket" meter on the Moms tab
//   z_review_page.dart     the month's progress in the message after saving
//   review_common.dart     the extra text parameter of showSaved
//   hints_page.dart        the "learned" line at the top of Inlärda fält
// To remove it all: undo those lines, delete this file and test/harvest_test.dart.

/// How far the month has come: days with a Z-report against the open days of
/// the whole month (closed weekdays and dates left out).
class HarvestProgress {
  final int booked;
  final int open;
  const HarvestProgress(this.booked, this.open);

  double get share => open == 0 ? 0 : (booked / open).clamp(0, 1).toDouble();

  static HarvestProgress of(int year, int month, Set<String> scanned, ClosedDays closed) {
    final c = ZCoverage.of(
        year: year, month: month, today: DateTime(year, month + 1, 0), scannedDates: scanned, closed: closed);
    return HarvestProgress(c.scanned, c.days);
  }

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
      ('Z-rapport för alla öppna dagar', scanned.isNotEmpty && allDays),
      ('Z-rapporterna stämmer med raderna', !sales.any((s) => !s.reportedTotal.isZero && !s.difference.isZero)),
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
    final p = HarvestProgress.of(d.year, d.month, {for (final s in days) s.businessDate}, await c.repo.closedDays());
    return p.open == 0 ? '' : ' ${p.booked} av ${p.open} öppna dagar klara.';
  } on Object {
    return '';
  }
}

/// A pumpkin in the corner of the month hero: a seed at the start of the
/// month, a small pale pumpkin that grows and takes colour as days are booked.
/// Under it, the run of days in a row once it is two or more.
class HarvestPumpkin extends StatefulWidget {
  const HarvestPumpkin({super.key});

  @override
  State<HarvestPumpkin> createState() => _HarvestPumpkinState();
}

class _HarvestPumpkinState extends State<HarvestPumpkin> {
  static const _shownKey = 'harvest_month_done_shown';
  Future<(HarvestProgress, int)>? _future;
  int? _revision;
  bool _asked = false;

  Future<(HarvestProgress, int)> _load(AppController c) async {
    final now = DateTime.now();
    final prev = DateTime(now.year, now.month - 1);
    final closed = await c.repo.closedDays();
    final days = await c.repo.dailySalesBetween(
        SwedishDates.iso(DateTime(now.year, now.month, now.day - 62)), '${SwedishDates.monthKey(now.year, now.month)}-31');
    final scanned = {for (final d in days) d.businessDate};
    if (!_asked) {
      _asked = true;
      final key = SwedishDates.monthKey(prev.year, prev.month);
      if (HarvestProgress.monthDone(prev.year, prev.month, scanned, closed, now) &&
          await c.repo.setting(_shownKey) != key) {
        await c.repo.setSetting(_shownKey, key);
        var total = Money.zero;
        for (final d in days) {
          if (d.businessDate.startsWith(key)) total += d.detailedTotal;
        }
        final count = scanned.where((s) => s.startsWith(key)).length;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) showHarvestMonthDone(context, SwedishDates.monthTitle(prev.year, prev.month), count, total);
        });
      }
    }
    return (HarvestProgress.of(now.year, now.month, scanned, closed), HarvestProgress.streak(scanned, closed, now));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (_future == null || _revision != c.revision) {
      _revision = c.revision;
      _future = _load(c);
    }
    return FutureBuilder<(HarvestProgress, int)>(
      future: _future,
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) return const SizedBox(width: 44, height: 44);
        return HarvestPumpkinView(progress: data.$1, streak: data.$2);
      },
    );
  }
}

class HarvestPumpkinView extends StatelessWidget {
  final HarvestProgress progress;
  final int streak;
  const HarvestPumpkinView({super.key, required this.progress, required this.streak});

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final text = '${p.booked} av ${p.open} öppna dagar bokförda${streak >= 2 ? ', $streak dagar i rad' : ''}';
    return Tooltip(
      message: text,
      triggerMode: TooltipTriggerMode.tap,
      child: Semantics(
        label: 'Månadens skörd: $text',
        excludeSemantics: true,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 44, height: 44, child: CustomPaint(painter: HarvestPumpkinPainter(p.share))),
          if (streak >= 2)
            Text('$streak i rad',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: Colors.white.withValues(alpha: 0.78), fontSize: 10.5)),
        ]),
      ),
    );
  }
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
  const HarvestReadyMeter({super.key, required this.months, required this.from, required this.to});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<(String, bool)>>(
        future: () async {
          final c = AppScope.read(context);
          return HarvestProgress.readyChecks(
            months: months,
            to: to,
            sales: await c.repo.dailySalesBetween(from, to),
            invoices: await c.repo.invoicesForReports(from, to),
            closed: await c.repo.closedDays(),
            today: DateTime.now(),
          );
        }(),
        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : HarvestReadyView(snap.data!),
      );
}

class HarvestReadyView extends StatelessWidget {
  final List<(String, bool)> checks;
  const HarvestReadyView(this.checks, {super.key});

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
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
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
                  Expanded(child: Text(label, style: t.bodySmall?.copyWith(color: ok ? AppTheme.muted : AppTheme.ink))),
                ]),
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

/// The icon of the Utgifter card when nothing is left to pay: a ripe pumpkin
/// on the same tile as the other icons.
class HarvestPaidTile extends StatelessWidget {
  const HarvestPaidTile({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: AppTheme.seed.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
        child: const CustomPaint(painter: HarvestPumpkinPainter(1)),
      );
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
