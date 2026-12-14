import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/online_parser.dart';
import '../../domain/text_patterns.dart';
import '../../domain/vat.dart';
import '../app_icons.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../settings/activation_page.dart';
import 'invoice_review_page.dart';
import 'review_common.dart';

/// "Kontrollera uppgifterna" for a partner's payout: scan, manual entry or
/// editing a saved payment.
class OnlineReviewPage extends StatefulWidget {
  final OnlineDraft? draft;
  final ScanContext? scan;
  final OnlineSale? existing;

  /// A Svenska Spel redovisning typed in by hand.
  final bool game;
  const OnlineReviewPage({super.key, this.draft, this.scan, this.existing, this.game = false});

  @override
  State<OnlineReviewPage> createState() => _OnlineReviewPageState();
}

class _OnlineReviewPageState extends State<OnlineReviewPage> {
  final _form = GlobalKey<FormState>();
  final _dateKey = GlobalKey();
  final _amountKey = GlobalKey();
  final _vatKey = GlobalKey();
  final _gameKey = GlobalKey();
  late final TextEditingController _date, _partner, _number, _amount, _vat, _cash, _settle, _settleDate;
  VatRate? _rate;

  /// Svenska Spel's Redovisning rather than a delivery partner's payout.
  late final bool _game;

  /// The moms was read from the paper: it is kept as printed, never worked out again.
  late final bool _printed;

