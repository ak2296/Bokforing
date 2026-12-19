import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../data/bank_match_store.dart';
import '../domain/cash_summary.dart';
import '../domain/closed_days.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'app_icons.dart';
import 'bank_match_page.dart';
import 'harvest.dart'; // HARVEST
import 'record_details.dart';
import 'scan/scan_flow.dart';
import 'theme.dart';
import 'widgets/period_sheet.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';
import 'widgets/ledger_parts.dart';
import 'widgets/blur_overlay.dart';

class SalesPage extends StatefulWidget {
  const SalesPage({super.key});

  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends State<SalesPage> {
  YearMonth get _ym => AppScope.read(context).month.value;
  set _ym(YearMonth v) => AppScope.read(context).month.value = v;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<YearMonth>(
        valueListenable: AppScope.read(context).month,
        builder: (context, _, _) => _page(),
      );

  Widget _page() => Reloading<(MonthData, ClosedDays, BankMatchFlags)>(
        deps: _ym.title,
        loader: (c) async => (await MonthData.load(c, _ym), await c.repo.closedDays(), await loadBankMatch(c.repo)),
        builder: (context, data) {
          final (m, closed, flags) = data;
          final cash = CashSummary.of(m.sales, m.invoices, online: m.online, deposits: m.deposits, payslips: m.payslips);
          final r = m.report;
          final coverage = ZCoverage.of(
            year: _ym.year,
            month: _ym.month,
            today: DateTime.now(),
            scannedDates: {for (final d in m.sales) d.businessDate},
            closed: closed,
          );
          final categories = [
            for (final c in r.columns) (c.name, r.columnTotals[c.key] ?? Money.zero),
            if (!r.totalOnline.isZero) ('Online', r.totalOnline),
            if (!r.totalGames.isZero) ('Svenska Spel', r.totalGames),
            if (!r.totalBilled.isZero) ('Fakturor', r.totalBilled),
          ]..sort((a, b) => b.$2.ore.compareTo(a.$2.ore));
          final withDifference = m.sales.where((d) => d.hasDifference).length;
          // Z-reports, online payouts and own invoices together, newest first.
          final entries = <(String, Widget)>[
            for (final d in m.sales)
              (
                d.businessDate,
                LedgerRow(
                  isoDate: d.businessDate,
                  title: (d.zNumber ?? '').isEmpty ? 'Z-rapport' : 'Z-rapport ${d.zNumber}',
                  subtitle: 'Moms ${d.outputVat.format(compact: true)}',
                  amount: d.detailedTotal,
                  chips: [if (d.hasDifference) StatusChip('Skillnad ${d.difference.format(compact: true)}')],
                  badgeBackground: AppTheme.salesTint,
                  badgeColor: AppTheme.sales,
                  onTap: () => openRecord(context, 'z', d.id!),
                ),
              ),
            for (final o in m.online)
              (
                o.paymentDate,
                LedgerRow(
                  isoDate: o.paymentDate,
                  title: o.partner.isEmpty ? (o.isGame ? 'Svenska Spel' : 'Onlineförsäljning') : o.partner,
                  subtitle: o.isGame
                      ? [
                          if (o.documentNumber.isNotEmpty) o.documentNumber,
                          'Kassa ${o.cash!.format(compact: true)}',
                          'Bank ${(o.settlement ?? Money.zero).format(compact: true)}',
                        ].join(' · ')
                      : [
                          if (o.documentNumber.isNotEmpty) 'Nr ${o.documentNumber}',
                          'Moms ${o.vat.format(compact: true)}',
                        ].join(' · '),
                  amount: o.amount,
                  chips: [StatusChip(o.isGame ? 'Spel' : 'Online', color: AppTheme.onlineChipText, background: AppTheme.onlineChip)],
                  amountColor: AppTheme.onlineAmount,
                  // The same blue date badge as a Z-report; the chip and the amount set it apart.
                  badgeBackground: AppTheme.salesTint,
                  badgeColor: AppTheme.sales,
                  onTap: () => openRecord(context, 'online', o.id!),
                ),
              ),
            for (final b in m.billed)
              (
                b.invoiceDate,
                LedgerRow(
                  isoDate: b.invoiceDate,
                  title: b.customer.isEmpty ? 'Försäljningsfaktura' : b.customer,
                  subtitle: [
                    if (b.invoiceNumber.isNotEmpty) 'Nr ${b.invoiceNumber}',
                    'Moms ${b.vatTotal.format(compact: true)}',
                  ].join(' · '),
                  amount: b.total,
                  chips: [
                    StatusChip(b.paid ? 'Faktura, betald' : 'Faktura', color: AppTheme.onlineChipText, background: AppTheme.onlineChip)
                  ],
                  amountColor: AppTheme.onlineAmount,
                  badgeBackground: AppTheme.salesTint,
                  badgeColor: AppTheme.sales,
                  onTap: () => openRecord(context, 'sale', b.id!),
                ),
              ),
          ]..sort((a, b) => b.$1.compareTo(a.$1));

          return AdaptiveList(
            left: [
              MonthPill(
                title: _ym.title,
                onTitle: (at) async {
                  final p = await pickMonth(at, _ym.year, _ym.month);
                  if (p != null && mounted) setState(() => _ym = YearMonth(p.$1, p.$2));
                },
                onPrevious: () => setState(() => _ym = _ym.previous),
                onNext: () => setState(() => _ym = _ym.next),
              ),
              const SizedBox(height: 12),
              SummaryHero(
                label: 'Försäljning',
                total: r.totalAllSales,
                icon: AppIcons.register,
                color: AppTheme.sales,
                stats: [
                  ('Utgående moms', r.totalOutputVat.format(compact: true)),
                  if (!closed.noTill) ('Z-rapporter', coverage.text),
                  ('Online', r.totalOnline.format(compact: true)),
                ],
                extraStats: [
                  HeroStat('Kontant', cash.cashIn.format(compact: true)),
                  HeroStat('Kort och Swish', cash.cardIn.format(compact: true)),
                  HeroStat('Mot bank', flags.zText(m.sales),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankMatchPage(invoices: false)))),
                ],
                corner: closed.noTill ? null : HarvestDays(year: _ym.year, month: _ym.month, scanned: {for (final d in m.sales) d.businessDate}, closed: closed), // HARVEST
              ),
              if (coverage.missing.isNotEmpty) ...[
                const SizedBox(height: 10),
                _Notice(
                  coverage.missing.length == 1 ? 'En Z-rapport saknas' : '${coverage.missing.length} Z-rapporter saknas',
                  coverage.missing.length == 1
                      ? 'Skanna Z-rapporten för ${SwedishDates.mediumDay(coverage.missing.first)}.'
                      : 'Äldst: ${SwedishDates.mediumDay(coverage.missing.first)}.',
                  onTap: () => showMissingZ(context, coverage.missing),
                ),
              ],
              if (withDifference > 0) ...[
                const SizedBox(height: 10),
                _Notice(
                  '$withDifference ${withDifference == 1 ? 'Z-rapport har' : 'Z-rapporter har'} skillnad',
                  'Raderna och totalen stämmer inte. Öppna och kontrollera.',
                ),
              ],
              if (categories.any((c) => c.$2.ore > 0)) ...[
                const SectionTitle('Per kategori'),
                ShareBar(parts: categories, colors: salesPalette),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.sales,
                  side: BorderSide(color: AppTheme.sales, width: 1.5),
                ),
                icon: const Icon(AppIcons.file, size: 18),
                label: const Text('Matcha försäljning mot bankfil'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankMatchPage(invoices: false))),
              ),
            ],
            right: [
              SectionTitle('Dagar', trailing: entries.isEmpty ? null : '${entries.length} st'),
              if (entries.isEmpty)
                const _Empty(icon: AppIcons.register, text: 'Ingen försäljning den här månaden.')
              else
                ...weekCards(entries, color: AppTheme.sales),
            ],
          );
        },
      );
}

