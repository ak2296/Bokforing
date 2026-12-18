import 'dart:async';

import 'package:flutter/material.dart';

import '../app/home_widgets.dart';

import '../app/app_controller.dart';
import '../app/settings_keys.dart';
import '../data/balances_store.dart';
import 'settings/accounting_page.dart';
import 'settings/balances_page.dart';
import 'settings/settings_page.dart';
import '../app/month_data.dart';
import '../domain/agi.dart';
import '../domain/closed_days.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/balances.dart';
import '../domain/cost_types.dart';
import '../domain/report_period.dart';
import '../domain/stock_count.dart';
import '../domain/tax_matcher.dart';
import '../data/tax_due_finder.dart';
import 'app_icons.dart';
import 'incomplete_page.dart';
import '../data/year_ledger.dart';
import '../domain/ledger.dart';
import 'reports/agi_page.dart';
import 'reports/moms_file_page.dart';
import 'reports/moms_kontroll.dart';
import 'theme.dart';
import 'unpaid_page.dart';
import 'widgets/ledger_parts.dart';

/// A month's arbetsgivardeklaration that is not marked as paid.
class AgiDue {
  final DateTime month;
  final AgiReturn agi;
  const AgiDue(this.month, this.agi);
  DateTime get due => agi.dueDate;
}

/// What the overview needs besides the month's figures: the arbetsgivardeklaration still
/// to pay and the days without a Z-report.
class DashboardTodo {
  final List<AgiDue> agi;
  final List<String> missingZ;

  /// Moms that is calculated and not marked as paid, with its last day.
  final List<TaxDue> vat;

  /// Settings the app needs that are not filled in.
  final Set<Setup> setup;

  /// The last day of the year when the stock is to be counted (last week of the year), or null.
  final String? stockDue;
  const DashboardTodo(this.agi, this.missingZ, {this.vat = const [], this.setup = const {}, this.stockDue});

  static Future<DashboardTodo> load(AppController c, {DateTime? now}) async {
    final today = now ?? DateTime.now();
    final paid = await c.repo.taxPaymentsOf(TaxPayment.agi);
    final agi = <AgiDue>[];
    for (final back in [1, 0]) {
      final m = DateTime(today.year, today.month - back, 1);
      final tag = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      if (paid.containsKey(tag)) continue;
      final slips = await c.repo.payslipsBetween(SwedishDates.iso(m), SwedishDates.iso(DateTime(m.year, m.month + 1, 0)));
      if (slips.isEmpty) continue;
      final r = AgiReturn.fromPayslips(m.year, m.month, slips);
      if (r.toPay > 0) agi.add(AgiDue(m, r));
    }
    final key = SwedishDates.monthKey(today.year, today.month);
    final sales = await c.repo.dailySalesBetween('$key-01', '$key-31');
    final cover = ZCoverage.of(year: today.year, month: today.month, today: today, scannedDates: {for (final s in sales) s.businessDate}, closed: await c.repo.closedDays());
    final vat = <TaxDue>[];
    try {
      for (final d in await openTaxDues(c.repo, SwedishDates.iso(today.subtract(const Duration(days: 120))), SwedishDates.iso(today))) {
        if (d.kind == TaxPayment.moms && d.dueDate != null && d.amount.ore > 0) vat.add(d);
      }
    } on Object {
      // The overview works without the moms line.
    }
    final profile = await c.repo.profile();
    final balances = await loadBalances(c.repo);
    final closings = await loadClosingStocks(c.repo);
    var stockDue = stockCountDue(today, balances.date, closings);
    // Only a business that has stock: an entered stock, an earlier count or purchases of goods this year.
    if (stockDue != null &&
        !balances.entries.any((e) => e.kind == BalanceKind.stock) &&
        closings.isEmpty) {
      final end = DateTime.parse(stockDue);
      final from = SwedishDates.iso(DateTime(end.year - 1, end.month, end.day + 1));
      final bought = (await c.repo.invoicesBetween(from, stockDue)).any((i) => i.costType == CostType.goods.key);
      if (!bought) stockDue = null;
    }
    final setup = <Setup>{
      if (profile.name.trim().isEmpty || profile.orgNumber.trim().isEmpty || await c.repo.companyForm() == null) Setup.company,
      if (!await c.repo.boolSetting(SettingsKeys.noTill) && (await c.repo.categories()).isEmpty) Setup.categories,
      if (((await c.repo.setting(SettingsKeys.accountantEmail)) ?? '').trim().isEmpty) Setup.accountant,
      if (balances.isEmpty) Setup.balances,
    };
    return DashboardTodo(agi, cover.missing, vat: vat, setup: setup, stockDue: stockDue);
  }
}

String _kr(int v) => Money.kr(v).format(compact: true);