  /// The owner typed the moms or picked the rate: nothing is filled in over it.
  bool _vatTyped = false;
  bool _ratePicked = false;
  late bool _editing;
  bool _edited = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    final e = widget.existing;
    _date = TextEditingController(
        text: e?.paymentDate ?? d?.date.value ?? (d == null ? SwedishDates.iso(DateTime.now()) : ''));
    _partner = TextEditingController(text: e?.partner ?? d?.partner.value ?? (widget.game ? 'Svenska Spel' : ''));
    _number = TextEditingController(text: e?.documentNumber ?? d?.documentNumber.value ?? '');
    _amount = TextEditingController(text: (e?.amount ?? d?.amount.value)?.toInput() ?? '');
    final vat = e != null ? (e.vat.isZero ? null : e.vat) : d?.vat.value;
    _vat = TextEditingController(text: vat?.toInput() ?? '');
    _rate = e?.vatRate ?? d?.vatRate;
    _game = e?.isGame ?? d?.game ?? widget.game;
    _printed = !_game && (e != null ? !e.vat.isZero : d?.vat.hasValue ?? false);
    _ratePicked = e != null;
    _cash = TextEditingController(text: (e?.cash ?? d?.cash.value)?.toInput() ?? '');
    _settle = TextEditingController(text: (e?.settlement ?? d?.settlement.value)?.toInput() ?? '');
    _settleDate = TextEditingController(text: e?.settleDate ?? d?.settleDate.value ?? '');
    // Every field can be changed straight away; no "Redigera" step.
    _editing = true;
    if (!_game && e == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (_partner.text.isEmpty) {
          // Most owners have one partner: suggest the latest one.
          final known = await AppScope.read(context).repo.knownPartners();
          if (mounted && known.isNotEmpty && _partner.text.isEmpty) setState(() => _partner.text = known.first);
        }
        await _rememberedRate();
      });
    }
  }

  void _changed([String? _]) => setState(() => _edited = true);

  /// Printed moms that is not the chosen rate's share of the amount.
  bool get _printedMismatch {
    if (!_printed || _rate == null) return false;
    final amount = Money.parse(_amount.text), vat = Money.parse(_vat.text);
    if (amount == null || vat == null) return false;
    return (VatCalculator.vatFromGross(amount, _rate!) - vat).abs() > const Money(3);
  }

  /// The rate last saved for this partner, until the paper or the owner gives one.
  Future<void> _rememberedRate() async {
    if (_ratePicked || (_printed && _rate != null) || !mounted) return;
    final rate = await AppScope.read(context).repo.lastOnlineRate(_partner.text);
    if (!mounted || _ratePicked) return;
    setState(() {
      _rate = rate;
      _fillVat();
    });
  }

  /// Without moms on the paper, the moms is taken out of the amount at the chosen rate;
  /// the amount itself stays as the paper shows it.
  void _fillVat() {
    if (_game || _printed || _vatTyped || _rate == null) return;
    final amount = Money.parse(_amount.text);
    _vat.text = amount == null ? '' : VatCalculator.vatFromGross(amount, _rate!).toInput();
  }

  Future<void> _save() async {
    if (!await requireLicense(context) || !mounted) return;
    final amount = Money.parse(_amount.text);
    final date = _date.text.trim();
    if (!SwedishDates.isValidIso(date)) {
      _blocked(_game ? 'Fyll i datumet (Skapad) innan du sparar.' : 'Fyll i betalningsdatum innan du sparar.', _dateKey);
      return;
    }
    if (amount == null || amount.isZero) {
      _blocked(_game ? 'Fyll i Er andel innan du sparar.' : 'Fyll i betalt belopp innan du sparar.', _amountKey);
      return;
    }
    final cash = _game ? Money.parse(_cash.text) : null;
    final settle = _game ? Money.parse(_settle.text) : null;
    final settleDate = _settleDate.text.trim();
    if (_game && (cash == null || settle == null || !SwedishDates.isValidIso(settleDate))) {
      _blocked('Fyll i Summa kontanter, Att erhålla / Att inbetala och Tillhanda innan du sparar.', _gameKey);
      return;
    }
    final vat = _game ? Money.zero : (_vat.text.trim().isEmpty ? Money.zero : Money.parse(_vat.text));
    // A payout saved before rates were asked for may keep having none.
    final rateNeeded = !_game && (widget.existing == null || widget.existing!.vatRate != null || !(vat?.isZero ?? true));
    if (vat == null || (rateNeeded && _rate == null)) {
      _blocked('Välj momssatsen du säljer med (0 % om försäljningen är momsfri).', _vatKey);
      return;
    }
    final controller = AppScope.read(context);
    final sale = OnlineSale(
      id: widget.existing?.id,
      paymentDate: date,
      partner: _partner.text.trim(),
      documentNumber: _number.text.trim(),
      amount: amount,
      vat: vat,
      vatRate: _game ? VatRate.zero : _rate,
      cash: cash,
      settlement: settle,
      settleDate: _game ? settleDate : null,
      meta: RecordMeta(
        source: widget.existing?.meta.source ?? (widget.scan == null ? RecordSource.manual : RecordSource.ocr),
        manuallyEdited: _edited,
        scanId: widget.existing?.meta.scanId,
      ),
    );
    final dupes = await controller.repo.findDuplicateOnlineSales(sale);
    if (dupes.isNotEmpty && mounted) {
      final choice = await duplicateDialog(context,
          title: 'Den här betalningen kan redan vara registrerad.',
          showExistingAvailable: false,
          lines: [
            for (final o in dupes) '${o.paymentDate} · ${o.partner} · ${o.amount.format()}',
          ]);
      if (choice != DuplicateChoice.saveAnyway || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final scanId = await widget.scan?.persist(controller);
      await controller.repo.saveOnlineSale(scanId == null
          ? sale
          : OnlineSale(
              paymentDate: sale.paymentDate,
              partner: sale.partner,
              documentNumber: sale.documentNumber,
              amount: sale.amount,
              vat: sale.vat,
              vatRate: sale.vatRate,
              cash: sale.cash,
              settlement: sale.settlement,
              settleDate: sale.settleDate,
              meta: sale.meta.copyWith(scanId: scanId),
            ));
      controller.dataChanged();
      if (!mounted) return;
      final fees = widget.draft?.feesInvoice;
      if (fees != null && widget.existing == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Försäljningen är sparad. Kontrollera nu partnerns faktura från samma dokument.')));
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => InvoiceReviewPage(draft: fees)));
        return;
      }
      showSaved(context, date: date);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
    }
  }

  void _blocked(String message, GlobalKey key) {
    setState(() => _editing = true);
    _form.currentState?.validate();
    showBlocked(context, message, key);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    Confidence? conf(Extracted<Object?>? e) =>
        widget.scan == null || e == null ? null : (e.hasValue ? e.confidence : Confidence.low);
    return ReviewScaffold(
      title: widget.existing != null ? (_game ? 'Redigera Svenska Spel' : 'Redigera onlineförsäljning') : 'Kontrollera uppgifterna',
      scan: widget.scan,
      editing: _editing,
      saving: _saving,
      onSave: _save,
      onRescan: widget.scan == null ? null : () => _rescan(context),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DocTypeHeader(label: _game ? 'Svenska Spel, redovisning' : 'Onlineförsäljning'),
            if (d != null)
              for (final n in d.notes) NoteCard(n),
            PlainField(
                controller: _partner,
                label: 'Partner (t.ex. Foodora)',
                confidence: _partner.text.isEmpty ? null : conf(d?.partner),
                enabled: _editing,
                onChanged: (_) {
                  _changed();
                  if (!_game && widget.existing == null) _rememberedRate();
                }),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _dateKey,
              child: DateField(
                  controller: _date,
                  label: _game ? 'Datum (Skapad)' : 'Betalningsdatum',
                  confidence: conf(d?.date),
                  enabled: _editing,
                  onChanged: _changed),
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _amountKey,
              child: MoneyField(
                  controller: _amount,
                  label: _game ? 'Er andel (försäljning, 0 % moms)' : 'Betalt belopp',
                  confidence: conf(d?.amount),
                  enabled: _editing,
                  onChanged: (_) => setState(() {
                        _edited = true;
                        _fillVat();
                      })),
            ),
            const SizedBox(height: 12),
            if (_game)
              KeyedSubtree(
                key: _gameKey,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  MoneyField(
                      controller: _cash,
                      label: 'Summa kontanter (minus om ni betalat ut mer)',
                      confidence: conf(d?.cash),
                      enabled: _editing,
                      onChanged: _changed),
                  const SizedBox(height: 12),
                  MoneyField(
                      controller: _settle,
                      label: 'Att erhålla (plus) / Att inbetala (minus)',
                      confidence: conf(d?.settlement),
                      enabled: _editing,
                      onChanged: _changed),
                  const SizedBox(height: 12),
                  DateField(
                      controller: _settleDate,
                      label: 'Tillhanda (dag i banken)',
                      confidence: conf(d?.settleDate),
                      enabled: _editing,
                      onChanged: _changed),
                ]),
              )
            else
            KeyedSubtree(
              key: _vatKey,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: MoneyField(
                        controller: _vat,
                        label: _printed ? 'Moms (enligt pappret)' : 'Moms (ur beloppet)',
                        confidence: d != null && d.vat.hasValue ? conf(d.vat) : null,
                        enabled: _editing,
                        onChanged: (_) => setState(() {
                              _edited = true;
                              _vatTyped = true;
                            })),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: DropdownButtonFormField<VatRate?>(
                      // The remembered rate arrives after the first frame.
                      key: ValueKey(_rate),
                      initialValue: _rate,
                      decoration: const InputDecoration(labelText: 'Momssats'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Välj')),
                        for (final r in const [VatRate.zero, VatRate.six, VatRate.twelve, VatRate.twentyFive])
                          DropdownMenuItem(value: r, child: Text(r.label)),
                      ],
                      onChanged: _editing ? (v) => setState(() {
                            _rate = v;
                            _edited = true;
                            _ratePicked = true;
                            _fillVat();
                          }) : null,
                    ),
                  ),
                ],
              ),
            ),
            if (_printedMismatch) ...[
              const SizedBox(height: 6),
              Text('Momsen på pappret passar inte momssatsen. Kontrollera mot pappret.',
                  style: TextStyle(color: AppTheme.warning, fontSize: 12.5)),
            ],
            const SizedBox(height: 12),
            PlainField(
                controller: _number,
                label: _game ? 'Vecka' : 'Dokumentnummer',
                confidence: d != null && d.documentNumber.hasValue ? conf(d.documentNumber) : null,
                enabled: _editing,
                onChanged: _changed),
            const SizedBox(height: 12),
            Text(
              _game
                  ? 'Er andel läggs till försäljningen utan moms, inte till Z-rapporten. Summa kontanter räknas i kassan '
                      'och Att erhålla / Att inbetala i banken på dagen Tillhanda.'
                  : 'Beloppet läggs till månadens totala försäljning som det står på pappret. Momsen är utgående moms: '
                      'visar pappret den används den, annars räknas den ur beloppet med momssatsen du säljer med. '
                      'Satsen sparas för partnern till nästa gång.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rescan(BuildContext context) async {
    final navigator = Navigator.of(context);
    await widget.scan?.discardImages();
    navigator.pop();
    if (!navigator.mounted) return;
    await startScan(navigator.context, online: true);
  }
}

