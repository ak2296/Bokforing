import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/balances_store.dart';
import '../../domain/balances.dart';
import '../../domain/company_form.dart';
import '../../domain/dates.dart';
import '../../domain/money.dart';
import '../../domain/stock_count.dart';
import '../../export/table_export.dart';
import '../app_icons.dart';
import '../export_actions.dart';
import '../theme.dart';

/// The stock count, one row per thing. Everything typed is saved at once, so a
/// long list is never lost.
class StockCountPage extends StatefulWidget {
  /// The stock line being counted; a new one when there is none with this id.
  final String id;

  /// The last day of a financial year: the stock counted then ("Lager vid årets slut"), saved
  /// apart from the opening balances. Null for the stock the company started with.
  final String? closingDate;
  const StockCountPage({super.key, required this.id, this.closingDate});

  @override
  State<StockCountPage> createState() => _StockCountPageState();
}

class _Row {
  final TextEditingController name, quantity, unit;
  _Row([StockRow? r])
      : name = TextEditingController(text: r?.name ?? ''),
        quantity = TextEditingController(text: r == null || r.quantity == 0 ? '' : _number(r.quantity)),
        unit = TextEditingController(text: r == null || r.unit.ore == 0 ? '' : _number(r.unit.ore / 100));

  static String _number(double v) => (v == v.roundToDouble() ? '${v.round()}' : '$v').replaceAll('.', ',');

  bool get isEmpty => name.text.trim().isEmpty && quantity.text.trim().isEmpty && unit.text.trim().isEmpty;

  StockRow get value => StockRow(name.text.trim(), double.tryParse(quantity.text.trim().replaceAll(',', '.')) ?? 0,
      Money.parse(unit.text.trim()) ?? Money.zero);

  void dispose() {
    name.dispose();
    quantity.dispose();
    unit.dispose();
  }
}

class _StockCountPageState extends State<StockCountPage> {
  OpeningBalances? _b;
  final _rows = <_Row>[];
  String _title = '';
  List<ClosingStock> _closings = const [];
  bool _reserve97 = false;
  bool _skipped = false;
  bool _soleTrader = false;