enum Setup {
  company('Fyll i företagsuppgifter', 'Namn, organisationsnummer och företagsform'),
  categories('Lägg till försäljningskategorier', 'Behövs för att dela upp försäljningen'),
  accountant('Lägg till din redovisare', 'E-post dit underlaget skickas'),
  balances('Fyll i ingående balanser', 'Behövs för balansräkningen');

  final String title;
  final String sub;
  const Setup(this.title, this.sub);
}

class _Item {
  final int rank;
  final IconData icon;
  final Color tone;
  final Color tint;
  final String title;
  final String sub;
  final VoidCallback onTap;

  /// Which line this is, for a tap on the home screen widget; [date] is added there.
  final String key;
  final String? date;
  const _Item(this.rank, this.icon, this.tone, this.tint, this.title, this.sub, this.onTap, {required this.key, this.date});
}

/// What needs the owner now, most urgent first, and the settings not filled in.
(List<_Item>, List<_Item>) _todoItems(BuildContext context, List<Invoice> unpaid, DashboardTodo todo, int incomplete, YearMonth ym) {
  final today = DateTime.now();
  void open(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  final late = [for (final i in unpaid) if ((daysUntil(i.dueDate) ?? 1) < 0) i];
  final soon = [for (final i in unpaid) if ((daysUntil(i.dueDate) ?? 99) >= 0 && (daysUntil(i.dueDate) ?? 99) <= 3) i];
  final items = <_Item>[
    if (late.isNotEmpty)
      _Item(0, AppIcons.warning, AppTheme.danger, AppTheme.dangerTint, '${late.length} ${late.length == 1 ? 'räkning har' : 'räkningar har'} förfallit',
          'Tillsammans ${_kr(late.fold(0, (s, i) => s + i.total.ore ~/ 100))}', () => open(const UnpaidPage()), key: 'late'),
    for (final a in todo.agi)
      if (a.due.isBefore(DateTime(today.year, today.month, today.day)) || a.due.difference(today).inDays <= 7)
        _Item(
            a.due.isBefore(DateTime(today.year, today.month, today.day)) ? 0 : 1,
            AppIcons.people,
            a.due.isBefore(DateTime(today.year, today.month, today.day)) ? AppTheme.danger : AppTheme.warning,
            a.due.isBefore(DateTime(today.year, today.month, today.day)) ? AppTheme.dangerTint : AppTheme.warningTint,
            'Arbetsgivardeklaration ${SwedishDates.months[a.month.month - 1]}',
            'Senast ${SwedishDates.mediumDay(SwedishDates.iso(a.due))} · ${_kr(a.agi.toPay)}',
            () => open(_agiLoader(a.month)), key: 'agi-${a.month.year}-${a.month.month}', date: SwedishDates.shortDay(SwedishDates.iso(a.due))),
    for (final v in todo.vat)
      if (SwedishDates.parseIso(v.dueDate!)!.difference(DateTime(today.year, today.month, today.day)).inDays <= 7)
        _Item(
            SwedishDates.parseIso(v.dueDate!)!.isBefore(DateTime(today.year, today.month, today.day)) ? 0 : 1,
            AppIcons.cloudUpload,
            SwedishDates.parseIso(v.dueDate!)!.isBefore(DateTime(today.year, today.month, today.day)) ? AppTheme.danger : AppTheme.warning,
            SwedishDates.parseIso(v.dueDate!)!.isBefore(DateTime(today.year, today.month, today.day)) ? AppTheme.dangerTint : AppTheme.warningTint,
            v.label,
            'Senast ${SwedishDates.mediumDay(v.dueDate!)} · ${_kr(v.amount.ore ~/ 100)}',
            () => open(_MomsLoader(v)), key: 'vat-${v.tag}', date: SwedishDates.shortDay(v.dueDate!)),
    if (soon.isNotEmpty)
      _Item(1, AppIcons.schedule, AppTheme.warning, AppTheme.warningTint, '${soon.length} ${soon.length == 1 ? 'räkning förfaller' : 'räkningar förfaller'} inom 3 dagar',
          'Tillsammans ${_kr(soon.fold(0, (s, i) => s + i.total.ore ~/ 100))}', () => open(const UnpaidPage()), key: 'soon'),
    if (todo.missingZ.isNotEmpty)
      _Item(
          2,
          AppIcons.scan,
          AppTheme.warning,
          AppTheme.warningTint,
          '${todo.missingZ.length} ${todo.missingZ.length == 1 ? 'dag saknar' : 'dagar saknar'} Z-rapport',
          todo.missingZ.length == 1 ? 'Skanna Z-rapporten för ${SwedishDates.shortDay(todo.missingZ.first)}' : 'Äldst: ${SwedishDates.shortDay(todo.missingZ.first)}',
          // One day: straight to the Skanna page. Several: the Kontroll list, where each opens it.
          todo.missingZ.length == 1
              ? () => AppScope.read(context).tabRequests.value = 2
              : () => open(_PeriodLoader(month: DateTime(today.year, today.month, 1), builder: (p, _) => Scaffold(appBar: AppBar(title: const Text('Kontroll')), body: ControlTab(period: p)))), key: 'missingz'),
    if (todo.stockDue != null)
      _Item(1, AppIcons.inbox, AppTheme.warning, AppTheme.warningTint, 'Räkna lagret',
          'Sista dagen på året är ${SwedishDates.mediumDay(todo.stockDue!)}. Det styr årets resultat.', () => open(const BalancesPage()), key: 'stock'),
    if (incomplete > 0)
      _Item(2, AppIcons.edit, AppTheme.fix, AppTheme.fixTint, '$incomplete ${incomplete == 1 ? 'faktura saknar' : 'fakturor saknar'} uppgifter', 'Tryck för att fylla i det som saknas',
          () => open(IncompletePage(from: ym.firstDay, to: ym.lastDay, period: ym.title)), key: 'incomplete'),
  ]..sort((a, b) => a.rank.compareTo(b.rank));

  // The settings come after what is due, and are never pushed off the card by it.
  final setup = [
    for (final s in Setup.values)
      if (todo.setup.contains(s))
        _Item(3, AppIcons.settings, AppTheme.muted, AppTheme.hairline, s.title, s.sub, () => open(switch (s) {
              Setup.company => const CompanyPage(),
              Setup.categories => const CategoriesPage(),
              Setup.accountant => const AccountingPage(),
              Setup.balances => const BalancesPage(),
            }), key: s.name),
  ];
  return (items, setup);
}

/// Opens the line [key] of "Att göra" (a tap on the widget). False when it is gone, e.g. paid.
Future<bool> openTodo(BuildContext context, String key) async {
  final c = AppScope.read(context);
  final ym = YearMonth.now();
  final unpaid = await c.repo.unpaidInvoices();
  final todo = await DashboardTodo.load(c);
  final month = await MonthData.load(c, ym);
  if (!context.mounted) return false;
  final (items, setup) = _todoItems(context, unpaid, todo, month.invoices.where((i) => i.isIncomplete).length, ym);
  final item = [...items, ...setup].where((i) => i.key == key).firstOrNull;
  item?.onTap();
  return item != null;
}

/// "Att göra": what needs the owner now, most urgent first. A green line when nothing does.
class TodoCard extends StatelessWidget {
  final List<Invoice> unpaid;
  final DashboardTodo todo;
  final int incomplete;
  final YearMonth ym;
  const TodoCard({super.key, required this.unpaid, required this.todo, required this.incomplete, required this.ym});

  @override
  Widget build(BuildContext context) {
    final (items, setup) = _todoItems(context, unpaid, todo, incomplete, ym);
    unawaited(pushTodoWidget([
      for (final i in [...items, ...setup]) (key: i.key, text: i.title, date: i.date),
    ]));
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Att göra', trailing: '${items.length}'),
      _rows(context, items.take(4)),
    ]);
  }
}

