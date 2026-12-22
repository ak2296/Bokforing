import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../data/bank_match_store.dart';
import '../data/tax_due_finder.dart';
import '../domain/models.dart';
import '../domain/tax_matcher.dart';
import '../domain/bank_matcher.dart';
import '../domain/bank_statement.dart';
import '../domain/sales_matcher.dart';
import '../domain/money.dart';
import '../domain/pay_method.dart';
import 'app_icons.dart';
import 'bank_match_page.dart';
import 'theme.dart';

/// Reads a bank file (CSV or camt.053) and offers to mark the unpaid
/// invoices it pays as paid. The file is read in memory and nothing from it
/// is saved; only the invoices the user ticks are changed.
class BankImportPage extends StatefulWidget {
  const BankImportPage({super.key});

  @override
  State<BankImportPage> createState() => _BankImportPageState();
}

class _BankImportPageState extends State<BankImportPage> {
  BankStatement? _statement;
  BankMatchResult? _result;
  final Set<int> _ticked = {};
  List<TaxMatch> _taxMatches = const [];
  final Set<int> _taxTicked = {};
  List<SalesMatch> _salesMatches = const [];
  final Set<int> _salesTicked = {};
  String? _error;
  bool _busy = false;

  Future<void> _pick() async {
    final controller = AppScope.read(context);
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt', 'xml']);
    final path = picked.firstOrNull?.path;
    if (path == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final statement = BankStatement.parse(await File(path).readAsBytes());
      final paidByBank = [
        for (final i in await controller.repo.invoicesBetween('2000-01-01', '9999-12-31'))
          if (i.paid && i.bankPart > Money.zero) i,
      ];
      final result = BankMatcher.match(statement.rows, await controller.repo.unpaidInvoices(), paidByBank: paidByBank);
      // The same file also answers "Mot bank" on Utgifter and on Försäljning.
      try {
        await checkBankRows(controller.repo, statement.rows);
      } catch (_) {
        // Matching the unpaid invoices works without it.
      }
      // Money in that pays the invoices sent to customers.
      var salesMatches = <SalesMatch>[];
      try {
        final taken = [for (final m in result.matches) m.row];
        salesMatches = SalesMatcher.match([for (final r in statement.rows) if (!taken.any((x) => identical(x, r))) r],
            await controller.repo.salesInvoicesBetween('2000-01-01', '9999-12-31'));
      } catch (_) {
        // The rest can still be matched.
      }
      // Payments to skattekontot: the AGI and moms the app calculated.
      var taxMatches = <TaxMatch>[];
      try {
        final dates = [for (final r in statement.rows) r.date]..sort();
        if (dates.isNotEmpty) {
          taxMatches = TaxMatcher.match(statement.rows, await openTaxDues(controller.repo, dates.first, dates.last));
        }
      } catch (_) {
        // Invoices can still be matched.
      }
      if (!mounted) return;
      setState(() {
        _statement = statement;
        _result = result;
        _salesMatches = salesMatches;
        _salesTicked
          ..clear()
          ..addAll([
            for (final (i, m) in salesMatches.indexed)
              if (m.sure) i,
          ]);
        _taxMatches = taxMatches;
        _taxTicked
          ..clear()
          ..addAll([
            for (final (i, m) in taxMatches.indexed)
              if (m.sure) i,
          ]);
        _ticked
          ..clear()
          ..addAll([
            for (final (i, m) in result.matches.indexed)
              if (m.sure) i,
          ]);
        _busy = false;
      });
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Filen kunde inte läsas: $e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _apply() async {
    final result = _result;
    if (result == null || (_ticked.isEmpty && _taxTicked.isEmpty && _salesTicked.isEmpty)) return;
    final controller = AppScope.read(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final chosen = [for (final i in _ticked.toList()..sort()) result.matches[i]];
    for (final m in chosen) {
      await controller.repo.setInvoicePaid(m.invoice.id!, paid: true, paidDate: m.row.date, payMethod: PayMethod.bank);
    }
    // Found in the bank file, so these count as matched on Utgifter.
    await saveBankMatch(controller.repo, invoices: {for (final m in chosen) m.invoice.id!: true});
    final taxChosen = [for (final i in _taxTicked.toList()..sort()) _taxMatches[i]];
    for (final m in taxChosen) {
      await controller.repo.saveTaxPayment(TaxPayment(
          kind: m.due.kind, tag: m.due.tag, paidDate: m.row.date, amount: -m.row.amount, tax: m.due.tax, source: 'bank'));
    }
    final salesChosen = [for (final i in _salesTicked.toList()..sort()) _salesMatches[i]];
    for (final m in salesChosen) {
      await controller.repo.setSalesInvoicePaid(m.invoice.id!, m.row.date);
    }
    controller.dataChanged();
    navigator.pop();
    final n = chosen.length + taxChosen.length + salesChosen.length;
    messenger.showSnackBar(SnackBar(content: Text('$n ${n == 1 ? 'betalning markerad' : 'betalningar markerade'} som betalda.')));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final result = _result;
    final ticked = _ticked.length + _taxTicked.length + _salesTicked.length;
    final salesRows = [for (final m in _salesMatches) m.row];
    final otherIn = (result?.unmatchedIn ?? 0) - salesRows.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Betalningar från bank')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                if (result == null) ...[
                  Text(
                    'Välj en CSV- eller camt.053-fil du har hämtat från internetbanken (kontohändelser eller kontoutdrag). Appen '
                    'letar efter betalningar som är exakt lika stora som obetalda fakturor och kundfakturor och föreslår '
                    'att de markeras som betalda. Filen sparas inte i appen.',
                    style: t.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(AppIcons.file),
                    label: const Text('Välj fil'),
                    onPressed: _pick,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: t.bodyMedium?.copyWith(color: AppTheme.pumpkinText)),
                  ],
                ] else ...[
                  Text('${_statement!.rows.length} betalningar lästa.', style: t.bodySmall),
                  for (final w in _statement!.warnings)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.pumpkinTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.pumpkinBorder),
                      ),
                      child: Text(w, style: t.bodySmall?.copyWith(color: AppTheme.pumpkinText)),
                    ),
                  const SizedBox(height: 16),
                  Text('Betalar obetalda fakturor (${result.matches.length})', style: t.titleSmall),
                  if (result.matches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Ingen betalning är exakt lika stor som en obetald faktura.'),
                    ),
                  for (final (i, m) in result.matches.indexed)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _ticked.contains(i),
                      onChanged: (v) => setState(() => v == true ? _ticked.add(i) : _ticked.remove(i)),
                      title: Text('${m.invoice.supplier.isEmpty ? 'Faktura' : m.invoice.supplier} · ${m.invoice.total.format()}'),
                      subtitle: Text(
                        '${m.note != null ? '${m.note}\n' : ''}Betald ${m.row.date}${m.sure || m.note != null ? '' : ' · osäker koppling, kontrollera'}\n${m.row.text}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (_salesMatches.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Kunder som har betalat (${_salesMatches.length})', style: t.titleSmall),
                    for (final (i, m) in _salesMatches.indexed)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _salesTicked.contains(i),
                        onChanged: (v) => setState(() => v == true ? _salesTicked.add(i) : _salesTicked.remove(i)),
                        title: Text('${m.invoice.customer.isEmpty ? 'Kundfaktura' : m.invoice.customer} · ${m.invoice.total.format()}'),
                        subtitle: Text(
                          '${m.note != null ? '${m.note}\n' : ''}Betald ${m.row.date}${m.sure || m.note != null ? '' : ' · osäker koppling, kontrollera'}\n${m.row.text}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  if (_taxMatches.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Betalar skatt och moms (${_taxMatches.length})', style: t.titleSmall),
                    for (final (i, m) in _taxMatches.indexed)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _taxTicked.contains(i),
                        onChanged: (v) => setState(() => v == true ? _taxTicked.add(i) : _taxTicked.remove(i)),
                        title: Text('${m.due.label} · ${m.row.amount.abs().format()}'),
                        subtitle: Text(
                          'Betald ${m.row.date}${m.sure ? '' : ' · osäker koppling, kontrollera'}\n${m.row.text}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  if (result.matches.isNotEmpty || _taxMatches.isNotEmpty || _salesMatches.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      icon: const Icon(AppIcons.check),
                      label: Text(ticked == 0 ? 'Markera som betalda' : 'Markera $ticked som betalda'),
                      onPressed: ticked == 0 ? null : _apply,
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (result.explained.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: Text('Redan bokförda kortköp (${result.explained.length})', style: t.titleSmall),
                      subtitle: const Text('Betalningar som hör till kvitton du registrerat som Bank / kort.'),
                      children: [
                        for (final (r, inv) in result.explained)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(inv.supplier.isEmpty ? 'Kvitto' : inv.supplier, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${r.date} · ${r.text}', maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: Text(inv.total.format(), style: t.bodyMedium),
                          ),
                      ],
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text('Utbetalningar utan faktura (${result.unmatchedOut.length})', style: t.titleSmall),
                    subtitle: const Text('Betalningar som inte hör till någon faktura eller något kvitto. Saknas ett underlag?'),
                    children: [
                      for (final r in result.unmatchedOut.where((r) => !_taxMatches.any((m) => identical(m.row, r))))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(r.text.isEmpty ? '(ingen text)' : r.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(r.date),
                          trailing: Text(r.amount.format(), style: t.bodyMedium),
                        ),
                    ],
                  ),
                  if (otherIn > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('$otherIn ${otherIn == 1 ? 'inbetalning' : 'inbetalningar'} visas inte.', style: t.bodySmall),
                    ),
                ],
              ],
            ),
    );
  }
}