class _Notice extends StatelessWidget {
  final String title;
  final String detail;

  /// When set the whole card is tappable (it opens a box to choose in).
  final VoidCallback? onTap;
  const _Notice(this.title, this.detail, {this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: AppTheme.warningTint,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppTheme.warningBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(AppIcons.warning, size: 18, color: AppTheme.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(color: AppTheme.warning, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  Text(detail, style: TextStyle(color: AppTheme.warning, fontSize: 12.5)),
                ]),
              ),
              if (onTap != null) Icon(AppIcons.chevronRight, size: 18, color: AppTheme.warning),
            ]),
          ),
        ),
      );
}

/// The box that opens from the alert: for the oldest day without a Z-report the
/// owner chooses to scan it or to say the shop was closed that day. The x in the
/// corner closes it without changing anything.
Future<void> showMissingZ(BuildContext context, List<String> missing) async {
  final controller = AppScope.read(context);
  final days = [...missing];
  while (days.isNotEmpty && context.mounted) {
    final day = days.first;
    final d = SwedishDates.parseIso(day);
    const names = ['måndag', 'tisdag', 'onsdag', 'torsdag', 'fredag', 'lördag', 'söndag'];
    if (!context.mounted) return;
    final choice = await showBlurDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 8, 8, 0),
        title: Row(children: [
          const Expanded(child: Text('Z-rapport saknas')),
          IconButton(
            tooltip: 'Stäng',
            icon: const Icon(AppIcons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${d == null ? day : '${names[d.weekday - 1]} ${SwedishDates.mediumDay(day)}'}'
              '${days.length > 1 ? ' (och ${days.length - 1} dagar till)' : ''}'),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(AppIcons.scan),
              label: const Text('Skanna Z-rapporten'),
              onPressed: () => Navigator.pop(context, 'scan'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(AppIcons.checkCircle),
              label: const Text('Butiken var stängd'),
              onPressed: () => Navigator.pop(context, 'closed'),
            ),
          ),
        ]),
      ),
    );
    if (choice == 'scan') {
      if (context.mounted) await startScan(context);
      return;
    }
    if (choice != 'closed') return; // x: nothing changes
    await controller.repo.saveClosedDays((await controller.repo.closedDays()).withDate(day));
    controller.dataChanged();
    days.removeAt(0);
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Empty({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          child: Column(children: [
            IconTile(icon),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}
