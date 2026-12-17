import 'package:flutter/material.dart';

import '../../app/app_controller.dart';

import '../../data/bank_match_store.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/report_period.dart';
import '../../export/redovisar_package.dart';
import '../app_icons.dart';
import '../bank_match_page.dart';
import '../theme.dart';
import '../unpaid_page.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'package_page.dart';
import 'report_hero.dart';

/// The Kontroll tab: everything to look at before the period is handed over, in one list.
/// Each point opens where it is fixed.
class ControlTab extends StatelessWidget {
  final ReportPeriod period;
  const ControlTab({super.key, required this.period});

  @override
  Widget build(BuildContext context) => Reloading<(PackageData, int, BankMatchFlags, List<DailySales>, List<Invoice>)>(
        deps: '${period.kind.name} ${period.fileTag}',
        loader: (c) async => (
          await loadPackage(c, period),
          // Only the overdue invoices that belong to the period, like every other point here.
          (await c.repo.unpaidInvoices())
              .where((i) => (daysUntil(i.dueDate) ?? 1) < 0 && i.bookingDate.compareTo(period.from) >= 0 && i.bookingDate.compareTo(period.to) <= 0)
              .length,
          await loadBankMatch(c.repo),
          await c.repo.dailySalesBetween(period.from, period.to),
          await c.repo.invoicesBetween(period.from, period.to),
        ),
        builder: (context, data) {
          final (d, overdue, flags, sales, invoices) = data;
          final t = Theme.of(context).textTheme;
          final missing = d.issues.where((i) => i.text.startsWith('Z-rapport saknas') || i.text.contains('dagar till saknar')).length;
          final fill = d.issues.where((i) => i.target == IssueTarget.invoice).length;
          final open = d.issues.length + (overdue > 0 ? 1 : 0);
          Widget good(String title, String sub) => _Tile(title: title, sub: sub, status: CheckStatus.ok);
          return AdaptiveList(
            left: [
              ReportHero(
                color: AppTheme.control,
                label: 'Att se över, ${period.title}',
                value: open == 0 ? 'Allt ser bra ut' : '$open ${open == 1 ? 'sak' : 'saker'}',
                chips: [if (!d.noTill) ('Z-rapporter saknas', '$missing'), ('Att fylla i', '$fill'), ('Förfallna', '$overdue')],
              ),
              const SizedBox(height: 12),
            ],
            right: [
              if (!d.noTill) _Group('Z-rapporter', [
                for (final i in d.issues)
                  if (i.target == IssueTarget.zReport || i.target == IssueTarget.none) _issue(context, i),
              ], good: good('Z-rapporter', 'Alla öppna dagar har en rapport som stämmer')),
              _Group('Fakturor', [
                for (final i in d.issues)
                  if (i.target == IssueTarget.invoice) _issue(context, i),
                if (overdue > 0) _Tile(title: '$overdue ${overdue == 1 ? 'faktura har' : 'fakturor har'} förfallit', sub: 'Obetalda fakturor, tryck för listan', status: CheckStatus.wrong, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UnpaidPage()))),
              ], good: good('Fakturor', 'Inget att fylla i och inga har förfallit')),
              _Group('Balans', [
                for (final i in d.issues)
                  if (i.target == IssueTarget.balances) _issue(context, i),
              ], good: good('Balans', 'Inget att se över')),
              _Group('Bank', [_bankTile(context, flags, sales, invoices)], good: const SizedBox.shrink()),
              const SizedBox(height: 8),
              Text('Det här är samma punkter som i Redovisarpaket. Sådant du inte kan rätta kan du godkänna där.', style: t.bodySmall),
            ],
          );
        },
      );

  Widget _issue(BuildContext context, ReviewIssue i) => _Tile(
        title: i.text,
        sub: switch (i.target) {
          IssueTarget.zReport => 'Tryck för att öppna Z-rapporten',
          IssueTarget.invoice => 'Tryck för att fylla i fakturan',
          IssueTarget.balances => 'Tryck för att lägga in ingående balanser',
          IssueTarget.none => 'Tryck för att skanna Z-rapporten, eller markera dagen som stängd under Inställningar',
        },
        status: issueStatus(i),
        onTap: i.target == IssueTarget.none
            ? () {
                // The Skanna page, where the paper is chosen, not the camera.
                Navigator.of(context).popUntil((r) => r.isFirst);
                AppScope.read(context).tabRequests.value = 2;
              }
            : () => openReviewIssue(context, i),
      );
}

/// One kind of point in Kontroll under its heading with how many there are, or a green
/// line when there is nothing.
class _Group extends StatelessWidget {
  final String title;
  final List<Widget> items;
  final Widget good;
  const _Group(this.title, this.items, {required this.good});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(children: [
            Expanded(child: Text(title.toUpperCase(), style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4))),
            if (items.length > 1) Text('${items.length}', style: t.labelMedium?.copyWith(color: AppTheme.muted)),
          ]),
        ),
        if (items.isEmpty) good else ...items,
      ]),
    );
  }
}

