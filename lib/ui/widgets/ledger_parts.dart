import 'package:flutter/material.dart';

import '../../domain/dates.dart';
import '../../domain/money.dart';
import '../app_icons.dart';
import '../theme.dart';

/// One figure in a hero's row: label, value and, when it opens something, a tap.
class HeroStat {
  final String label;
  final String value;
  final VoidCallback? onTap;
  const HeroStat(this.label, this.value, {this.onTap});
}

/// The figures under a hero, split by thin lines, straight on its colour.
Widget heroStatsRow(TextTheme t, List<HeroStat> items) {
  const onColor = Colors.white;
  return Row(children: [
    for (final (i, s) in items.indexed) ...[
      if (i > 0) Container(width: 1, height: 30, color: onColor.withValues(alpha: 0.18)),
      Expanded(
        child: InkWell(
          onTap: s.onTap,
          child: Padding(
            padding: EdgeInsets.only(left: i == 0 ? 0 : 12, right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(s.label, style: t.bodySmall?.copyWith(color: onColor.withValues(alpha: 0.75)), maxLines: 1)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(s.value, style: t.titleSmall?.merge(moneyStyle).copyWith(color: onColor)),
                  if (s.onTap != null) Icon(AppIcons.chevronRight, size: 16, color: onColor.withValues(alpha: 0.8)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    ],
  ]);
}

/// The big figure at the top of Försäljning and Utgifter: a coloured card
/// with the month's total and a few key numbers below it.
class SummaryHero extends StatelessWidget {
  final String label;
  final Money total;
  final List<(String, String)> stats;

  /// A second row under [stats] (cash and card): label, value and what a tap opens.
  final List<HeroStat> extraStats;
  final Color color;
  final IconData icon;
  const SummaryHero({
    super.key,
    required this.label,
    required this.total,
    required this.stats,
    required this.color,
    required this.icon,
    this.extraStats = const [],
    this.corner,
  });

  /// Something small in the top right corner (the month's days on Försäljning).
  final Widget? corner;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const onColor = Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.28)!],
        ),
      ),
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: onColor.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: onColor),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: t.bodyMedium?.copyWith(color: onColor.withValues(alpha: 0.85)))),
        ]),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(total.format(),
              style: t.headlineMedium?.merge(moneyStyle).copyWith(color: onColor, fontSize: 30, fontWeight: FontWeight.w600)),
        ),
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(height: 1, color: onColor.withValues(alpha: 0.18)),
          const SizedBox(height: 12),
          heroStatsRow(t, [for (final s in stats) HeroStat(s.$1, s.$2)]),
          if (extraStats.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: onColor.withValues(alpha: 0.18)),
            const SizedBox(height: 11),
            heroStatsRow(t, extraStats),
          ],
        ],
      ]),
        if (corner != null) Positioned(top: 0, right: 0, child: corner!),
      ]),
    );
  }
}

/// Month navigation as a white pill: ‹ Oktober 2026 ›.
class MonthPill extends StatelessWidget {
  final String title;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  /// Gets the title's own context, so a picker can open right under it.
  final void Function(BuildContext)? onTitle;
  const MonthPill({super.key, required this.title, required this.onPrevious, required this.onNext, this.onTitle, this.previousLabel = 'Föregående månad', this.nextLabel = 'Nästa månad'});
  /// What the arrows are called: a picker for quarters and years is not about months.
  final String previousLabel, nextLabel;

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.hairline),
        ),
        // Only the month itself opens the picker; everything left or right of it steps a month.
        child: Row(children: [
          _step(previousLabel, AppIcons.chevronLeft, Alignment.centerLeft, onPrevious),
          Builder(builder: (at) => InkWell(
                onTap: onTitle == null ? null : () => onTitle!(at),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(AppIcons.calendar, size: 16, color: AppTheme.muted),
                    const SizedBox(width: 6),
                    Text(title, style: Theme.of(context).textTheme.titleSmall),
                    Icon(AppIcons.expand, size: 16, color: AppTheme.muted),
                  ]),
                ),
              )),
          _step(nextLabel, AppIcons.chevronRight, Alignment.centerRight, onNext),
        ]),
      );

  /// One side of the pill: its arrow at the edge, the whole side a tap target.
  Widget _step(String label, IconData icon, Alignment side, VoidCallback onTap) => Expanded(
        child: Tooltip(
          message: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap,
            child: Align(
              alignment: side,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Icon(icon, size: 20)),
            ),
          ),
        ),
      );
}

/// A section heading with an optional count on the right.
class SectionTitle extends StatelessWidget {
  final String text;
  final String? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Row(children: [
        Expanded(child: Text(text, style: t.titleMedium)),
        if (trailing != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(10)),
            child: Text(trailing!, style: t.labelMedium?.copyWith(color: AppTheme.seed, fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }
}

/// Day number over a short weekday, in a rounded tile: "05 / tis".
class DateBadge extends StatelessWidget {
  final String isoDate;
  final Color? background;
  final Color? color;
  const DateBadge(this.isoDate, {super.key, this.background, this.color});

  static const _weekdays = ['mån', 'tis', 'ons', 'tor', 'fre', 'lör', 'sön'];

  @override
  Widget build(BuildContext context) {
    final d = SwedishDates.parseIso(isoDate);
    final color = this.color ?? AppTheme.seed;
    return Container(
      width: 44,
      height: 46,
      decoration: BoxDecoration(color: background ?? AppTheme.tint, borderRadius: BorderRadius.circular(13)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(d == null ? '–' : d.day.toString().padLeft(2, '0'),
            style: TextStyle(fontSize: 16, height: 1.1, fontWeight: FontWeight.w600, color: color)),
        Text(d == null ? '' : _weekdays[d.weekday - 1],
            style: TextStyle(fontSize: 11, height: 1.2, color: color.withValues(alpha: 0.8))),
      ]),
    );
  }
}

/// A small coloured label: "Obetald", "Skillnad", "Online".
class StatusChip extends StatelessWidget {
  final String text;
  final Color? color;
  final Color? background;
  const StatusChip(this.text, {super.key, this.color, this.background});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: background ?? AppTheme.warningTint, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: color ?? AppTheme.warning)),
      );
}

