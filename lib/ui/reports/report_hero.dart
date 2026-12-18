import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/ledger_parts.dart' show HeroStat, heroStatsRow;

/// The head of a report tab: the one figure that answers "how did it go",
/// with a few smaller figures under it. Green for the month, slate blue for
/// sales and the year, pumpkin for costs and the result.
class ReportHero extends StatelessWidget {
  final Color color;
  final String label;
  final String value;
  final List<(String, String)> chips;

  /// A second row of chips under [chips] (cash and card); a chip with a tap shows an arrow.
  final List<HeroStat> extraChips;
  const ReportHero(
      {super.key, required this.color, required this.label, required this.value, this.chips = const [], this.extraChips = const []});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const on = Colors.white;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.28)!],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: t.bodySmall?.copyWith(color: on.withValues(alpha: 0.88))),
        const SizedBox(height: 2),
        Text(value, style: t.headlineMedium?.merge(moneyStyle).copyWith(color: on, fontWeight: FontWeight.w600)),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(height: 1, color: on.withValues(alpha: 0.18)),
          const SizedBox(height: 12),
          heroStatsRow(t, [for (final c in chips) HeroStat(c.$1, c.$2)]),
        ],
        if (extraChips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(height: 1, color: on.withValues(alpha: 0.18)),
          const SizedBox(height: 11),
          heroStatsRow(t, extraChips),
        ],
      ]),
    );
  }
}
