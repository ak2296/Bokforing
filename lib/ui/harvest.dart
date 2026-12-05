import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../domain/closed_days.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'theme.dart';
import 'widgets/blur_overlay.dart';

// HARVEST: the small reward layer on the overview. Everything lives in this
// file; the overview uses it in one line (HarvestPumpkin in the month hero).
// To remove it, delete that line, its import and this file.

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
}

/// A pumpkin in the corner of the month hero: a seed at the start of the
/// month, a small pale pumpkin that grows and takes colour as days are booked.
class HarvestPumpkin extends StatefulWidget {
  const HarvestPumpkin({super.key});

  @override
  State<HarvestPumpkin> createState() => _HarvestPumpkinState();
}

class _HarvestPumpkinState extends State<HarvestPumpkin> {
  static const _shownKey = 'harvest_month_done_shown';
  Future<HarvestProgress>? _future;
  int? _revision;
  bool _asked = false;

  Future<HarvestProgress> _load(AppController c) async {
    final now = DateTime.now();
    final prev = DateTime(now.year, now.month - 1);
    final closed = await c.repo.closedDays();
    final days = await c.repo.dailySalesBetween(
        '${SwedishDates.monthKey(prev.year, prev.month)}-01', '${SwedishDates.monthKey(now.year, now.month)}-31');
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
          if (mounted) _monthDone(SwedishDates.monthTitle(prev.year, prev.month), count, total);
        });
      }
    }
    return HarvestProgress.of(now.year, now.month, scanned, closed);
  }

  void _monthDone(String title, int days, Money total) {
    showBlurDialog<void>(
      context: context,
      builder: (context) {
        final t = Theme.of(context).textTheme;
        return AlertDialog(
          icon: const SizedBox(width: 56, height: 56, child: CustomPaint(painter: _PumpkinPainter(1))),
          title: Text('$title är klar'),
          content: Text('Alla $days öppna dagar har en Z-rapport. Försäljning ${total.format()}.',
              style: t.bodyMedium, textAlign: TextAlign.center),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Stäng'))],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (_future == null || _revision != c.revision) {
      _revision = c.revision;
      _future = _load(c);
    }
    return FutureBuilder<HarvestProgress>(
      future: _future,
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox(width: 44, height: 44);
        final text = '${p.booked} av ${p.open} öppna dagar bokförda';
        return Tooltip(
          message: text,
          triggerMode: TooltipTriggerMode.tap,
          child: Semantics(
            label: 'Månadens skörd: $text',
            excludeSemantics: true,
            child: SizedBox(width: 44, height: 44, child: CustomPaint(painter: _PumpkinPainter(p.share))),
          ),
        );
      },
    );
  }
}

/// Flat drawing: a seed below 10 %, then a pumpkin that grows from half size
/// and goes from pale to full pumpkin orange. The stem is the logo's light green.
class _PumpkinPainter extends CustomPainter {
  final double share;
  const _PumpkinPainter(this.share);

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
  bool shouldRepaint(_PumpkinPainter old) => old.share != share;
}
