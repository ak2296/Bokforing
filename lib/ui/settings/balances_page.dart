import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/balances_store.dart';
import '../../domain/balances.dart';
import '../../domain/bank_statement.dart';
import '../../domain/dates.dart';
import '../../domain/money.dart';
import '../../domain/stock_count.dart';
import '../../domain/sie_import.dart';
import '../../domain/cash_summary.dart';
import '../../domain/company_form.dart';
import '../app_icons.dart';
import '../theme.dart';
import '../widgets/blur_overlay.dart';
import 'stock_count_page.dart';

/// Inställningar → Företag → Ingående balanser: what the owner knows on the
/// first day of the financial year. The balance sheet is built from this.
class BalancesPage extends StatefulWidget {
  const BalancesPage({super.key});

  @override
  State<BalancesPage> createState() => _BalancesPageState();
}

class _BalancesPageState extends State<BalancesPage> {
  OpeningBalances? _b;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_b == null) _load();
  }

  bool _soleTrader = false;
  bool _company = false;
  List<ClosingStock> _closings = const [];

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final b = await loadBalances(repo);
    final form = await repo.companyForm();
    final closings = await loadClosingStocks(repo);
    if (mounted) {
      setState(() {
        _b = b;
        _closings = closings;
        _soleTrader = form == CompanyForm.enskildFirma;
        _company = form == CompanyForm.aktiebolag;
      });
    }
  }

  /// Every balance account from the accountant's or the old program's SIE file.
  Future<void> _importSie() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked.firstOrNull?.path;
    if (path == null || !mounted) return;
    final SieOpening found;
    try {
      found = readSieOpening(await File(path).readAsBytes(), wanted: _b!.date);
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is FormatException ? e.message : 'Filen gick inte att läsa.')));
      return;
    }
    if (!mounted) return;
    final next = OpeningBalances(found.date, found.entries);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hämta balanserna?'),
        content: Text([
          '${next.entries.length} konton den ${next.date}.',
          'Tillgångar ${next.assets.format()}',
          'Skulder ${next.debts.format()}',
          'Eget kapital ${next.equity.format()}',
          if (found.movedToYearStart) 'Filen har inga verifikationer fram till ditt datum, så filens startdag används.',
          if (_b!.entries.isNotEmpty) 'De ${_b!.entries.length} rader du har i dag ersätts.',
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Avbryt')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hämta')),
        ],
      ),
    );
    if (yes == true) await _save(next);
  }

  Future<void> _save(OpeningBalances b) async {
    setState(() => _b = b);
    await saveBalances(AppScope.read(context).repo, b);
  }

  Future<void> _pickDate() async {
    final b = _b!;
    final current = SwedishDates.parseIso(b.date) ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
      helpText: 'Datum för balanserna',
    );
    if (d != null) await _save(b.onDate(SwedishDates.iso(d)));
  }

  Future<void> _countStock(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StockCountPage(id: id)));
    if (mounted) await _load();
  }

  Future<void> _edit({BalanceEntry? entry, required bool asset}) async {
    // A counted list is edited where it was made.
    if (entry != null && entry.rows.isNotEmpty) return _countStock(entry.id);
    final result = await showBlurSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _EntrySheet(entry: entry, asset: asset, date: _b!.date, soleTrader: _soleTrader, company: _company),
    );
    if (result is _Count) await _countStock(result.id);
    if (result is BalanceEntry) {
      var next = _b!;
      // A counted till is the whole of Kassa: other cash lines would count twice.
      if (result.counted != null) {
        for (final e in _b!.entries) {
          if (e.kind == BalanceKind.cash && e.id != result.id) next = next.without(e.id);
        }
      }
      await _save(next.withEntry(result));
      // A counted figure is worked back from the records.
      if (result.counted != null) await _load();
    }
    if (result == 'delete' && entry != null) await _save(_b!.without(entry.id));
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ingående balanser')),
      body: b == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(
                    'Skriv vad företaget hade på datumet nedan. Det är förra årets slutsiffror, en summa per rad. Det du inte vet kan din redovisare fylla i.',
                    style: t.bodyMedium),
                const SizedBox(height: 10),
                OutlinedButton.icon(onPressed: _importSie, icon: const Icon(AppIcons.file, size: 18), label: const Text('Hämta allt från en SIE-fil')),
                Text('Be redovisaren eller ditt gamla program om en SIE-fil.', style: t.bodySmall, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(AppIcons.calendar),
                    title: const Text('Datum för balanserna'),
                    subtitle: Text(b.date),
                    trailing: const Icon(AppIcons.chevronRight),
                    onTap: _pickDate,
                  ),
                ),
                if (b.entries.isEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Nytt företag'),
                    subtitle: const Text('Det fanns ingenting den dagen'),
                    value: b.fromZero,
                    onChanged: (v) => _save(OpeningBalances(b.date, const [], fromZero: v)),
                  ),
                const SizedBox(height: 10),
                _equityBar(context, b),
                const SizedBox(height: 10),
                _group(context, 'Tillgångar', b.entries.where((e) => e.kind.isAsset).toList(), asset: true, total: b.assets),
                const SizedBox(height: 10),
                _group(context, 'Skulder', b.entries.where((e) => !e.kind.isAsset).toList(), asset: false, total: b.debts),
                const SizedBox(height: 10),
                _plans(context, b),
                const SizedBox(height: 10),
                _closingStock(context, b),
              ],
            ),
    );
  }

  /// Equity is what is left: assets minus debts. No input needed.
  Widget _equityBar(BuildContext context, OpeningBalances b) {
    final negative = b.equity.isNegative;
    final color = negative ? AppTheme.warning : AppTheme.seed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: negative ? AppTheme.warningTint : AppTheme.tint, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(negative ? AppIcons.warning : AppIcons.checkCircle, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
              negative
                  ? 'Skulderna är större än tillgångarna. Kontrollera beloppen.'
                  : 'Eget kapital räknas ut: tillgångar minus skulder.',
              style: TextStyle(color: color, fontSize: 13)),
        ),
        Text(b.equity.format(), style: moneyStyle.copyWith(color: color, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _group(BuildContext context, String title, List<BalanceEntry> entries, {required bool asset, required Money total}) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title.toUpperCase(), style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4))),
            if (entries.isNotEmpty) Text(total.format(), style: moneyStyle.copyWith(fontWeight: FontWeight.w600)),
          ]),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(asset ? 'Inget inlagt. Lägg till bank, kassa, utrustning, lager eller fordringar.' : 'Inget inlagt. Lägg till lån och skulder.',
                  style: t.bodySmall),
            ),
          for (final e in entries)
            InkWell(
              onTap: () => _edit(entry: e, asset: asset),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.name.isEmpty ? e.kind.label : e.name),
                      Text(_detail(e), style: t.bodySmall),
                      if (e.counted != null && e.amount.isNegative)
                        Text('Kassan blir negativ: insättningar eller uttag saknas sedan ${_b!.date}.',
                            style: TextStyle(color: AppTheme.warning, fontSize: 12.5)),
                    ]),
                  ),
                  Text(e.amount.format(), style: moneyStyle.copyWith(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              icon: const Icon(AppIcons.add, size: 18),
              label: Text(asset ? 'Lägg till tillgång' : 'Lägg till skuld'),
              onPressed: () => _edit(asset: asset),
            ),
          ),
        ]),
      ),
    );
  }

  String _detail(BalanceEntry e) => [
        e.kind.label,
        'konto ${e.accountNumber}',
        if (e.counted != null) 'räknat ${e.countDate}',
        if (e.boughtYear != null) 'köpt ${e.boughtYear}',
        if (e.rows.isNotEmpty) '${e.rows.length} varor',
        if (e.years != null) '${e.years} år kvar',
        if (e.monthsLeft != null) '${e.monthsLeft} mån kvar',
        if (e.ratePercent != null) '${e.ratePercent.toString().replaceAll('.', ',')} % ränta',
      ].join(' · ');

  Future<void> _countClosing(String date) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StockCountPage(id: 'closing', closingDate: date)));
    if (mounted) await _load();
  }

  /// "Lager vid årets slut": the stock counted on the last day of each year. It is next year's
  /// opening stock and changes the year's cost of goods.
  Widget _closingStock(BuildContext context, OpeningBalances b) {
    final t = Theme.of(context).textTheme;
    final ends = yearEnds(b.date, DateTime.now());
    if (ends.isEmpty) return const SizedBox.shrink();
    final steps = {for (final s in stockSteps(b, _closings)) s.date: s};
    final counts = {for (final c in _closings) c.date: c};
    final last = ends.lastWhere(steps.containsKey, orElse: () => '');
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('LAGER VID ÅRETS SLUT', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
          const SizedBox(height: 4),
          Text(
              'Räkna lagret den sista dagen på året. Det blir nästa års ingående lager och sänker eller höjer årets varukostnad. Har du inget lager behöver du inte göra något.',
              style: t.bodySmall),
          const SizedBox(height: 4),
          for (final end in ends.reversed)
            InkWell(
              onTap: () => _countClosing(end),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(SwedishDates.mediumDay(end)),
                      Text(
                          counts[end] == null
                              ? 'Inte räknat'
                              : counts[end]!.skipped
                                  ? 'Utanför böckerna'
                                  : 'Räknat · ${counts[end]!.rows.length} varor',
                          style: t.bodySmall),
                    ]),
                  ),
                  Text(counts[end] == null || counts[end]!.skipped ? '–' : counts[end]!.value.format(),
                      style: moneyStyle.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(width: 4),
                  Icon(AppIcons.chevronRight, size: 20, color: AppTheme.muted),
                ]),
              ),
            ),
          if (last.isNotEmpty && !steps[last]!.skipped && !steps[last]!.change.isZero) ...[
            const Divider(),
            Text('Förändring av varulager ${last.substring(0, 4)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            _stockLine('Ingående lager', steps[last]!.opening),
            _stockLine('Utgående lager ${SwedishDates.mediumDay(last)}', steps[last]!.closing),
            const Divider(),
            _stockLine(steps[last]!.change.isNegative ? 'Höjer årets kostnad med' : 'Sänker årets kostnad med', steps[last]!.change.abs(),
                strong: true),
          ],
        ]),
      ),
    );
  }

  Widget _stockLine(String label, Money v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null)),
          Text(v.format(), style: moneyStyle.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w600)),
        ]),
      );

  /// Plans the entries give: write-off per year and the first month of a loan.
  Widget _plans(BuildContext context, OpeningBalances b) {
    final t = Theme.of(context).textTheme;
    final start = (SwedishDates.parseIso(b.date) ?? DateTime.now()).year;
    final lines = <Widget>[];
    for (final e in b.entries) {
      final plan = depreciationPlan(e, start);
      if (plan.isNotEmpty) {
        lines.add(Text('${e.name.isEmpty ? e.kind.label : e.name}: ${plan.first.amount.format()} per år i ${plan.length} år.', style: t.bodyMedium));
      }
      final loan = loanFirstMonth(e);
      if (loan != null) {
        lines.add(Text(
            '${e.name.isEmpty ? e.kind.label : e.name}: amortering ${loan.amortisation.format()} och ränta ca ${loan.interest.format()} första månaden.',
            style: t.bodyMedium));
      }
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('AVSKRIVNING OCH LÅN', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: l),
          Text('Bara en plan. Din redovisare bokför avskrivningar och räntor.', style: t.bodySmall),
        ]),
      ),
    );
  }
}

