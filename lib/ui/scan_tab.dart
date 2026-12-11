import 'package:flutter/material.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import 'app_icons.dart';
import 'history_page.dart';
import 'record_details.dart';
import 'review/invoice_review_page.dart';
import 'review/online_review_page.dart';
import 'review/payslip_review_page.dart';
import 'review/z_review_page.dart';
import 'scan/scan_flow.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/blur_overlay.dart';

/// Scanning and manual entry. The main button sits at the bottom, within
/// reach of the thumb; the other ways in are small tiles above it. Nothing
/// is saved until the user confirms on the review screen.
class ScanTab extends StatelessWidget {
  const ScanTab({super.key});

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  void _manual(BuildContext context) {
    showBlurSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(alignment: Alignment.centerLeft, child: Text('Fyll i själv')),
          ),
          for (final (icon, label, page) in [
            (AppIcons.expenses, 'Ny faktura eller kvitto', const InvoiceReviewPage()),
            (AppIcons.register, 'Ny Z-rapport', const ZReviewPage()),
            (AppIcons.delivery, 'Ny onlineförsäljning', const OnlineReviewPage()),
            (AppIcons.payments, 'Nytt lönebesked', const PayslipReviewPage()),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              trailing: const Icon(AppIcons.chevronRight, size: 18),
              onTap: () {
                Navigator.pop(sheet);
                _open(context, page);
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(AppIcons.info, color: AppTheme.seed),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Lägg pappret på en mörk yta i bra ljus. Efter bilden justerar du hörnen.',
                        style: t.bodySmall),
                  ),
                ]),
              ),
            ),
            Reloading<List<RegistrationSummary>>(
              loader: (c) => c.repo.recentRegistrations(limit: 3),
              builder: (context, recent) => recent.isEmpty
                  ? const SizedBox.shrink()
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 0, 0),
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Text('Senast registrerat', style: t.titleSmall),
                          TextButton(onPressed: () => _open(context, const HistoryPage()), child: const Text('Visa alla')),
                        ]),
                      ),
                      Card(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final (i, e) in recent.indexed) ...[
                            if (i > 0) const Divider(height: 1),
                            ListTile(
                              dense: true,
                              title: Text(e.title.isEmpty ? e.typeLabel : '${e.typeLabel} · ${e.title}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(SwedishDates.shortDay(e.date)),
                              trailing: Text(e.amount.format(compact: true), style: moneyStyle),
                              onTap: () => openRecord(context, e.kind, e.id),
                            ),
                          ],
                        ]),
                      ),
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Text('Annat sätt', style: t.titleSmall),
            ),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Tile(
                icon: AppIcons.delivery,
                color: AppTheme.online,
                background: AppTheme.onlineTint,
                label: 'Online­försäljning',
                onTap: () => startScan(context, online: true),
              ),
              const SizedBox(width: 8),
              _Tile(icon: AppIcons.file, label: 'Importera fil', onTap: () => importFile(context)),
              const SizedBox(width: 8),
              _Tile(icon: AppIcons.edit, label: 'Fyll i själv', onTap: () => _manual(context)),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 26),
              child: _ScanButton(),
            ),
          ],
        ),
      ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final Color? background;
  const _Tile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.background,
  });

  @override
  Widget build(BuildContext context) => Expanded(
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconTile(icon, background: background ?? AppTheme.tint, color: color ?? AppTheme.seed),
                const SizedBox(height: 8),
                Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.ink)),
              ]),
            ),
          ),
        ),
      );
}

/// The main scan button: a green pill with an orange icon, and a band of orange
/// light that runs slowly round its edge. The light stands still when the phone
/// asks for less motion.
class _ScanButton extends StatefulWidget {
  const _ScanButton();

  @override
  State<_ScanButton> createState() => _ScanButtonState();
}

class _ScanButtonState extends State<_ScanButton> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final seed = AppTheme.seed;
    final button = Material(
      color: seed,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => startScan(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 18, 8),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(color: AppTheme.pumpkin, shape: BoxShape.circle),
              child: const Icon(AppIcons.scan, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Skanna', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500)),
                Text('Faktura, kvitto eller Z-rapport', style: t.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
              ]),
            ),
            const Icon(AppIcons.chevronRight, color: Colors.white, size: 20),
          ]),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: 'Skanna faktura, kvitto eller Z-rapport',
      excludeSemantics: true,
      child: CustomPaint(
        painter: _EdgeLight(_turn, seed),
        child: Padding(padding: const EdgeInsets.all(3), child: button),
      ),
    );
  }
}

/// The band of light round the scan button, moved by distance along the edge so it
/// keeps one speed on the straight parts and round the ends. (Turning a gradient
/// round the centre made it crawl mid-edge and race at the corners.)
class _EdgeLight extends CustomPainter {
  final Animation<double> turn;
  final Color base;
  _EdgeLight(this.turn, this.base) : super(repaint: turn);

  static const _width = 3.0;

  /// Share of the edge the band covers, and its colours from tail to head.
  static const _band = 0.31;
  static const _pieces = 48;

  Color _colorAt(double f) {
    if (f < 0.45) return Color.lerp(base, AppTheme.pumpkinPale, f / 0.45)!;
    if (f < 0.74) return Color.lerp(AppTheme.pumpkinPale, AppTheme.pumpkin, (f - 0.45) / 0.29)!;
    return Color.lerp(AppTheme.pumpkin, base, (f - 0.74) / 0.26)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(_width / 2);
    final path = Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width;
    canvas.drawPath(path, stroke..color = base);
    final metric = path.computeMetrics().first;
    final length = metric.length;
    final piece = length * _band / _pieces;
    for (var i = 0; i < _pieces; i++) {
      final start = (turn.value * length + i * piece) % length;
      // A hair longer than a piece so no gap shows between them.
      final end = start + piece + 0.6;
      stroke.color = _colorAt((i + 0.5) / _pieces);
      canvas.drawPath(metric.extractPath(start, end.clamp(0, length)), stroke);
      if (end > length) canvas.drawPath(metric.extractPath(0, end - length), stroke);
    }
  }

  @override
  bool shouldRepaint(_EdgeLight old) => old.base != base || old.turn != turn;
}
