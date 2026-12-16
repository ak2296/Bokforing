import 'package:flutter/material.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import 'app_icons.dart';
import 'history_page.dart';
import 'record_details.dart';
import 'review/cash_deposit_page.dart';
import 'review/invoice_review_page.dart';
import 'review/online_review_page.dart';
import 'review/payslip_review_page.dart';
import 'review/sales_invoice_review_page.dart';
import 'review/z_review_page.dart';
import 'scan/scan_flow.dart';
import 'theme.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';
import 'widgets/blur_overlay.dart';

/// Scanning and manual entry. The two scan buttons sit in a panel at the bottom,
/// within reach of the thumb; the ways in without the camera are at the top. Nothing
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
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(alignment: Alignment.centerLeft, child: Text('Fyll i själv')),
          ),
          for (final (icon, label, page) in [
            (AppIcons.expenses, 'Ny faktura eller kvitto', const InvoiceReviewPage()),
            (AppIcons.register, 'Ny Z-rapport', const ZReviewPage()),
            (AppIcons.delivery, 'Ny onlineförsäljning', const OnlineReviewPage()),
            (AppIcons.delivery, 'Ny Svenska Spel-redovisning', const OnlineReviewPage(game: true)),
            (AppIcons.salesInvoice, 'Ny försäljningsfaktura', const SalesInvoiceReviewPage()),
            (AppIcons.payments, 'Nytt lönebesked', const PayslipReviewPage()),
            (AppIcons.payments, 'Insättning på banken', const CashDepositPage()),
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
        ])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // Side by side: the two ways in that need no camera.
    final tiles = Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _Tile(
                icon: AppIcons.file, label: 'Importera fil', note: 'PDF eller bild', onTap: () => importFile(context)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Tile(icon: AppIcons.edit, label: 'Fyll i själv', note: 'Utan papper', onTap: () => _manual(context)),
          ),
        ]),
      ),
    );
    Widget recentBlock(int limit) => Reloading<List<RegistrationSummary>>(
          loader: (c) => c.repo.recentRegistrations(limit: limit),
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
                          title: Text(e.title.isEmpty ? e.typeLabel : e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text([
                            if (e.title.isNotEmpty) e.typeLabel,
                            SwedishDates.shortDay(e.date),
                          ].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Text(e.amount.format(compact: true), style: moneyStyle),
                          onTap: () => openRecord(context, e.kind, e.id),
                        ),
                      ],
                    ]),
                  ),
                ]),
        );
    // The camera panel; on a phone pinned within reach of the thumb, running on behind the bottom bar.
    Widget camera({required bool card}) => Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: card ? BorderRadius.circular(28) : const BorderRadius.vertical(top: Radius.circular(28)),
            border: card ? Border.all(color: AppTheme.hairline) : Border(top: BorderSide(color: AppTheme.hairline)),
          ),
          padding: EdgeInsets.fromLTRB(16, 14, 16, card ? 16 : MediaQuery.paddingOf(context).bottom + 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('Tryck för att fotografera', style: t.bodySmall?.copyWith(color: AppTheme.muted)),
            ),
            const _SaleScanButton(),
            const SizedBox(height: 8),
            const _ScanButton(),
          ]),
        );
    if (isTablet(context)) {
      // A tablet: the ways in and the camera on the left, what was registered last on the right.
      return LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 900) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
                tiles,
                const SizedBox(height: 12),
                camera(card: true),
                const SizedBox(height: 8),
                recentBlock(6),
              ]),
            ),
          );
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 548,
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 12, 24), children: [
              tiles,
              const SizedBox(height: 12),
              camera(card: true),
            ]),
          ),
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 24, 24), children: [recentBlock(6)])),
        ]);
      });
    }
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          children: [tiles, recentBlock(3)],
        ),
      ),
      camera(card: false),
    ]);
  }
}

/// One way in without the camera, as a card: its icon above its name.
class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String note;
  final VoidCallback onTap;
  const _Tile({
    required this.icon,
    required this.label,
    required this.note,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTile(icon, background: AppTheme.tint, color: AppTheme.seed),
            const SizedBox(height: 10),
            Text(label, style: t.titleSmall),
            Text(note, style: t.bodySmall?.copyWith(color: AppTheme.muted)),
          ]),
        ),
      ),
    );
  }
}

/// The second scan button: a white pill as wide as the green one below it, only thinner.
/// Its icon and text stand in line with the green button's.
class _SaleScanButton extends StatelessWidget {
  const _SaleScanButton();

  @override
  Widget build(BuildContext context) => Material(
        color: AppTheme.surface,
        shape: StadiumBorder(side: BorderSide(color: AppTheme.hairline)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => startScan(context, sale: true),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 18, 5),
            child: Row(children: [
              SizedBox(
                width: 52,
                child: Center(
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: AppTheme.onlineTint, shape: BoxShape.circle),
                    child: Icon(AppIcons.salesInvoice, color: AppTheme.online, size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('Skanna försäljningsfaktura', style: Theme.of(context).textTheme.titleSmall)),
            ]),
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
        child: Padding(padding: const EdgeInsets.all(_EdgeLight._width), child: button),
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

  static const _width = 2.0;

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
