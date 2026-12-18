import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../data/bank_match_store.dart';
import '../data/repository.dart';
import '../domain/bank_check.dart';
import '../domain/bank_match.dart';
import '../domain/bank_matcher.dart';
import '../domain/bank_statement.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'theme.dart';

/// Checks one bank file against both the card takings of the Z-reports and the invoices
/// and receipts paid from the bank or by card, and keeps the yes or no of each with the
/// reason for every "not found". So a file read from Försäljning also answers Utgifter,
/// and the other way round, and both pages can show what did not match.
Future<BankCheckResult> checkBankRows(Repository repo, List<BankRow> rows) async {
  final readAt = SwedishDates.iso(DateTime.now());
  if (rows.isEmpty) return BankCheckResult(readAt: readAt, from: '', to: '');
  final dates = [for (final r in rows) r.date]..sort();
  DateTime day(String iso) => SwedishDates.parseIso(iso)!;
  final first = day(dates.first), last = day(dates.last);
  // Card takings are paid out a few days later, so look a little before the file starts.
  final sales = await repo.dailySalesBetween(SwedishDates.iso(first.subtract(const Duration(days: 20))), SwedishDates.iso(last));
  final approved = await loadBankApprovals(repo);
  // Card takings paid out after the file ends cannot be in it: wait, do not flag.
  final lines = [
    for (final l in ZBankMatcher.matchZ(sales, rows))
      if (!l.matched && !l.pending && dates.last.compareTo(SwedishDates.iso(day(l.days.last).add(const Duration(days: ZBankMatcher.waitDays)))) < 0)
        ZBankLine(l.days, l.expected, l.deposit, pending: true)
      else
        l,
  ];
  final all = await repo.invoicesBetween(SwedishDates.iso(first.subtract(const Duration(days: 3))), SwedishDates.iso(last));
  // A payment dated after the file ends cannot be in it, so it is not judged.
  final paidByBank = [
    for (final i in all)
      if (i.id != null && i.paid && i.bankPart > Money.zero && (i.paidDate ?? i.invoiceDate).compareTo(dates.last) <= 0) i,
  ];
  final matched = BankMatcher.match(rows, const [], paidByBank: paidByBank);
  final found = {for (final e in matched.explained) e.$2.id};
  final usedRows = {
    for (var n = 0; n < rows.length; n++)
      if (matched.explained.any((e) => identical(e.$1, rows[n]))) n,
  };
  // Svenska Spel settles a few days after Skapad; only those due inside the file are checked.
  final games = [
    for (final o in await repo.onlineSalesBetween(SwedishDates.iso(first.subtract(const Duration(days: 14))), SwedishDates.iso(last)))
      if (o.isGame && o.settleDate != null && o.settleDate!.compareTo(dates.first) >= 0 && o.settleDate!.compareTo(dates.last) <= 0) o,
  ];
  final result = BankCheckResult(
    readAt: readAt,
    from: dates.first,
    to: dates.last,
    z: [
      for (final l in lines)
        ZCheckLine(l.days, l.expected, l.matched, l.pending, l.deposit?.date, l.fee,
            BankCheckNotes.z(l, rows, fileFrom: dates.first, fileTo: dates.last)),
    ],
    invoices: [
      for (final i in paidByBank)
        InvoiceCheckLine(i.id!, i.supplier, i.bookingDate, i.total, found.contains(i.id),
            found.contains(i.id) ? '' : BankCheckNotes.invoice(i, rows, fileFrom: dates.first, fileTo: dates.last, usedRows: usedRows)),
    ],
    games: [
      for (final g in games)
        GameCheckLine('Svenska Spel ${g.documentNumber}'.trim(), g.settleDate!, g.settlement ?? Money.zero, BankMatcher.settlementFound(rows, g),
            BankMatcher.settlementFound(rows, g) ? '' : BankCheckNotes.game(g, rows)),
    ],
  );
  if (result.nothingFound) return result;
  // Another file never takes back what an earlier one already found.
  final old = await loadBankMatch(repo);
  await saveBankMatch(
    repo,
    z: {
      for (final l in lines)
        for (final d in l.days)
          if (l.matched || approved.days.contains(d)) d: true else if (!l.pending && old.z[d] != true) d: false,
    },
    invoices: {
      for (final i in paidByBank)
        if (found.contains(i.id) || approved.invoices.contains(i.id)) i.id!: true else if (old.invoices[i.id] != true) i.id!: false,
    },
  );
  await saveBankCheck(repo, result);
  return result;
}

