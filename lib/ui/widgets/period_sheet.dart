import 'package:flutter/material.dart';

import '../../domain/dates.dart';
import '../../domain/report_period.dart';
import '../app_icons.dart';
import '../theme.dart';
import 'blur_overlay.dart';

/// Picks a period directly instead of stepping to it: a grid of the year's months,
/// quarters or halves with arrows between years, or a grid of years.
/// The window opens on the page, just under [context]'s widget (the date that was tapped).
Future<ReportPeriod?> pickPeriod(BuildContext context, ReportPeriod current) {
  final box = context.findRenderObject() as RenderBox;
  final under = box.localToGlobal(Offset(0, box.size.height)).dy;
  return showBlurDialog<ReportPeriod>(
    context: context,
    builder: (context) {
      final screen = MediaQuery.of(context);
      // Never so low that the window would not fit under the date.
      final top = (under - screen.padding.top + 4).clamp(8.0, (screen.size.height - 440).clamp(8.0, double.infinity));
      return Dialog(
        alignment: Alignment.topCenter,
        insetPadding: EdgeInsets.fromLTRB(20, top, 20, 16),
        child: SingleChildScrollView(child: _PeriodSheet(current)),
      );
    },
  );
}

class _PeriodSheet extends StatefulWidget {
  final ReportPeriod current;
  const _PeriodSheet(this.current);

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late int _year = widget.current.fyStartYear;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = widget.current;
    final years = c.kind == PeriodKind.year;
    final cells = [
      if (years)
        for (var y = _year - 7; y <= _year + 1; y++) ReportPeriod(c.kind, y, 0, c.startMonth)
      else
        for (var s = 0; s < 12 ~/ c.kind.months; s++) ReportPeriod(c.kind, _year, s, c.startMonth),
    ];
    String label(ReportPeriod p) => switch (p.kind) {
          PeriodKind.month => SwedishDates.capitalize(SwedishDates.shortMonths[p.fromDate.month - 1]),
          PeriodKind.quarter => 'Kv ${p.slot + 1}',
          PeriodKind.half => 'Halvår ${p.slot + 1}',
          PeriodKind.year => p.startMonth == 1 ? '${p.fyStartYear}' : '${p.fyStartYear}/${(p.fyStartYear + 1) % 100}',
        };
    final columns = switch (c.kind) { PeriodKind.month => 4, PeriodKind.half => 2, PeriodKind.quarter => 4, PeriodKind.year => 3 };
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          IconButton(tooltip: 'Tidigare år', icon: const Icon(AppIcons.chevronLeft), onPressed: () => setState(() => _year -= years ? 9 : 1)),
          Expanded(
            child: Text(years ? '${label(cells.first)} – ${label(cells.last)}' : (c.startMonth == 1 ? '$_year' : '$_year/${(_year + 1) % 100}'),
                textAlign: TextAlign.center, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          ),
          IconButton(tooltip: 'Senare år', icon: const Icon(AppIcons.chevronRight), onPressed: () => setState(() => _year += years ? 9 : 1)),
        ]),
        const SizedBox(height: 8),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: columns,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 4 / columns * 1.5,
          children: [
            for (final p in cells)
              Material(
                color: p == c ? AppTheme.seed : AppTheme.hairline,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context, p),
                  child: Center(child: Text(label(p), style: t.titleSmall?.copyWith(color: p == c ? Colors.white : null))),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context, ReportPeriod.containing(c.kind, DateTime.now(), c.startMonth)),
            child: const Text('I dag'),
          ),
        ),
      ]),
    );
  }
}

/// The month grid for the pages that show one calendar month: (year, month), or null.
Future<(int, int)?> pickMonth(BuildContext context, int year, int month) async {
  final p = await pickPeriod(context, ReportPeriod.containing(PeriodKind.month, DateTime(year, month, 1), 1));
  return p == null ? null : (p.fromDate.year, p.fromDate.month);
}
