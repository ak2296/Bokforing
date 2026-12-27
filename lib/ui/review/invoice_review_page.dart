import 'dart:io';

import 'package:flutter/material.dart';

import '../app_icons.dart';

import '../../app/app_controller.dart';
import '../../domain/cost_types.dart';
import '../../domain/dates.dart';
import '../../domain/invoice_parser.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/pay_method.dart';
import '../../domain/payment_detector.dart';
import '../../domain/supplier_hints.dart';
import '../../domain/text_patterns.dart';
import '../../domain/validation.dart';
import '../../domain/vat.dart';
import '../record_details.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/pay_method_choice.dart';
import '../widgets/cost_type_dialog.dart';
import 'ai_assist.dart';
import '../settings/activation_page.dart';
import 'review_common.dart';
import '../../domain/euro.dart';

class _VatRow {
  VatRate rate;
  final TextEditingController amount;
  final Money? net;
  final Money? gross;
  bool calculated;
  _VatRow(this.rate, String amount, {this.net, this.gross, this.calculated = false})
      : amount = TextEditingController(text: amount);
}

/// "Kontrollera uppgifterna" for an invoice or receipt. Used after a scan,
/// for manual entry (no draft) and for editing a saved invoice.
class InvoiceReviewPage extends StatefulWidget {
  final InvoiceDraft? draft;
  final ScanContext? scan;
  final Invoice? existing;
  final bool fromAi;

  /// The euro rate fetched while the paper was read; null when it was not, or could not be.
  final EuroRate? rate;
  const InvoiceReviewPage({super.key, this.draft, this.scan, this.existing, this.fromAi = false, this.rate});

  @override
  State<InvoiceReviewPage> createState() => _InvoiceReviewPageState();
}