/// The sheet asks for the stock count page.
class _Count {
  final String id;
  const _Count(this.id);
}

class _EntrySheet extends StatefulWidget {
  final BalanceEntry? entry;
  final bool asset;
  final String date;

  /// Enskild firma: the NE-bilaga and the K1 limits apply.
  final bool soleTrader;

  /// Aktiebolag: the figures are in last year's årsredovisning.
  final bool company;
  const _EntrySheet({required this.entry, required this.asset, required this.date, required this.soleTrader, required this.company});

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late BalanceKind _kind = widget.entry?.kind ?? (widget.asset ? BalanceKind.bank : BalanceKind.loan);
  late final _name = TextEditingController(text: widget.entry?.name ?? '');
  late final _amount = TextEditingController(text: widget.entry == null ? '' : _kr(widget.entry!.counted ?? widget.entry!.amount));
  late final _cost = TextEditingController(text: widget.entry?.cost == null ? '' : _kr(widget.entry!.cost!));
  late final _bought = TextEditingController(text: widget.entry?.boughtYear?.toString() ?? '');
  late bool _fromPurchase = widget.entry?.cost != null;
  late bool _count = widget.entry == null || widget.entry!.counted != null;
  late String _countDate = widget.entry?.countDate ?? SwedishDates.iso(DateTime.now());
  String? _countNote;
  static String _kr(Money m) => (m.ore % 100 == 0 ? '${m.ore ~/ 100}' : (m.ore / 100).toStringAsFixed(2)).replaceAll('.', ',');
  /// The value the tax rule gives for the purchase, or null while it is not filled in.
  Money? get _worked {
    final cost = Money.parse(_cost.text.trim());
    final year = int.tryParse(_bought.text.trim());
    final now = int.parse(widget.date.substring(0, 4));
    if (cost == null || cost.ore <= 0 || year == null || year < 1900 || year > now) return null;
    return writtenDownValue(cost, year, now);
  }