/// "Kom igång": the settings not filled in, apart from what is due.
class SetupCard extends StatelessWidget {
  final DashboardTodo todo;
  final YearMonth ym;
  const SetupCard({super.key, required this.todo, required this.ym});

  @override
  Widget build(BuildContext context) {
    final (_, setup) = _todoItems(context, const [], todo, 0, ym);
    if (setup.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Kom igång', trailing: '${setup.length} ${setup.length == 1 ? 'uppgift' : 'uppgifter'}'),
      _rows(context, setup),
    ]);
  }
}

Widget _rows(BuildContext context, Iterable<_Item> items) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 6),
        for (final i in items)
          InkWell(
            onTap: i.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                Container(width: 34, height: 34, decoration: BoxDecoration(color: i.tint, borderRadius: BorderRadius.circular(11)), child: Icon(i.icon, size: 18, color: i.tone)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.title, style: t.titleSmall),
                    Text(i.sub, style: t.bodySmall),
                  ]),
                ),
                Icon(AppIcons.chevronRight, size: 18, color: AppTheme.muted),
              ]),
            ),
          ),
        const SizedBox(height: 6),
      ]),
    );
}

/// Opens a page for a month with the period that month is in.
class _PeriodLoader extends StatelessWidget {
  final DateTime month;
  final Widget Function(ReportPeriod period, BusinessProfile profile) builder;
  const _PeriodLoader({required this.month, required this.builder});

  Future<(int, BusinessProfile)> _load(AppController c) async => (await c.repo.fiscalStartMonth(), await c.repo.profile());