  bool get _closingMode => widget.closingDate != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_b == null) _load();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final b = await loadBalances(repo);
    final closings = await loadClosingStocks(repo);
    final form = await repo.companyForm();
    if (!mounted || _b != null) return;
    final entry = b.entries.where((e) => e.id == widget.id).firstOrNull;
    final saved = closings.where((c) => c.date == widget.closingDate).firstOrNull;
    setState(() {
      _b = b;
      _closings = closings;
      _soleTrader = form == CompanyForm.enskildFirma;
      _reserve97 = saved?.reserve97 ?? false;
      _skipped = saved?.skipped ?? false;
      _title = entry?.name ?? '';
      _rows.addAll([for (final r in (_closingMode ? saved?.rows : entry?.rows) ?? const <StockRow>[]) _Row(r)]);
      if (_rows.isEmpty) _rows.add(_Row());
    });
  }

  BalanceEntry get _entry {
    final rows = [for (final r in _rows) if (!r.isEmpty) r.value];
    return BalanceEntry(
      id: widget.id,
      kind: BalanceKind.stock,
      name: _title,
      amount: Money.sum(rows.map((r) => r.total)),
      rows: rows,
    );
  }

  ClosingStock get _closing => ClosingStock(widget.closingDate!,
      rows: [for (final r in _rows) if (!r.isEmpty) r.value], reserve97: _reserve97, skipped: _skipped);

  void _changed() {
    final repo = AppScope.read(context).repo;
    if (_closingMode) {
      final c = _closing;
      // A year with nothing counted and not left out has no count.
      final keep = c.rows.isNotEmpty || c.skipped;
      setState(() => _closings = [for (final x in _closings) if (x.date != c.date) x, if (keep) c]);
      saveClosingStocks(repo, _closings);
      return;
    }
    setState(() => _b = _b!.withEntry(_entry));
    saveBalances(repo, _b!);
  }

  Future<void> _export({required bool pdf}) async {
    final profile = await AppScope.read(context).repo.profile();
    if (!mounted) return;
    final table = stockCountTable(_entry, _closingMode ? widget.closingDate! : _b!.date, closing: _closingMode);
    await (pdf ? exportTablePdf(context, table, profile) : exportTableCsv(context, table));
  }

  /// Valuation choices of a year-end count.
  Widget _closingOptions(BuildContext context) {
    final year = int.tryParse(widget.closingDate!.substring(0, 4)) ?? 0;
    final limit = smallStockLimits[year] ?? smallStockLimits.values.last;
    return Column(children: [
      const SizedBox(height: 10),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Värdera till 97 %'),
        subtitle: const Text('Skatteverkets schablon: 97 % av inköpspriset, för alla varor.'),
        value: _reserve97,
        onChanged: _skipped ? null : (v) => setState(() {
              _reserve97 = v;
              _changed();
            }),
      ),
      if (_soleTrader)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Lämna lagret utanför böckerna'),
          subtitle: Text(
              'Enskild firma med förenklat årsbokslut: lager värt högst ${Money(limit * 100).format(compact: true)} behöver inte tas upp. Inköpen är då en kostnad.'),
          value: _skipped,
          onChanged: (v) => setState(() {
            _skipped = v;
            _changed();
          }),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    final t = Theme.of(context).textTheme;
    if (b == null) return Scaffold(appBar: AppBar(title: const Text('Lagerlista')), body: const Center(child: CircularProgressIndicator()));
    final entry = _entry;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      appBar: AppBar(title: Text(_closingMode ? 'Utgående lager ${SwedishDates.mediumDay(widget.closingDate!)}' : 'Ingående lagerlista')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('${entry.rows.length} rader', style: t.bodySmall)),
              Text(entry.amount.format(), style: moneyStyle.copyWith(fontWeight: FontWeight.w700, fontSize: 18)),
            ]),
            if (_closingMode)
              Row(children: [
                Expanded(child: Text(_skipped ? 'Utanför böckerna' : (_reserve97 ? 'Värde i böckerna (97 %)' : 'Värde i böckerna'), style: t.bodySmall)),
                Text(_closing.value.format(), style: moneyStyle.copyWith(fontWeight: FontWeight.w700, fontSize: 16)),
              ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: entry.rows.isEmpty ? null : () => _export(pdf: true), child: const Text('PDF'))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton(onPressed: entry.rows.isEmpty ? null : () => _export(pdf: false), child: const Text('Excel'))),
            ]),
          ]),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: _rows.length + (_closingMode ? 3 : 2),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Text(
                _closingMode
                    ? 'Räkna det som fanns ${widget.closingDate}. Skriv inköpspriset, utan avdragsgill moms. Är något värt mindre än det kostade, skriv det lägre värdet. Allt sparas direkt.'
                    : 'Räkna det som fanns ${b.date}. Skriv inköpspriset, utan avdragsgill moms. Allt sparas direkt.',
                style: t.bodyMedium);
          }
          if (_closingMode && i == _rows.length + 2) return _closingOptions(context);
          if (i == _rows.length + 1) {
            return TextButton.icon(
              onPressed: () => setState(() => _rows.add(_Row())),
              icon: const Icon(AppIcons.add, size: 18),
              label: const Text('En vara till'),
            );
          }
          final r = _rows[i - 1];
          return Padding(
            key: ObjectKey(r),
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              Expanded(
                  flex: 4,
                  child: TextField(
                      controller: r.name,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(labelText: 'Vara'),
                      onChanged: (_) => _changed())),
              const SizedBox(width: 6),
              Expanded(
                  flex: 2,
                  child: TextField(
                      controller: r.quantity, keyboardType: decimal, decoration: const InputDecoration(labelText: 'Antal'), onChanged: (_) => _changed())),
              const SizedBox(width: 6),
              Expanded(
                  flex: 3,
                  child: TextField(
                      controller: r.unit, keyboardType: decimal, decoration: const InputDecoration(labelText: 'À-pris'), onChanged: (_) => _changed())),
              IconButton(
                tooltip: 'Ta bort raden',
                icon: const Icon(AppIcons.close, size: 18),
                onPressed: () {
                  _rows.remove(r);
                  _changed();
                },
              ),
            ]),
          );
        },
      ),
    );
  }
}