  Future<void> _pickCountDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_countDate),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (d == null) return;
    setState(() => _countDate = SwedishDates.iso(d));
    await _checkDays();
  }

  /// Days without cash and card figures are booked as all cash, so the count can
  /// not be worked back over them.
  Future<void> _checkDays() async {
    if (_countDate.compareTo(widget.date) < 0) return;
    final sales = await AppScope.read(context).repo.dailySalesBetween(widget.date, _countDate);
    final missing = CashSummary.of(sales, const []).zDaysWithoutPayments;
    if (!mounted) return;
    setState(() => _countNote =
        missing == 0 ? null : '$missing Z-rapporter saknar kontant och kort. Kassan vid start blir då fel. Fyll i dem först, eller välj Belopp ${widget.date}.');
  }

  @override
  void initState() {
    super.initState();
    if (_kind == BalanceKind.cash && _count) WidgetsBinding.instance.addPostFrameCallback((_) => _checkDays());
  }
  late final _years = TextEditingController(text: widget.entry?.years?.toString() ?? '');
  late final _months = TextEditingController(text: widget.entry?.monthsLeft?.toString() ?? '');
  late final _rate = TextEditingController(text: widget.entry?.ratePercent?.toString().replaceAll('.', ',') ?? '');
  String? _error;
  String? _fileNote;

  @override
  void dispose() {
    for (final c in [_name, _amount, _years, _months, _rate, _cost, _bought]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The bank's balance on the balance date, from the Saldo column of the bank's CSV
  /// file. The file is read and forgotten; the owner checks the figure and saves.
  Future<void> _fromFile() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt', 'xml']);
    final path = picked.firstOrNull?.path;
    if (path == null || !mounted) return;
    String note;
    try {
      final b = BankStatement.parse(await File(path).readAsBytes()).balanceOn(widget.date);
      if (b == null) {
        note = 'Filen har inget saldo. Skriv beloppet själv.';
      } else {
        _amount.text = (b.amount.ore / 100).toStringAsFixed(2).replaceAll('.', ',');
        final late = DateTime.parse(b.day).difference(DateTime.parse(widget.date)).inDays > 7;
        note = late
            ? 'Saldo den ${SwedishDates.mediumDay(b.day)}, då filen börjar. Ta en fil från ${SwedishDates.mediumDay(widget.date)} för rätt belopp.'
            : 'Saldo den ${SwedishDates.mediumDay(b.day)} enligt bankfilen. Kontrollera och spara.';
      }
    } on FormatException catch (e) {
      note = e.message;
    } catch (_) {
      note = 'Filen gick inte att läsa.';
    }
    if (!mounted) return;
    setState(() {
      _fileNote = note;
      _error = null;
    });
  }

  void _save() {
    final worked = _kind == BalanceKind.asset && _fromPurchase ? _worked : null;
    final count = _kind == BalanceKind.cash && _count;
    final amount = worked ?? Money.parse(_amount.text.trim());
    // An asset written down to nothing is still kept: it is on the list of assets.
    // An imported account may be negative: accumulated write-off, an overdraft.
    final imported = widget.entry?.account != null;
    if (amount == null || (amount.ore < 0 && !imported) || (amount.ore == 0 && worked == null && !count && !imported) || (_kind == BalanceKind.asset && _fromPurchase && worked == null)) {
      setState(() => _error = _fromPurchase && _kind == BalanceKind.asset ? 'Skriv inköpspris och år.' : 'Skriv ett belopp i kronor.');
      return;
    }
    Navigator.pop(
      context,
      BalanceEntry(
        id: widget.entry?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        kind: _kind,
        name: _name.text.trim(),
        amount: amount,
        years: _kind == BalanceKind.asset ? int.tryParse(_years.text.trim()) : null,
        monthsLeft: _kind == BalanceKind.loan ? int.tryParse(_months.text.trim()) : null,
        ratePercent: _kind == BalanceKind.loan ? double.tryParse(_rate.text.trim().replaceAll(',', '.')) : null,
        account: widget.entry?.kind == _kind ? widget.entry?.account : null,
        cost: worked == null ? null : Money.parse(_cost.text.trim()),
        boughtYear: worked == null ? null : int.tryParse(_bought.text.trim()),
        counted: count ? amount : null,
        countDate: count ? _countDate : null,
      ),
    );
  }

  /// Where the figure stands on last year's NE-bilaga.
  String? _ne() {
    if (widget.company) return 'Förra årets årsredovisning, balansräkningen';
    if (!widget.soleTrader) return null;
    final box = switch (_kind) {
      BalanceKind.bank || BalanceKind.cash => 'B9',
      BalanceKind.building => 'B2 (mark: B3)',
      BalanceKind.asset => 'B4',
      BalanceKind.stock => 'B6',
      BalanceKind.receivable => 'B7',
      BalanceKind.otherReceivable => 'B8',
      BalanceKind.loan => 'B13',
      BalanceKind.taxDebt => 'B14',
      BalanceKind.supplier => 'B15',
      BalanceKind.otherDebt => 'B16',
    };
    return _kind == BalanceKind.cash && _count ? null : 'Förra årets NE-bilaga: ruta $box';
  }

  /// No papers: the value worked out from what was paid and when.
  List<Widget> _purchase(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final worked = _worked;
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Räkna från inköpet'),
        subtitle: const Text('När du inte har förra årets värde'),
        value: _fromPurchase,
        onChanged: (v) => setState(() {
          _fromPurchase = v;
          _error = null;
        }),
      ),
      if (_fromPurchase) ...[
        Row(children: [
          Expanded(
            child: TextField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Inköpspris (kr)'),
              onChanged: (_) => setState(() => _error = null),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _bought,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Köpt år'),
              onChanged: (_) => setState(() => _error = null),
            ),
          ),
        ]),
        if (_error != null) Text(_error!, style: TextStyle(color: AppTheme.danger, fontSize: 13)),
        const SizedBox(height: 6),
        if (worked != null) Text('Värde ${widget.date}: ${worked.format()}', style: t.titleSmall),
        Text(
            'Lägsta värdet enligt kompletteringsregeln: 20 % mindre för varje år, 0 kr efter fem år. Fråga redovisaren om förra årets värde finns.'
            ' Inköp under ett halvt prisbasbelopp (29 600 kr år 2026) får bokas som kostnad direkt.',
            style: t.bodySmall),
      ],
    ];
  }

  /// Count the shelves, on a page of its own, instead of adding up on paper.
  List<Widget> _stockList(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return [
      TextButton.icon(
        onPressed: () => Navigator.pop(context, _Count(widget.entry?.id ?? DateTime.now().microsecondsSinceEpoch.toString())),
        icon: const Icon(AppIcons.add, size: 18),
        label: const Text('Räkna ihop vara för vara'),
      ),
      if (widget.soleTrader) Text('Lager på högst ett halvt prisbasbelopp (29 600 kr år 2026) behöver inte tas upp.', style: t.bodySmall),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final kinds = [for (final k in BalanceKind.values) if (k.isAsset == widget.asset) k];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.entry == null ? (widget.asset ? 'Ny tillgång' : 'Ny skuld') : 'Ändra',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final k in kinds)
              ChoiceChip(label: Text(k.label), selected: k == _kind, onSelected: (_) {
                setState(() {
                  _kind = k;
                  _error = null;
                });
                if (k == BalanceKind.cash && _count) _checkDays();
              }),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _name, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Namn (valfritt)', hintText: _kind.label)),
          const SizedBox(height: 10),
          if (_kind == BalanceKind.cash) ...[
            SegmentedButton<bool>(
              segments: [
                const ButtonSegment(value: true, label: Text('Räkna kassan')),
                ButtonSegment(value: false, label: Text('Belopp ${widget.date}')),
              ],
              selected: {_count},
              onSelectionChanged: (s) {
                setState(() => _count = s.first);
                if (_count) _checkDays();
              },
            ),
            const SizedBox(height: 10),
          ],
          if (!(_kind == BalanceKind.asset && _fromPurchase))
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: _kind == BalanceKind.cash && _count ? 'Kontanter i kassan (kr)' : 'Belopp den ${widget.date} (kr)',
                helperText: _ne(),
                errorText: _error,
              ),
            ),
          if (_kind == BalanceKind.cash && _count) ...[
            TextButton.icon(onPressed: _pickCountDate, icon: const Icon(AppIcons.calendar, size: 18), label: Text('Räknat vid stängning $_countDate')),
            Text('Appen räknar bakåt till vad som fanns ${widget.date}, med Z-rapporterna, kontantköpen och insättningarna.',
                style: Theme.of(context).textTheme.bodySmall),
            if (_countNote != null) Text(_countNote!, style: TextStyle(color: AppTheme.warning, fontSize: 13)),
          ],
          if (_kind == BalanceKind.asset) ..._purchase(context),
          if (_kind == BalanceKind.stock) ..._stockList(context),
          if (_kind == BalanceKind.bank) ...[
            const SizedBox(height: 4),
            TextButton.icon(onPressed: _fromFile, icon: const Icon(AppIcons.file, size: 18), label: const Text('Hämta från bankfil')),
            if (_fileNote != null) Text(_fileNote!, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (_kind == BalanceKind.asset) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _years,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Återstående år att skriva av (valfritt)', helperText: 'Appen visar en avskrivningsplan.'),
            ),
          ],
          if (_kind == BalanceKind.loan) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                    controller: _rate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Ränta per år (%)')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                    controller: _months, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Månader kvar')),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          Row(children: [
            if (widget.entry != null)
              TextButton(onPressed: () => Navigator.pop(context, 'delete'), child: Text('Ta bort', style: TextStyle(color: AppTheme.danger))),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
            const SizedBox(width: 8),
            FilledButton(onPressed: _save, child: const Text('Spara')),
          ]),
        ]),
      ),
    );
  }
}