/// How a point in Kontroll stands: green when it is fine, yellow when a document or
/// file is missing, violet when a registered document has fields to fill in (as
/// elsewhere in the app), red when something registered is wrong.
enum CheckStatus { ok, missing, fill, wrong }

/// Missing Z-reports and missing opening balances are yellow, invoices with fields to
/// fill in violet; a Z-report whose rows differ from its total and balances that don't
/// add up are red.
CheckStatus issueStatus(ReviewIssue i) => switch (i.target) {
      IssueTarget.zReport => CheckStatus.wrong,
      IssueTarget.invoice => CheckStatus.fill,
      IssueTarget.balances => i.text.contains('stämmer inte') ? CheckStatus.wrong : CheckStatus.missing,
      _ => CheckStatus.missing,
    };

/// Card takings against the bank: yellow without a bank file (or with days it did not
/// cover), red when a day's deposit was not found, green when every day was found.
(CheckStatus, String) bankCheck(BankMatchFlags flags, List<DailySales> sales) {
  final days = [for (final d in sales) if ((d.card ?? Money.zero) > Money.zero) d.businessDate];
  final found = days.where((d) => flags.z[d] == true).length;
  final notFound = days.where((d) => flags.z[d] == false).length;
  final unchecked = days.length - found - notFound;
  if (days.isEmpty) return (CheckStatus.ok, 'Inga kortbetalningar i perioden');
  if (found + notFound == 0) return (CheckStatus.missing, 'Ingen bankfil inläst. Läs in en bankfil på Försäljning eller Utgifter.');
  final text = '$found av ${days.length} Z-rapportdagar stämmer'
      '${notFound > 0 ? ', $notFound hittades inte i banken' : ''}'
      '${unchecked > 0 ? ', $unchecked inte kontrollerade (bankfilen räcker inte)' : ''}';
  return (notFound > 0 ? CheckStatus.wrong : unchecked > 0 ? CheckStatus.missing : CheckStatus.ok, text);
}

/// Receipts and invoices paid from the bank or by card against payments in the bank file.
(CheckStatus, String) invoiceBankCheck(BankMatchFlags flags, List<Invoice> list) {
  final ids = [for (final i in list) if (i.paid && i.bankPart > Money.zero && i.id != null) i.id!];
  final found = ids.where((i) => flags.invoices[i] == true).length;
  final notFound = ids.where((i) => flags.invoices[i] == false).length;
  final unchecked = ids.length - found - notFound;
  if (ids.isEmpty) return (CheckStatus.ok, 'Inga betalningar med bank eller kort i perioden');
  if (found + notFound == 0) return (CheckStatus.missing, 'Ingen bankfil inläst. Läs in en bankfil på Försäljning eller Utgifter.');
  final text = '$found av ${ids.length} betalningar hittades'
      '${notFound > 0 ? ', $notFound hittades inte i banken' : ''}'
      '${unchecked > 0 ? ', $unchecked inte kontrollerade (bankfilen räcker inte)' : ''}';
  return (notFound > 0 ? CheckStatus.wrong : unchecked > 0 ? CheckStatus.missing : CheckStatus.ok, text);
}

Widget _bankTile(BuildContext context, BankMatchFlags flags, List<DailySales> sales, List<Invoice> invoices) {
  void open(bool inv) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BankMatchPage(invoices: inv)));
  final (status, text) = bankCheck(flags, sales);
  final (istatus, itext) = invoiceBankCheck(flags, invoices);
  return Column(children: [
    _Tile(title: 'Försäljning mot bank', sub: '$text. Tryck för att se varför något inte stämmer.', status: status, onTap: () => open(false)),
    _Tile(title: 'Utgifter mot bank', sub: '$itext. Tryck för att se varför något inte stämmer.', status: istatus, onTap: () => open(true)),
  ]);
}

class _Tile extends StatelessWidget {
  final String title;
  final String sub;
  final CheckStatus status;
  final VoidCallback? onTap;
  const _Tile({required this.title, required this.sub, required this.status, this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ok = status == CheckStatus.ok;
    final (color, tint, border) = switch (status) {
      CheckStatus.ok => (AppTheme.seed, AppTheme.surface, AppTheme.hairline),
      CheckStatus.missing => (AppTheme.warning, AppTheme.warningTint, AppTheme.warningBorder),
      CheckStatus.fill => (AppTheme.fix, AppTheme.fixTint, AppTheme.fixBorder),
      CheckStatus.wrong => (AppTheme.danger, AppTheme.dangerTint, AppTheme.dangerBorder),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: tint,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(ok ? AppIcons.check : status == CheckStatus.fill ? AppIcons.edit : AppIcons.warning, size: 13, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: t.bodyMedium?.copyWith(color: ok ? null : color)),
                  Text(sub, style: t.bodySmall),
                ]),
              ),
              if (onTap != null) Icon(AppIcons.chevronRight, size: 18, color: color),
            ]),
          ),
        ),
      ),
    );
  }
}