/// One row in a [LedgerCard]: date badge, title, details, amount.
class LedgerRow extends StatelessWidget {
  final String isoDate;
  final String title;
  final String subtitle;
  final Money amount;
  final List<Widget> chips;

  /// Under the amount, right aligned: what the user still has to do.
  final Widget? amountNote;

  /// Overdue red, unpaid brown; a credit note stays green.
  final Color? amountColor;
  final VoidCallback onTap;
  final Color? badgeBackground;
  final Color? badgeColor;
  const LedgerRow({
    super.key,
    required this.isoDate,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
    this.chips = const [],
    this.amountNote,
    this.amountColor,
    this.badgeBackground,
    this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          DateBadge(isoDate, background: badgeBackground, color: badgeColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
              const SizedBox(height: 2),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              if (chips.isNotEmpty) ...[
                const SizedBox(height: 5),
                Wrap(spacing: 6, runSpacing: 4, children: chips),
              ],
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(amount.format(compact: true),
                style: t.titleSmall?.merge(moneyStyle).copyWith(color: amountColor ?? (amount.isNegative ? AppTheme.seed : null))),
            if (amountNote != null) ...[
              const SizedBox(height: 5),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 120), child: amountNote!),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// White rounded card holding rows with thin dividers between them.
class LedgerCard extends StatelessWidget {
  final List<Widget> children;
  const LedgerCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const Divider(indent: 70),
            c,
          ],
        ]),
      );
}

/// Shares as one stacked bar with a legend: where the money went or came from.
class ShareBar extends StatelessWidget {
  final List<(String, Money)> parts;
  final List<Color> colors;
  const ShareBar({super.key, required this.parts, required this.colors});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final positive = parts.where((p) => p.$2.ore > 0).toList();
    final total = positive.fold<int>(0, (n, p) => n + p.$2.ore);
    if (total <= 0) return const SizedBox.shrink();
    Color colorAt(int i) => colors[i % colors.length];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 12,
              child: Row(children: [
                for (final (i, p) in positive.indexed) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(flex: (p.$2.ore * 1000 ~/ total).clamp(1, 1000), child: Container(color: colorAt(i))),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 12),
          for (final (i, p) in positive.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: colorAt(i), shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text(p.$1, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text('${(p.$2.ore * 100 / total).round()} %', style: t.bodySmall),
                const SizedBox(width: 10),
                // One line, always: a long amount is scaled down instead of breaking.
                SizedBox(
                  width: 108,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(p.$2.format(compact: true), maxLines: 1, softWrap: false, style: moneyStyle),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Eight clearly different hues for sales categories, so no two neighbours in
/// the bar or the list look alike. Warm tones for costs. The bar keeps a small
/// gap between the parts.
const salesPalette = [
  Color(0xFF2FBF8F), Color(0xFFF2C14E), Color(0xFF7C5CFF), Color(0xFF4DA3FF),
  Color(0xFFE56B8A), Color(0xFF8AD16B), Color(0xFF25B7C9), Color(0xFFC48B5A),
];
const costPalette = [
  AppTheme.pumpkin, AppTheme.pumpkinLight, AppTheme.pumpkinPale, Color(0xFF8A5300),
  Color(0xFFD9A066), Color(0xFFB0A08A), Color(0xFFC2410C), Color(0xFFFFD08A),
];

/// Dated rows (newest first) in one fold-out card per week: the days of
/// Försäljning and the invoices of Utgifter. This week is open; in a past
/// month the newest week is.
List<Widget> weekCards(List<(String, Widget)> entries, {required Color color}) {
  if (entries.isEmpty) return const [];
  final groups = <DateTime, List<(String, Widget)>>{};
  for (final e in entries) {
    final d = SwedishDates.parseIso(e.$1);
    final monday = d == null ? DateTime(0) : SwedishDates.mondayOf(d);
    (groups[monday] ??= []).add(e);
  }
  final thisWeek = SwedishDates.mondayOf(DateTime.now());
  final open = groups.containsKey(thisWeek) ? thisWeek : groups.keys.first;
  return [
    for (final MapEntry(key: monday, value: days) in groups.entries)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: monday == open,
            iconColor: color,
            collapsedIconColor: color,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(monday.year == 0 ? 'Utan datum' : 'Vecka ${SwedishDates.isoWeek(monday)}'),
            subtitle: Text([
              if (monday.year != 0)
                '${SwedishDates.mediumDay(SwedishDates.iso(monday))} – '
                    '${SwedishDates.mediumDay(SwedishDates.iso(DateTime(monday.year, monday.month, monday.day + 6)))}',
              '${days.length} st',
            ].join(' · ')),
            children: [
              for (final (i, e) in days.indexed) ...[
                if (i > 0) const Divider(indent: 70),
                e.$2,
              ],
            ],
          ),
        ),
      ),
  ];
}