class _InvoiceReviewPageState extends State<InvoiceReviewPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _date, _supplier, _number, _total, _vat, _due, _ocr;
  final List<_VatRow> _vatRows = [];
  late bool _editing;
  bool _edited = false;
  bool _saving = false;
  late bool _vatCalculated;
  List<VatRate> _rates = VatRuleSet.current.rates;

  /// Null until known: the user must say whether the document is paid.
  bool? _paid;
  String? _paidReason;
  PaymentKind _kind = PaymentKind.unknown;

  /// The answer to [InvoiceDraft.ownNameQuestion]; null until answered.
  late bool? _nameIsMine = (widget.draft?.ownNameQuestion?.assumeMine ?? false) ? true : null;
  final _dateKey = GlobalKey();
  final _totalKey = GlobalKey();
  late final TextEditingController _paidDate, _bankgiro, _plusgiro;

  /// [CostType.key]; '' until chosen. Suggested from the supplier's last one.
  static const _newCostType = '__ny';
  late String _costType = widget.existing?.costType ?? '';
  bool _costSuggested = false;

  /// Also true before a total is filled in, when the paper says Kreditnota.
  late bool _isCredit =
      (widget.draft?.isCredit ?? false) || (widget.existing?.total.isNegative ?? false);

  /// How it was paid. Only a default or a suggestion from the paper until the owner has chosen.
  PayMethod _payMethod = PayMethod.bank;

  /// A split payment (part cash, part card), parts in absolute kronor; empty when not split.
  List<PaymentPart> _split = [];
  bool _methodConfirmed = false;
  String? _methodReason;
  CompanyForm? _companyForm;

  /// Flips the sign of total, VAT and VAT lines. The amounts themselves are
  /// unchanged; only whether they are added or subtracted.
  void _setCredit(bool credit) {
    void sign(TextEditingController c) {
      final v = Money.parse(c.text);
      if (v == null || v.isZero) return;
      c.text = (credit ? -v.abs() : v.abs()).toInput();
    }

    setState(() {
      _isCredit = credit;
      sign(_total);
      sign(_vat);
      for (final r in _vatRows) {
        sign(r.amount);
      }
      _edited = true;
    });
  }

  /// "Ingen moms" is a 0 kr moms with a 0 % row; the row is what gets saved,
  /// so the switch needs no field of its own in the database.
  bool get _noVat =>
      _vatRows.any((r) => r.rate.basisPoints == 0) && (Money.parse(_vat.text) ?? Money.zero).isZero;

  void _setNoVat(bool on) => setState(() {
        _vatRows.removeWhere((r) => r.rate.basisPoints == 0 || on);
        if (on) {
          _vat.text = Money.zero.toInput();
          _vatRows.add(_VatRow(VatRate.zero, Money.zero.toInput()));
        }
        _vatCalculated = false;
        _edited = true;
      });

  /// With one moms rate the row has no amount of its own: it is the Moms field.
  String _rowText(_VatRow r) => _vatRows.length == 1 ? _vat.text : r.amount.text;

  /// A scanned paper in euro: its amounts are turned into kronor.
  late final bool _euro = widget.existing == null && widget.draft != null && looksLikeEuro(widget.scan?.ocrText ?? '');
  EuroRate? _rate;
  bool _fetching = false;
  late String _fxNote = widget.existing?.fxNote ?? '';

  /// '' (not an EU purchase), 'service' or 'goods'.
  late String? _euChoice = widget.existing?.euPurchase.split(':').first ?? (_euro ? null : '');
  String get _euKind => _euChoice ?? '';

  /// The invoice date the rate was fetched for.
  String _rateDay = '';
  final _typedRate = TextEditingController();
  late VatRate _euRate = widget.existing?.reverseCharge?.rate ?? VatRate.twentyFive;

  /// Puts the euro amounts of the paper in the fields, in kronor.
  void _convert() {
    final d = _d, rate = _rate;
    if (d == null || rate == null) return;
    Money? sek(Money? m) => m == null ? null : inKronor(m, rate.rate);
    _total.text = sek(d.total.value)?.toInput() ?? '';
    final paper = d.total.value;
    if (paper != null) {
      _fxNote = '${paper.format(unit: false)} EUR · kurs ${rate.rate.toStringAsFixed(4).replaceAll('.', ',')} (${rate.date.isEmpty ? 'egen kurs' : 'Riksbanken ${rate.date}'})';
    }
    _fillVat();
  }

  /// Foreign moms is never deducted, so a euro paper starts with none. A seller
  /// with Swedish moms is typed in by hand.
  void _fillVat() {
    _vatRows.clear();
    _vatCalculated = false;
    _vat.text = Money.zero.toInput();
    _vatRows.add(_VatRow(VatRate.zero, Money.zero.toInput()));
  }

  void _onDate() {
    final day = _date.text.trim();
    if (!_euro || day == _rateDay || !SwedishDates.isValidIso(day)) return;
    _rateDay = day;
    _fetchRate();
  }

  void _useTypedRate() {
    final rate = double.tryParse(_typedRate.text.trim().replaceAll(',', '.'));
    if (rate == null || rate <= 0) return;
    setState(() {
      _rate = (rate: rate, date: '');
      _convert();
      _edited = true;
    });
  }

  /// Whether the payment date was read from the paper or typed. The date the form
  /// fills in by itself is not one, and neither is one marked paid later.
  bool _onPaper() {
    final paid = _paidDate.text.trim(), e = widget.existing;
    // Editing a saved one never changes this: a payment entered now is a later one.
    if (e != null) return e.paidOnPaper;
    return Invoice.writtenOnPaper(paid, date: _date.text.trim(), due: _due.text.trim(), read: _d?.paidDate);
  }

  Future<void> _fetchRate() async {
    setState(() => _fetching = true);
    final day = _date.text.trim();
    final rate = await euroRate(SwedishDates.isValidIso(day) ? day : SwedishDates.iso(DateTime.now()));
    if (!mounted) return;
    setState(() {
      _fetching = false;
      _rate = rate;
      if (rate == null) {
        // Back to the paper's euro, so an old conversion is not left standing.
        _total.text = _d?.total.value?.toInput() ?? '';
        _fxNote = '';
      }
      _convert();
    });
  }

  Widget _euCard() {
    final t = Theme.of(context).textTheme;
    final printedVat = _euro && !(_d?.vatTotal.value ?? Money.zero).isZero;
    return FormCard(_euro ? 'Faktura i euro' : 'EU-inköp', [
      if (_euro && _rate == null) ...[
        Text('Kursen kunde inte hämtas. Beloppen nedan står i euro och kan inte sparas än.',
            style: t.bodyMedium?.copyWith(color: AppTheme.warning)),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _fetching ? null : _fetchRate, child: Text(_fetching ? 'Hämtar kursen …' : 'Försök igen')),
        const SizedBox(height: 8),
        LabeledField('Eller skriv kursen (kronor för 1 euro)', TextField(
          controller: _typedRate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        )),
        TextButton(onPressed: _useTypedRate, child: const Text('Räkna om med den kursen')),
      ] else if (_fxNote.isNotEmpty)
        Text('Omräknat till kronor från $_fxNote.', style: t.bodyMedium),
      const SizedBox(height: 12),
      Text('Köpt från ett företag i ett annat EU-land?', style: t.titleSmall),
      const SizedBox(height: 6),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'service', label: Text('Tjänst')),
          ButtonSegment(value: 'goods', label: Text('Vara')),
          ButtonSegment(value: '', label: Text('Nej')),
        ],
        emptySelectionAllowed: true,
        selected: {?_euChoice},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() {
          _euChoice = v.firstOrNull;
          if (_euro) _fillVat();
          _edited = true;
        }),
      ),
      if (_euro && _euChoice == '') ...[
        const SizedBox(height: 8),
        Text('Utländsk moms får inte dras av, så hela beloppet blir kostnad. Står det svensk moms på pappret, skriv in den nedan.', style: t.bodySmall),
      ],
      if (_euKind.isNotEmpty) ...[
        const SizedBox(height: 12),
        LabeledField('Svensk momssats', DropdownButtonFormField<VatRate>(
          initialValue: _euRate,
          items: const [
            DropdownMenuItem(value: VatRate.twentyFive, child: Text('25 %')),
            DropdownMenuItem(value: VatRate.twelve, child: Text('12 %')),
            DropdownMenuItem(value: VatRate.six, child: Text('6 %')),
          ],
          onChanged: (v) => setState(() {
            _euRate = v ?? _euRate;
            _edited = true;
          }),
        )),
        const SizedBox(height: 8),
        Text('Du redovisar momsen själv. Quee lägger den i momsfilen och drar av lika mycket, så du betalar inget extra.', style: t.bodySmall),
        if (printedVat) ...[
          const SizedBox(height: 8),
          Text('Säljaren har tagit moms på fakturan. Den får du inte dra av. Ge säljaren ditt VAT-nummer och be om en kreditnota.',
              style: t.bodySmall?.copyWith(color: AppTheme.warning)),
        ],
      ],
    ]);
  }

  InvoiceDraft? get _d => widget.draft;
  bool get _manual => widget.draft == null && widget.existing == null;

  @override
  void initState() {
    super.initState();
    final d = _d;
    final e = widget.existing;
    String money(Money? m) => m?.toInput() ?? '';
    _date = TextEditingController(text: e?.invoiceDate ?? d?.date.value ?? (_manual ? SwedishDates.iso(DateTime.now()) : ''));
    _supplier = TextEditingController(text: e?.supplier ?? d?.supplier.value ?? '');
    _number = TextEditingController(text: e?.invoiceNumber ?? d?.invoiceNumber.value ?? '');
    _total = TextEditingController(text: money(e?.total ?? d?.total.value));
    _vat = TextEditingController(text: money(e?.vatTotal ?? d?.vatTotal.value));
    _due = TextEditingController(text: e?.dueDate ?? d?.dueDate.value ?? '');
    _ocr = TextEditingController(text: e?.ocrReference ?? d?.ocrReference.value ?? '');
    _vatCalculated = e?.vatCalculated ?? d?.vatCalculated ?? false;
    for (final l in e?.vatLines ?? d?.vatLines ?? const <InvoiceVatLine>[]) {
      _vatRows.add(_VatRow(l.rate, l.vat.toInput(), net: l.net, gross: l.gross, calculated: l.calculated));
    }
    // Every field can be changed straight away; no "Redigera" step.
    _editing = true;

    final p = d?.payment;
    if (e != null) {
      _paid = e.paid;
      _payMethod = e.payMethod;
      if (e.paymentSplit.length > 1) _split = [for (final x in e.paymentSplit) PaymentPart(x.method, x.amount.abs())];
      _methodConfirmed = true;
    } else if (p != null && p.kind != PaymentKind.unknown) {
      _payMethod = p.method ?? PayMethod.bank;
      _methodReason = p.methodReason;
      _kind = p.kind;
      _paid = p.paid;
      _paidReason = _reasonFor(p);
    }
    _paidDate = TextEditingController(
        text: e?.paidDate ?? (_paid == true ? (d?.paidDate ?? d?.date.value ?? SwedishDates.iso(DateTime.now())) : ''));
    _bankgiro = TextEditingController(text: e?.bankgiro ?? d?.bankgiro.value ?? '');
    _plusgiro = TextEditingController(text: e?.plusgiro ?? d?.plusgiro.value ?? '');
    if (_euro) {
      _rate = widget.rate;
      _rateDay = _date.text.trim();
      _date.addListener(_onDate);
      _convert();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = AppScope.read(context).repo;
    repo.vatRates().then((r) {
      if (mounted) setState(() => _rates = r);
    });
    _suggestCostType();
    repo.companyForm().then((f) {
      if (mounted) setState(() => _companyForm = f);
    });
  }

  /// The supplier's cost type from earlier invoices, when none is chosen yet.
  Future<void> _suggestCostType() async {
    if (_costType.isNotEmpty) return;
    final last = await AppScope.read(context).repo.lastCostType(_supplier.text);
    if (!mounted || last == null || _costType.isNotEmpty) return;
    setState(() {
      _costType = last;
      _costSuggested = true;
    });
  }

  String _reasonFor(PaymentDetection p) {
    if (widget.draft?.isCredit ?? false) return 'Retur/kredit: det finns inget att betala';
    if (p.reasons.contains(PaymentDetector.possibleStamp)) return 'Verkar ha en stämpel BETALD. Kontrollera.';
    if (p.reasons.contains(PaymentDetector.cashPayment)) return 'Betalningsvillkor: Kontant. Kontrollera.';
    if (p.kind == PaymentKind.kvitto) return 'Ser ut som ett kvitto (redan betalt)';
    return p.paid ? 'Faktura märkt som betald' : 'Ser ut som en faktura att betala';
  }

  void _setPaid(bool paid, {bool edited = true}) {
    _paid = paid;
    if (paid && _paidDate.text.isEmpty) {
      _paidDate.text = SwedishDates.isValidIso(_date.text.trim()) ? _date.text.trim() : SwedishDates.iso(DateTime.now());
    }
    if (edited) {
      _edited = true;
      _paidReason = null;
    }
  }

  /// What the supplier sends. Paying a faktura does not make it a kvitto.
  PaymentKind get _effectiveKind => _kind != PaymentKind.unknown
      ? _kind
      : _paid == true
          ? PaymentKind.kvitto
          : PaymentKind.faktura;

  /// Why the offline reading is not good enough; empty when it is.
  late final List<String> _aiReasons = _computeAiReasons();

  List<String> _computeAiReasons() {
    final d = _d;
    if (d == null) return const [];
    final out = <String>[
      if (!d.total.hasValue) 'Summan hittades inte' else if (d.total.confidence == Confidence.low) 'Summan är osäker',
      if (!d.date.hasValue) 'Datum hittades inte',
      if (!d.vatTotal.hasValue) 'Momsen hittades inte',
    ];
    if (d.total.hasValue) {
      final draftInvoice = Invoice(
        invoiceDate: d.date.value ?? '2000-01-01',
        total: d.total.value!,
        vatTotal: d.vatTotal.value ?? Money.zero,
        vatLines: d.vatLines,
        meta: const RecordMeta(source: RecordSource.ocr),
      );
      out.addAll(const AccountingValidationEngine()
          .validateInvoice(draftInvoice, net: d.net)
          .where((r) => !r.isOk)
          .map((r) => r.message));
    }
    return out;
  }

  void _changed([String? _]) => setState(() => _edited = true);

  /// The split with signs like the total; the last part is always the rest, so the
  /// parts add up even if the total was changed after the split was made.
  List<PaymentPart> _signedSplit(Money total) {
    if (_split.length < 2) return const [];
    final sign = total.isNegative ? -1 : 1;
    var rest = total.abs();
    final out = <PaymentPart>[];
    for (var i = 0; i < _split.length; i++) {
      final amount = i == _split.length - 1 ? rest : _split[i].amount;
      rest -= amount;
      out.add(PaymentPart(_split[i].method, Money(amount.ore * sign)));
    }
    return out;
  }

  Invoice? _build() {
    // On a kreditnota every amount counts as minus, also one typed without it.
    Money signed(Money m) => _isCredit ? -m.abs() : m;
    final parsedTotal = Money.parse(_total.text);
    if (parsedTotal == null || !SwedishDates.isValidIso(_date.text.trim())) return null;
    final total = signed(parsedTotal);
    final parsedVat = _vat.text.trim().isEmpty ? Money.zero : Money.parse(_vat.text);
    if (parsedVat == null) return null;
    final vat = _euKind.isEmpty ? signed(parsedVat) : Money.zero;
    final split = _paid == true ? _signedSplit(total) : const <PaymentPart>[];
    final lines = <InvoiceVatLine>[];
    for (final r in _vatRows) {
      final v = Money.parse(_rowText(r));
      if (v == null) return null;
      lines.add(InvoiceVatLine(rate: r.rate, vat: signed(v), net: r.net, gross: r.gross, calculated: r.calculated));
    }
    final source = widget.existing?.meta.source ?? (widget.fromAi ? RecordSource.ai : widget.scan == null ? RecordSource.manual : RecordSource.ocr);
    return Invoice(
      id: widget.existing?.id,
      invoiceDate: _date.text.trim(),
      supplier: _supplier.text.trim(),
      invoiceNumber: _number.text.trim(),
      total: total,
      vatTotal: vat,
      vatCalculated: _vatCalculated,
      dueDate: SwedishDates.isValidIso(_due.text.trim()) ? _due.text.trim() : null,
      ocrReference: _ocr.text.trim(),
      vatLines: _euKind.isEmpty ? lines : const [InvoiceVatLine(rate: VatRate.zero, vat: Money.zero)],
      euPurchase: _euKind.isEmpty ? '' : '$_euKind:${_euRate.basisPoints}',
      fxNote: _fxNote,
      meta: RecordMeta(
        source: source,
        manuallyEdited: _edited || (widget.existing?.meta.manuallyEdited ?? false),
        scanId: widget.existing?.meta.scanId,
      ),
      paid: _paid ?? false,
      paidDate: _paid == true && SwedishDates.isValidIso(_paidDate.text.trim()) ? _paidDate.text.trim() : null,
      paidOnPaper: _onPaper(),
      bankgiro: _bankgiro.text.trim(),
      plusgiro: _plusgiro.text.trim(),
      costType: _costType,
      payMethod: _paid != true
          ? PayMethod.bank
          : split.isEmpty
              ? _payMethod
              : (split.toList()..sort((a, b) => b.amount.ore.abs().compareTo(a.amount.ore.abs()))).first.method,
      paymentSplit: split,
    );
  }

  Future<void> _save() async {
    if (!await requireLicense(context) || !mounted) return;
    final valid = _form.currentState?.validate() ?? false;
    if (!valid) {
      setState(() => _editing = true);
      if (!SwedishDates.isValidIso(_date.text.trim())) {
        showBlocked(context, 'Fyll i datum innan du sparar.', _dateKey);
      } else if (Money.parse(_total.text) == null) {
        showBlocked(context, 'Fyll i summan innan du sparar.', _totalKey);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Rätta det som är rödmarkerat innan du sparar.')));
      }
      return;
    }
    final inv = _build();
    if (inv == null) return;
    if (_euro && _rate == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kursen saknas. Tryck på Försök igen.')));
      return;
    }
    if (_euro && _euChoice == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Välj Tjänst, Vara eller Nej för EU-köpet.')));
      return;
    }
    if (inv.paymentSplit.isNotEmpty && !PaymentPart.valid(inv.paymentSplit, inv.total)) {
      setState(() => _editing = true);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Varje del av betalningen måste vara över 0 och delarna ska bli hela summan.')));
      return;
    }
    if (_paid == null) {
      setState(() => _editing = true);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Välj om dokumentet redan är betalt (kvitto) eller ska betalas (faktura).')));
      return;
    }
    final controller = AppScope.read(context);
    final checks =const AccountingValidationEngine().validateInvoice(inv, net: _euro ? null : _d?.net);
    final problems = checks.where((c) => !c.isOk).toList();
    if (problems.isNotEmpty) {
      final ok = await confirmDialog(context,
          title: 'Det finns varningar',
          message: '${problems.map((p) => '• ${p.message}').join('\n')}\n\nVill du spara ändå? Uppgifterna sparas precis som de står.',
          confirm: 'Spara ändå');
      if (!ok || !mounted) return;
    }
    final dupes = await controller.repo.findDuplicateInvoices(inv);
    if (dupes.isNotEmpty && mounted) {
      final choice = await duplicateDialog(context,
          title: 'Den här fakturan kan redan vara registrerad.',
          lines: [
            for (final d in dupes)
              '${d.invoiceDate} · ${d.supplier.isEmpty ? 'Faktura' : d.supplier}'
                  '${d.invoiceNumber.isEmpty ? '' : ' · nr ${d.invoiceNumber}'} · ${d.total.format()}',
          ]);
      if (!mounted) return;
      if (choice == DuplicateChoice.showExisting) {
        await openRecord(context, 'invoice', dupes.first.id!);
        return;
      }
      if (choice != DuplicateChoice.saveAnyway) return;
    }
    setState(() => _saving = true);
    try {
      final scanId = await widget.scan?.persist(controller);
      final toSave = scanId == null ? inv : inv.copyWith(meta: inv.meta.copyWith(scanId: scanId));
      await controller.repo.saveInvoice(toSave);
      await _learnFromCorrections(controller, toSave);
      final question = _d?.ownNameQuestion;
      if (question != null && _nameIsMine == true) await controller.repo.addOwnName(question.name);
      if (!toSave.paid && toSave.dueDate != null) await controller.reminders?.requestPermission();
      controller.dataChanged();
      if (!mounted) return;
      showSaved(context, date: inv.bookingDate);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
    }
  }

  /// For each field the user corrected (or confirmed after a hint), notes
  /// the printed label next to the value, so the next paper from the same
  /// supplier is read there first.
  Future<void> _learnFromCorrections(AppController controller, Invoice saved) async {
    final d = _d;
    final scan = widget.scan;
    if (_euro || d == null || scan == null || saved.supplier.trim().isEmpty) return;
    final rows = scan.ocrText.split('\n');
    String? money(Money? m) => m?.abs().toInput();
    final pairs = <(HintField, String?, Extracted<Object?>)>[
      (HintField.total, money(saved.total), d.total),
      (HintField.vat, saved.vatTotal.isZero ? null : money(saved.vatTotal), d.vatTotal),
      (HintField.number, saved.invoiceNumber, d.invoiceNumber),
      (HintField.ocr, saved.ocrReference, d.ocrReference),
      (HintField.date, saved.invoiceDate, d.date),
      (HintField.due, saved.dueDate, d.dueDate),
    ];
    for (final (field, value, read) in pairs) {
      if (value == null || value.trim().isEmpty) continue;
      final readValue = switch (read.value) {
        final Money m => m.abs().toInput(),
        final Object o => '$o',
        null => null,
      };
      final corrected = readValue != value;
      final confirmedHint = !corrected && (read.source ?? '').startsWith('Efter "');
      if (!corrected && !confirmedHint) continue;
      final label = SupplierHints.labelFor(rows, field, value);
      if (label != null) await controller.repo.learnHint(saved.supplier, field, label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final inv = _build();
    final checks = inv == null ? const <ValidationResult>[] : const AccountingValidationEngine().validateInvoice(inv, net: _euro ? null : d?.net);
    Confidence? conf(Extracted<Object?>? e) =>
        widget.scan == null || e == null ? null : (e.hasValue ? e.confidence : Confidence.low);
    // Optional fields that are simply not on the paper are not uncertain.
    Confidence? optional(Extracted<Object?>? e) => e != null && e.hasValue ? conf(e) : null;
    final linesSum = Money.sum(_vatRows.map((r) => Money.parse(_rowText(r)) ?? Money.zero));
    final vatValue = Money.parse(_vat.text);

    return ReviewScaffold(
      title: widget.existing != null ? 'Redigera faktura' : 'Kontrollera uppgifterna',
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
            DocTypeHeader(
                label: _isCredit
                    ? 'Retur/kredit'
                    : _effectiveKind == PaymentKind.kvitto && _paid == true
                        ? 'Kvitto'
                        : 'Faktura'),
            if (widget.scan != null && !widget.fromAi) AiOfferCard(scan: widget.scan!, reasons: _aiReasons),
            if (d != null)
              for (final n in d.notes) NoteCard(n),
            FormCard('Fakturauppgifter', [
            KeyedSubtree(
              key: _dateKey,
              child: DateField(controller: _date, label: 'Datum', confidence: conf(d?.date), enabled: _editing, onChanged: _changed),
            ),
            if (d?.date.note != null) Text(d!.date.note!, style: Theme.of(context).textTheme.bodySmall),
            if (d != null && d.dateOptions.length > 1 && d.dateOptions.any((o) => o.date != _date.text.trim()))
              Wrap(
                spacing: 6,
                children: [
                  for (final o in d.dateOptions.where((o) => o.date != _date.text.trim()))
                    ActionChip(
                      label: Text('${o.label}: ${o.date}'),
                      onPressed: !_editing
                          ? null
                          : () => setState(() {
                                _date.text = o.date;
                                _edited = true;
                              }),
                    ),
                ],
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Retur/kredit'),
              subtitle: const Text('Retur eller kreditnota: beloppen blir minus och dras av från utgifterna'),
              value: _isCredit,
              onChanged: !_editing ? null : _setCredit,
            ),
            const SizedBox(height: 4),
            PlainField(controller: _supplier, label: 'Leverantör', confidence: conf(d?.supplier), enabled: _editing, onChanged: _changed),
            if (d?.ownNameQuestion != null) _ownNameCard(d!.ownNameQuestion!),
            const SizedBox(height: 12),
            LabeledField('Kostnadstyp', DropdownButtonFormField<String>(
              key: ValueKey('kostnadstyp-$_costSuggested-$_costType'),
              initialValue: _costType,
              isExpanded: true,
              decoration: InputDecoration(
                // Yellow (Kontrollera) until the owner has chosen: empty, or only
                // suggested from the supplier's last invoice.
                filled: true,
                fillColor: _costType.isEmpty || _costSuggested ? AppTheme.unsureTint : AppTheme.surface,
                prefixIcon: _costType.isEmpty || _costSuggested
                    ? Padding(padding: const EdgeInsets.all(12), child: Icon(AppIcons.warning, color: AppTheme.unsure))
                    : Padding(padding: const EdgeInsets.all(12), child: Icon(AppIcons.checkCircle, color: AppTheme.ok)),
                helperText: _costType.isEmpty
                    ? 'Kontrollera: välj kostnadstyp'
                    : _costSuggested
                        ? 'Förslag: samma som förra fakturan från leverantören. Kontrollera'
                        : 'Används i resultatrapporten',
                helperMaxLines: 2,
                helperStyle: _costType.isEmpty || _costSuggested ? TextStyle(color: AppTheme.unsure) : null,
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Ej vald')),
                for (final c in CostType.selectable) DropdownMenuItem(value: c.key, child: Text(c.label)),
                const DropdownMenuItem(value: _newCostType, child: Text('+ Ny kostnadstyp …')),
              ],
              onChanged: !_editing
                  ? null
                  : (v) async {
                      if (v == _newCostType) {
                        final added = await addCostTypeDialog(context);
                        if (added == null || !mounted) {
                          setState(() {});
                          return;
                        }
                        v = added.key;
                      }
                      setState(() {
                        _costType = v ?? '';
                        _costSuggested = false;
                        _edited = true;
                      });
                    },
            )),
            const SizedBox(height: 12),
            ]),
            if (_euro || _euKind.isNotEmpty) _euCard(),
            FormCard('Belopp och moms', [
            // Typed in by hand: nothing sits between the two, so they share a line.
            if (d == null)
              fieldPair(context, _totalField(d, conf, hint: '1250,50'), _vatField(d, conf, hint: '1250,50'), side: widget.scan == null)
            else ...[
              _totalField(d, conf),
              if (!_euro && d.totalCandidates.any((c) => c.value != d.total.value?.abs())) _alternatives(d),
              const SizedBox(height: 12),
              _vatField(d, conf),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ingen moms'),
              subtitle: const Text('Dokumentet har ingen moms, t.ex. inbetalningskort eller momsfri tjänst'),
              value: _noVat,
              onChanged: !_editing ? null : _setNoVat,
            ),
            _vatSection(linesSum, vatValue),
            ]),
            FormCard('Betalningsuppgifter', [
            PlainField(controller: _number, label: 'Fakturanummer', confidence: optional(d?.invoiceNumber), enabled: _editing, onChanged: _changed),
            const SizedBox(height: 12),
            DateField(controller: _due, label: 'Förfallodatum', confidence: optional(d?.dueDate), enabled: _editing, required: false, onChanged: _changed),
            const SizedBox(height: 12),
            PlainField(
                controller: _ocr,
                label: 'OCR-nummer',
                confidence: optional(d?.ocrReference),
                enabled: _editing,
                keyboardType: TextInputType.number,
                onChanged: _changed),
            const SizedBox(height: 16),
            _paymentSection(),
            ]),
            FormCard('Kontroll', [
              if (inv == null)
                const Text('Fyll i datum och summa för att kontrollera beloppen.')
              else
                ValidationList(checks),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _totalField(InvoiceDraft? d, Confidence? Function(Extracted<Object?>?) conf, {String hint = 't.ex. 1250,50'}) => KeyedSubtree(
        key: _totalKey,
        child: MoneyField(controller: _total, label: 'Summa (att betala)', hint: hint, confidence: conf(d?.total), enabled: _editing, onChanged: _changed, minus: _isCredit),
      );

  Widget _vatField(InvoiceDraft? d, Confidence? Function(Extracted<Object?>?) conf, {String hint = 't.ex. 1250,50'}) => _noVat
      ? const LabeledField('Moms', TextField(
          enabled: false,
          textAlign: TextAlign.right,
          decoration: InputDecoration(hintText: 'Ingen moms', suffixText: 'kr'),
        ))
      : MoneyField(
          controller: _vat,
          label: _vatCalculated ? 'Moms (beräknad)' : 'Moms',
          hint: hint,
          confidence: conf(d?.vatTotal),
          enabled: _editing,
          required: false,
          minus: _isCredit,
          onChanged: (v) {
            _vatCalculated = false;
            _changed();
          },
        );

  /// Asks whether a name on the paper is the owner's own company. The answer
  /// is remembered only when the paper is saved.
  Widget _ownNameCard(OwnNameQuestion q) {
    void answer(bool mine) => setState(() {
          _nameIsMine = mine;
          _supplier.text = mine ? (q.otherSupplier ?? '') : q.name;
          _edited = true;
        });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Är "${q.name}" ditt företag?', style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(label: const Text('Mitt företag'), selected: _nameIsMine == true, onSelected: (_) => answer(true)),
                ChoiceChip(label: const Text('Leverantör'), selected: _nameIsMine == false, onSelected: (_) => answer(false)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Kvitto (already paid) or faktura (to pay). Pre-filled from the printed
  /// signals; the user always confirms.
  Widget _paymentSection() {
    final t = Theme.of(context).textTheme;
    final paid = _paid;
    return Padding(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Betalning', style: t.titleSmall),
            if (paid == null) ...[
              const SizedBox(height: 6),
              Text('Är dokumentet redan betalt?', style: TextStyle(color: AppTheme.warning)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => setState(() {
                        _kind = PaymentKind.kvitto;
                        _setPaid(true);
                      }),
                      child: const Text('Betald (kvitto)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => setState(() {
                        _kind = PaymentKind.faktura;
                        _setPaid(false);
                      }),
                      child: const Text('Obetald (faktura)'),
                    ),
                  ),
                ],
              ),
            ] else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Redan betald'),
                subtitle: _paidReason == null ? null : Text(_paidReason!),
                value: paid,
                onChanged: !_editing ? null : (v) => setState(() => _setPaid(v)),
              ),
              if (paid) ...[
                DateField(
                    controller: _paidDate,
                    label: 'Betalningsdatum',
                    enabled: _editing,
                    required: false,
                    onChanged: _changed),
                const SizedBox(height: 10),
                PayMethodChoice(
                  value: _payMethod,
                  confirmed: _methodConfirmed,
                  suggestion: _methodReason,
                  form: _companyForm,
                  total: Money.parse(_total.text),
                  split: _split,
                  onSplit: !_editing
                      ? null
                      : (p) => setState(() {
                            _split = p;
                            _methodConfirmed = true;
                            _edited = true;
                          }),
                  onChanged: !_editing
                      ? (_) {}
                      : (m) => setState(() {
                            _payMethod = m;
                            _methodConfirmed = true;
                            _edited = true;
                          }),
                ),
              ] else ...[
                if (!SwedishDates.isValidIso(_due.text.trim()))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('Fyll i förfallodatum ovan för att få en påminnelse.',
                        style: TextStyle(color: AppTheme.warning)),
                  ),
                PlainField(
                    controller: _bankgiro,
                    label: 'Bankgiro',
                    enabled: _editing,
                    keyboardType: TextInputType.number,
                    onChanged: _changed),
                const SizedBox(height: 8),
                PlainField(
                    controller: _plusgiro,
                    label: 'Plusgiro',
                    enabled: _editing,
                    keyboardType: TextInputType.number,
                    onChanged: _changed),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _alternatives(InvoiceDraft d) {
    final seen = <Money>{if (d.total.value != null) d.total.value!.abs()};
    final options = d.totalCandidates.where((c) => seen.add(c.value)).take(4).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Andra möjliga belopp:'),
          for (final c in options)
            ActionChip(
              label: Text('${c.value.format()} (${c.row.length > 24 ? '${c.row.substring(0, 24)}…' : c.row})'),
              onPressed: !_editing
                  ? null
                  : () => setState(() {
                        _total.text = c.value.toInput();
                        _edited = true;
                      }),
            ),
        ],
      ),
    );
  }

  Widget _vatSection(Money linesSum, Money? vatValue) {
    if (_noVat) {
      return Padding(
        padding: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.zero,
          child: Opacity(
            opacity: 0.5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Moms per momssats', style: Theme.of(context).textTheme.titleSmall),
                const Text('Inaktiv: dokumentet har ingen moms.'),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Moms per momssats', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (_vatRows.isEmpty) const Text('Ingen uppdelning. Lägg till om fakturan visar moms per momssats.'),
            for (final r in _vatRows)
              if (_vatRows.length == 1)
                Row(
                  children: [
                    DropdownButton<int>(
                      value: r.rate.basisPoints,
                      items: [
                        for (final rate in {..._rates, r.rate}.toList()..sort())
                          DropdownMenuItem(value: rate.basisPoints, child: Text(rate.label)),
                      ],
                      onChanged: !_editing
                          ? null
                          : (v) => setState(() {
                                r.rate = VatRate(v!);
                                _edited = true;
                              }),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('på hela momsen')),
                    IconButton(
                      tooltip: 'Ta bort raden',
                      icon: const Icon(AppIcons.close),
                      onPressed: !_editing
                          ? null
                          : () => setState(() {
                                _vatRows.remove(r);
                                _edited = true;
                              }),
                    ),
                  ],
                )
              else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  DropdownButton<int>(
                    value: r.rate.basisPoints,
                    items: [
                      for (final rate in {..._rates, r.rate}.toList()..sort())
                        DropdownMenuItem(value: rate.basisPoints, child: Text(rate.label)),
                    ],
                    onChanged: !_editing
                        ? null
                        : (v) => setState(() {
                              r.rate = VatRate(v!);
                              _edited = true;
                            }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LabeledField(r.calculated ? 'Moms (beräknad)' : 'Moms', TextFormField(
                      controller: r.amount,
                      enabled: _editing,
                      inputFormatters: [if (_isCredit) MinusFormatter()],
                      textAlign: TextAlign.right,
                      style: moneyStyle,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        suffixText: 'kr',
                        isDense: true,
                      ),
                      validator: (v) => Money.parse(v ?? '') == null ? 'Ange ett belopp' : null,
                      onChanged: (_) {
                        r.calculated = false;
                        _changed();
                      },
                    )),
                  ),
                  IconButton(
                    tooltip: 'Ta bort raden',
                    icon: const Icon(AppIcons.close),
                    onPressed: !_editing
                        ? null
                        : () => setState(() {
                              _vatRows.remove(r);
                              _edited = true;
                            }),
                  ),
                ],
              ),
            if (_editing)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(AppIcons.add),
                  label: const Text('Lägg till momssats'),
                  onPressed: () => setState(() {
                    if (_vatRows.length == 1) _vatRows.first.amount.text = _vat.text;
                    _vatRows.add(_VatRow(VatRate.twentyFive, ''));
                    _edited = true;
                  }),
                ),
              ),
            if (_vatRows.isNotEmpty && vatValue != linesSum) ...[
              Text('Summan av momsraderna är ${linesSum.format()}.',
                  style: TextStyle(color: AppTheme.warning)),
              if (_editing)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _vat.text = linesSum.toInput();
                      _vatCalculated = false;
                      _edited = true;
                    }),
                    child: const Text('Använd summan som total moms'),
                  ),
                ),
            ],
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
    await startScan(navigator.context);
  }
}

/// Small preview of a stored image used by the details pages.
class StoredImage extends StatelessWidget {
  final String path;
  const StoredImage(this.path, {super.key});

  @override
  Widget build(BuildContext context) => File(path).existsSync()
      ? Image.file(File(path), fit: BoxFit.contain)
      : const Text('Bilden finns inte längre.');
}