/// A month's payments behind the Onlineförsäljning row (or, with [games], the
/// Svenska Spel row), to check, correct or delete a single one.
class OnlinePaymentsPage extends StatelessWidget {
  final YearMonth month;
  final bool games;
  const OnlinePaymentsPage({super.key, required this.month, this.games = false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${games ? 'Svenska Spel' : 'Onlineförsäljning'}, ${month.title.toLowerCase()}')),
        body: Reloading<List<OnlineSale>>(
          deps: month.title,
          loader: (c) async => [
            for (final s in await c.repo.onlineSalesBetween(month.firstDay, month.lastDay))
              if (s.isGame == games) s,
          ],
          builder: (context, list) {
            if (list.isEmpty) {
              return EmptyState(
                  icon: AppIcons.delivery, text: games ? 'Ingen Svenska Spel-redovisning den här månaden.' : 'Ingen onlineförsäljning den här månaden.');
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final s in list)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      title: Text(s.partner.isEmpty ? 'Onlineförsäljning' : s.partner),
                      subtitle: Text(s.paymentDate),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(s.amount.format(), style: moneyStyle),
                        IconButton(
                          tooltip: 'Ta bort',
                          icon: const Icon(AppIcons.delete),
                          onPressed: () async {
                            final controller = AppScope.read(context);
                            final ok = await confirmDialog(context,
                                title: 'Ta bort betalningen?',
                                message: 'Beloppet tas bort från månadens försäljning.',
                                confirm: 'Ta bort');
                            if (!ok) return;
                            await controller.repo.deleteOnlineSale(s.id!);
                            controller.dataChanged();
                          },
                        ),
                      ]),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute(builder: (_) => OnlineReviewPage(existing: s))),
                    ),
                  ),
                const SizedBox(height: 8),
                Text('Summa ${Money.sum(list.map((s) => s.amount)).format()}',
                    textAlign: TextAlign.right, style: moneyStyle.copyWith(fontWeight: FontWeight.w500)),
              ],
            );
          },
        ),
      );
}
