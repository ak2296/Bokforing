import 'package:flutter/material.dart';

import '../../domain/report_period.dart';
import '../widgets/ledger_parts.dart';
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

  Future<void> _pick(BuildContext at) async {
    final p = await pickPeriod(at, value);
    if (p != null) onChanged(p);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      if (showArrows)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: MonthPill(
            title: value.title,
            previousLabel: 'Föregående',
            nextLabel: 'Nästa',
            onTitle: (at) => _pick(at),
            onPrevious: () => onChanged(value.step(-1)),
            onNext: () => onChanged(value.step(1)),
          ),
        ),
      if (showKinds) Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: SegmentedButton<PeriodKind>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [for (final k in kinds) ButtonSegment(value: k, label: Text(k.label))],
          selected: {kinds.contains(value.kind) ? value.kind : kinds.first},
          onSelectionChanged: (s) => onChanged(value.inKind(s.first)),
        ),
      ),
    ]);
  }
}
