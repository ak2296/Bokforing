import 'package:flutter/material.dart';

import '../../domain/report_period.dart';
import '../app_icons.dart';
import '../widgets/period_sheet.dart';

/// Month, quarter, half-year or year, and arrows to the one before and after.
class PeriodPicker extends StatelessWidget {
  final ReportPeriod value;
  final ValueChanged<ReportPeriod> onChanged;

  /// Which kinds the ribbon offers; Period offers only month and year.
  final List<PeriodKind> kinds;
  /// Rapporter shows the two halves apart: the arrows on top, the kinds under the tabs.
  final bool showKinds, showArrows;
  const PeriodPicker({super.key, required this.value, required this.onChanged, this.kinds = PeriodKind.values, this.showKinds = true, this.showArrows = true});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(children: [
      if (showKinds) Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: SegmentedButton<PeriodKind>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [for (final k in kinds) ButtonSegment(value: k, label: Text(k.label))],
          selected: {kinds.contains(value.kind) ? value.kind : kinds.first},
          onSelectionChanged: (s) => onChanged(value.inKind(s.first)),
        ),
      ),
      if (showArrows) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(tooltip: 'Föregående', icon: const Icon(AppIcons.chevronLeft), onPressed: () => onChanged(value.step(-1))),
        Flexible(
          child: Builder(builder: (at) => TextButton.icon(
            onPressed: () async {
              final p = await pickPeriod(at, value);
              if (p != null) onChanged(p);
            },
            iconAlignment: IconAlignment.end,
            icon: const Icon(AppIcons.expand, size: 16),
            label: Text(value.title, textAlign: TextAlign.center, style: t.titleMedium),
          )),
        ),
        IconButton(tooltip: 'Nästa', icon: const Icon(AppIcons.chevronRight), onPressed: () => onChanged(value.step(1))),
      ]),
    ]);
  }
}
