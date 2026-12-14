import 'package:flutter/material.dart';

import 'app_icons.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/report_period.dart';
import 'theme.dart';
import 'widgets/period_sheet.dart';
import 'widgets/registration_tile.dart';
import 'widgets/common.dart';

/// The registrations of one year, folded by the month of the document, newest first.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  /// Null until a year is picked: then the newest year with a record is shown.
  int? _year;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Historik')),
        body: Reloading<List<RegistrationSummary>>(
          loader: (c) => c.repo.recentRegistrations(limit: 100000),
          builder: (context, list) {
            if (list.isEmpty) return const EmptyState(icon: AppIcons.history, text: 'Inga registreringar ännu.');
            final sorted = [...list]..sort((a, b) => b.date.compareTo(a.date));
            final year = _year ?? int.parse(sorted.first.date.substring(0, 4));
            final months = <int, List<RegistrationSummary>>{};
            for (final e in sorted) {
              if (e.date.startsWith('$year-')) (months[int.parse(e.date.substring(5, 7))] ??= []).add(e);
            }
            final t = Theme.of(context).textTheme;
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(tooltip: 'Föregående år', icon: const Icon(AppIcons.chevronLeft), onPressed: () => setState(() => _year = year - 1)),
                Builder(builder: (at) => TextButton.icon(
                  onPressed: () async {
                    final p = await pickPeriod(at, ReportPeriod(PeriodKind.year, year, 0, 1));
                    if (p != null && mounted) setState(() => _year = p.fyStartYear);
                  },
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(AppIcons.expand, size: 16),
                  label: Text('$year', style: t.titleMedium),
                )),
                IconButton(tooltip: 'Nästa år', icon: const Icon(AppIcons.chevronRight), onPressed: () => setState(() => _year = year + 1)),
              ]),
              if (months.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text('Inga registreringar $year.', textAlign: TextAlign.center, style: t.bodyMedium),
                ),
              for (final (i, m) in months.entries.indexed)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    key: PageStorageKey('$year-${m.key}'),
                    initiallyExpanded: i == 0,
                    shape: const Border(),
                    title: Text(SwedishDates.monthTitle(year, m.key), style: t.titleSmall),
                    subtitle: Text('${m.value.length} st', style: t.bodySmall?.copyWith(color: AppTheme.muted)),
                    childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [for (final e in m.value) RegistrationTile(entry: e, showStatus: true)],
                  ),
                ),
            ]);
          },
        ),
      );
}