  @override
  Widget build(BuildContext context) => FutureBuilder<(int, BusinessProfile)>(
        future: _load(AppScope.read(context)),
        builder: (context, s) => s.data == null
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : builder(ReportPeriod.containing(PeriodKind.month, month, s.data!.$1), s.data!.$2),
      );
}

/// The moms of a due period, with its file and the "Betald" card: where an overdue moms is
/// dealt with.
class _MomsLoader extends StatelessWidget {
  final TaxDue due;
  const _MomsLoader(this.due);

  Future<(ReportPeriod, Ledger, BusinessProfile)> _load(AppController c) async {
    final kind = due.tag.contains('-K') ? PeriodKind.quarter : (due.tag.length == 7 ? PeriodKind.month : PeriodKind.year);
    final p = ReportPeriod.containing(kind, DateTime.parse(due.periodEnd), await c.repo.fiscalStartMonth());
    return (p, await loadLedgerBetween(c.repo, p.from, p.to), await c.repo.profile());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(ReportPeriod, Ledger, BusinessProfile)>(
        future: _load(AppScope.read(context)),
        builder: (context, s) => s.data == null
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : MomsFilePage(period: s.data!.$1, ledger: s.data!.$2, profile: s.data!.$3),
      );
}

Widget _agiLoader(DateTime month) => _PeriodLoader(month: month, builder: (p, profile) => AgiPage(period: p, profile: profile));

/// "Kommande betalningar": bills and arbetsgivardeklaration due in the next 30 days
/// (and anything late), soonest first, with the total.
class UpcomingCard extends StatelessWidget {
  final List<Invoice> unpaid;
  final DashboardTodo todo;
  const UpcomingCard({super.key, required this.unpaid, required this.todo});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final today = DateTime.now();
    final day0 = DateTime(today.year, today.month, today.day);
    final rows = <(DateTime, String, String, int, VoidCallback)>[];
    for (final i in unpaid) {
      final d = i.dueDate == null ? null : SwedishDates.parseIso(i.dueDate!);
      if (d == null || d.difference(day0).inDays > 30) continue;
      rows.add((d, i.supplier.isEmpty ? 'Faktura' : i.supplier, 'Faktura', i.total.ore ~/ 100, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UnpaidPage()))));
    }
    for (final a in todo.agi) {
      if (a.due.difference(day0).inDays > 30) continue;
      rows.add((a.due, 'Arbetsgivardeklaration ${SwedishDates.months[a.month.month - 1]}', 'Skattekontot', a.agi.toPay, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _agiLoader(a.month)))));
    }
    for (final v in todo.vat) {
      final d = SwedishDates.parseIso(v.dueDate!)!;
      if (d.difference(day0).inDays > 30) continue;
      rows.add((d, v.label, 'Skattekontot', v.amount.ore ~/ 100, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _MomsLoader(v)))));
    }
    if (rows.isEmpty && unpaid.isEmpty) return const SizedBox.shrink();
    rows.sort((a, b) => a.$1.compareTo(b.$1));
    final owed = unpaid.fold(0, (s, i) => s + i.total.ore ~/ 100);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Kommande betalningar', trailing: unpaid.isEmpty ? null : '${unpaid.length} ${unpaid.length == 1 ? 'faktura' : 'fakturor'}'),
      Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (unpaid.isNotEmpty)
          InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UnpaidPage())),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Row(children: [
                Expanded(child: Text('Att betala', style: t.titleSmall?.copyWith(color: AppTheme.seed))),
                Text(_kr(owed), style: t.titleMedium?.merge(moneyStyle)),
                const SizedBox(width: 4),
                Icon(AppIcons.chevronRight, size: 18, color: AppTheme.seed),
              ]),
            ),
          ),
        for (final r in rows.take(5))
          InkWell(
            onTap: r.$5,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(children: [
                SizedBox(
                  width: 46,
                  child: Column(children: [
                    Text('${r.$1.day}', style: t.titleMedium?.copyWith(color: r.$1.isBefore(day0) ? AppTheme.danger : null)),
                    Text(SwedishDates.shortMonths[r.$1.month - 1], style: t.bodySmall?.copyWith(color: r.$1.isBefore(day0) ? AppTheme.danger : AppTheme.muted)),
                  ]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                    Text(r.$1.isBefore(day0) ? 'Förfallen · ${r.$3}' : r.$3, style: t.bodySmall?.copyWith(color: r.$1.isBefore(day0) ? AppTheme.danger : null)),
                  ]),
                ),
                Text(_kr(r.$4), style: t.titleSmall?.merge(moneyStyle)),
              ]),
            ),
          ),
        if (rows.length > 5) Padding(padding: const EdgeInsets.fromLTRB(14, 2, 14, 8), child: Text('+ ${rows.length - 5} till', style: t.bodySmall)),
        const SizedBox(height: 4),
      ]),
      ),
    ]);
  }
}