/// "Försäljning mot bank" (from Försäljning) and "Utgifter mot bank" (from Utgifter): reads a
/// bank file the owner picks and checks it against what is registered. One file answers both,
/// and both pages show the last answer, with the reason for everything that did not match.
/// The file is read in memory. Only yes or no per Z-report day and per invoice and a short
/// reason is kept; no bank text and no balance is saved.
class BankMatchPage extends StatefulWidget {
  /// Which part is shown first: false: card takings against deposits, true: invoices and
  /// receipts paid from the bank or by card against payments.
  final bool invoices;
  /// A bank file shared to or opened with Quee: read at once, then its copy is deleted.
  final String? sharedPath;
  const BankMatchPage({super.key, required this.invoices, this.sharedPath});

  @override
  State<BankMatchPage> createState() => _BankMatchPageState();
}

class _BankMatchPageState extends State<BankMatchPage> {
  BankCheckResult? _res;
  BankApprovals _ok = const BankApprovals();
  String? _error;
  bool _busy = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final repo = AppScope.read(context).repo;
    Future.wait([loadBankCheck(repo), loadBankApprovals(repo)]).then((v) {
      if (mounted) {
        setState(() {
          _res = v[0] as BankCheckResult?;
          _ok = v[1] as BankApprovals;
          _busy = false;
        });
        final shared = widget.sharedPath;
        if (shared != null) _read(shared);
      }
    });
  }

  bool _loaded = false;

  Future<void> _pick() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt', 'xml']);
    final path = picked.firstOrNull?.path;
    if (path != null && mounted) await _read(path);
  }

  Future<void> _read(String path) async {
    final c = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rows = BankStatement.parse(await File(path).readAsBytes()).rows;
      final res = await checkBankRows(c.repo, rows);
      if (!mounted) return;
      setState(() {
        _res = res;
        if (res.nothingFound) {
          _error = 'Inget i filen stämmer med dina Z-rapporter eller utgifter. Kontrollera att det är företagets konto och rätt period. Resultatet sparas inte.';
        }
      });
      c.dataChanged();
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Filen kunde inte läsas: $e');
    } finally {
      // The bank file is not kept: remove the copy Android made for the app.
      if (path == widget.sharedPath && path.contains('/cache/')) {
        final copy = File(path);
        if (copy.existsSync()) copy.deleteSync();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _status(String text, bool good) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: good ? AppTheme.tint : AppTheme.warningTint,
          borderRadius: BorderRadius.circular(8),
          border: good ? null : Border.all(color: AppTheme.warningBorder),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: good ? AppTheme.seed : AppTheme.warning)),
      );

  Widget _notice(String text) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.warningTint,
          border: Border.all(color: AppTheme.warningBorder),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(text, style: TextStyle(color: AppTheme.warning, fontSize: 13.5, height: 1.35)),
      );

  /// What did not match, in plain words, under the line it belongs to.
  Widget _why(TextTheme t, String note) => note.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(note, style: t.bodySmall?.copyWith(color: AppTheme.warning, height: 1.3)),
        );

  Widget _card(List<Widget> rows) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(children: [
            for (final (i, w) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: AppTheme.hairline),
              Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: w),
            ],
          ]),
        ),
      );

  /// Opens what did not match in full, and lets the owner approve it by hand, for example
  /// takings that the card company pays out in the next month.
  Future<void> _details({
    required String title,
    required List<String> facts,
    required String note,
    required bool approved,
    required List<String> days,
    required List<int> ids,
  }) async {
    final t = Theme.of(context).textTheme;
    final repo = AppScope.read(context).repo;
    final c = AppScope.read(context);
    final want = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.titleLarge),
            const SizedBox(height: 8),
            for (final f in facts) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(f, style: t.bodyMedium)),
            const SizedBox(height: 10),
            if (approved)
              Text('Du har godkänt den här raden. Den räknas som stämmer överallt.', style: t.bodyMedium)
            else ...[
              Text('Varför det inte stämmer', style: t.titleSmall),
              const SizedBox(height: 4),
              Text(note, style: t.bodyMedium?.copyWith(color: AppTheme.warning, height: 1.35)),
              const SizedBox(height: 10),
              Text(
                  'Kortbolaget betalar ibland ut i nästa månad, till exempel för den sista dagen. Läs då in nästa bankfil, så stäms dagarna av automatiskt. Vet du att allt är rätt kan du godkänna raden själv.',
                  style: t.bodySmall),
            ],
            const SizedBox(height: 14),
            if (approved)
              OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ta bort godkännandet'))
            else
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Godkänn ändå')),
          ]),
        ),
      ),
    );
    if (want == null) return;
    await setBankApproval(repo, days: days, ids: ids, ok: want);
    final a = await loadBankApprovals(repo);
    if (!mounted) return;
    setState(() => _ok = a);
    c.dataChanged();
  }

  bool _zOk(ZCheckLine l) => l.matched || l.days.every(_ok.days.contains);

  List<Widget> _sales(TextTheme t, BankCheckResult r) {
    final z = r.z;
    final good = z.where(_zOk).fold<int>(0, (a, l) => a + l.days.length);
    final total = z.fold<int>(0, (a, l) => a + l.days.length);
    return [
      const SizedBox(height: 16),
      Text('Försäljning', style: t.titleMedium),
      const SizedBox(height: 6),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$good av $total', style: t.titleMedium),
            const TextSpan(text: ' Z-rapportdagar stämmer mot banken'),
          ])),
        ),
      ),
      const SizedBox(height: 10),
      if (z.isEmpty)
        const Padding(padding: EdgeInsets.all(12), child: Text('Inga Z-rapporter med kortbelopp för de här datumen.'))
      else
        _card([
          for (final l in z)
            InkWell(
              onTap: l.matched
                  ? null
                  : () => _details(
                        title: 'Z ${SwedishDates.mediumDay(l.days.first)}${l.days.length > 1 ? ' – ${SwedishDates.mediumDay(l.days.last)}' : ''}',
                        facts: [
                          'Kort och Swish enligt Z-rapporterna: ${l.expected.format(unit: false, compact: true)}',
                          '${l.days.length} ${l.days.length == 1 ? 'dag' : 'dagar'}: ${l.days.map((d) => SwedishDates.mediumDay(d)).join(', ')}',
                        ],
                        note: l.note,
                        approved: _zOk(l),
                        days: l.days,
                        ids: const [],
                      ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.matched ? SwedishDates.mediumDay(l.depositDate!) : 'Ingen insättning'),
                  Text(
                      'Z ${l.days.length == 1 ? SwedishDates.mediumDay(l.days.first) : '${SwedishDates.mediumDay(l.days.first)} – ${SwedishDates.mediumDay(l.days.last)}'}: ${l.expected.format(unit: false, compact: true)}',
                      style: t.bodySmall),
                  if (l.days.length > 1)
                    Text('${l.days.length} dagar: ${l.days.map((d) => d.substring(8).replaceFirst(RegExp('^0'), '')).join(', ')}', style: t.bodySmall),
                  if (!_zOk(l)) _why(t, l.note),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (l.matched) ...[
                  Text((l.expected - l.fee).format(unit: false, compact: true), style: t.titleSmall),
                  Text('avgift ${l.fee.format(unit: false, compact: true)}', style: t.bodySmall),
                ] else
                  Text('saknar ${l.expected.format(unit: false, compact: true)}', style: t.bodySmall),
              ]),
              const SizedBox(width: 8),
              _status(l.matched ? 'Stämmer' : _zOk(l) ? 'Godkänd' : (l.pending ? 'Väntar' : 'Kolla'), _zOk(l)),
              if (!l.matched) const Icon(Icons.chevron_right, size: 18),
            ]),
            ),
        ]),
      if (z.any((l) => !l.matched && !l.pending)) ...[
        const SizedBox(height: 10),
        _notice('En rad som inte stämmer kan vara en insättning som inte finns i filen ännu, en Z-rapport med fel kortbelopp, eller en dag som är betald på annat sätt.'),
      ],
      if (r.games.isNotEmpty) ...[
        const SizedBox(height: 10),
        _card([
          for (final e in r.games)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title),
                  Text('Tillhanda ${SwedishDates.mediumDay(e.settleDate)}', style: t.bodySmall),
                  if (!e.found) _why(t, e.note),
                ]),
              ),
              Text(e.settlement.format(unit: false, compact: true), style: t.titleSmall),
              const SizedBox(width: 8),
              _status(e.found ? 'Stämmer' : 'Kolla', e.found),
            ]),
        ]),
      ],
    ];
  }

  List<Widget> _expenses(TextTheme t, BankCheckResult r) {
    final inv = r.invoices;
    return [
      const SizedBox(height: 16),
      Text('Utgifter', style: t.titleMedium),
      const SizedBox(height: 6),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '${inv.where((e) => e.found || _ok.invoices.contains(e.id)).length} av ${inv.length}', style: t.titleMedium),
            const TextSpan(text: ' betalda med bank eller kort hittades i filen'),
          ])),
        ),
      ),
      const SizedBox(height: 10),
      if (inv.isEmpty)
        const Padding(padding: EdgeInsets.all(12), child: Text('Inga kvitton eller fakturor betalda med bank eller kort för de här datumen.'))
      else
        _card([
          for (final e in inv)
            InkWell(
              onTap: e.found
                  ? null
                  : () => _details(
                        title: e.supplier.isEmpty ? 'Okänd leverantör' : e.supplier,
                        facts: ['${SwedishDates.mediumDay(e.date)}, ${e.total.format(unit: false, compact: true)}'],
                        note: e.note,
                        approved: _ok.invoices.contains(e.id),
                        days: const [],
                        ids: [e.id],
                      ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.supplier.isEmpty ? 'Okänd leverantör' : e.supplier),
                  Text(SwedishDates.mediumDay(e.date), style: t.bodySmall),
                  if (!e.found && !_ok.invoices.contains(e.id)) _why(t, e.note),
                ]),
              ),
              Text(e.total.format(unit: false, compact: true), style: t.titleSmall),
              const SizedBox(width: 8),
              _status(e.found ? 'Hittad' : _ok.invoices.contains(e.id) ? 'Godkänd' : 'Hittades inte', e.found || _ok.invoices.contains(e.id)),
              if (!e.found) const Icon(Icons.chevron_right, size: 18),
            ]),
            ),
        ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _res;
    return Scaffold(
      appBar: AppBar(title: Text(widget.invoices ? 'Utgifter mot bank' : 'Försäljning mot bank')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _notice('Bankfilen läses bara här och sparas inte. Appen kontrollerar både Z-rapporternas kortbelopp och dina fakturor och kvitton mot samma fil, '
                    'och sparar bara om varje rad hittades (ja eller nej) med en kort förklaring när den inte gjorde det. '
                    'Kortinsättningar kommer några dagar senare, ibland för flera dagar i ett, minus avgift.'),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: TextStyle(color: AppTheme.danger)),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: Text(r == null || r.isEmpty ? 'Välj bankfil' : 'Välj en annan bankfil'),
                  onPressed: _pick,
                ),
                if (r != null && !r.isEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Senaste bankfil: ${SwedishDates.mediumDay(r.from)} – ${SwedishDates.mediumDay(r.to)}, inläst ${SwedishDates.mediumDay(r.readAt)}.', style: t.bodySmall),
                  ...(widget.invoices ? [..._expenses(t, r), ..._sales(t, r)] : [..._sales(t, r), ..._expenses(t, r)]),
                ] else if (r != null)
                  const Padding(padding: EdgeInsets.only(top: 12), child: Text('Inga Z-rapporter eller betalda utgifter för de här datumen.')),
              ],
            ),
    );
  }
}
