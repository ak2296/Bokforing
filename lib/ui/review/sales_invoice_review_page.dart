import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../domain/invoice_parser.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/pay_method.dart';
import '../../domain/text_patterns.dart';
import '../../domain/vat.dart';
import '../../export/sales_invoice_pdf.dart';
import '../app_icons.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../theme.dart';
import '../settings/activation_page.dart';
import '../widgets/fields.dart';
import '../widgets/pay_method_choice.dart';
import 'payslip_output.dart';
import 'review_common.dart';
import 'sales_invoice_writer.dart';

/// An invoice the owner sent to a customer: income, not a cost. Also used to open a saved
/// one, to mark it paid or delete it.
class SalesInvoiceReviewPage extends StatefulWidget {
  final InvoiceDraft? draft;

  /// The customer as read from the paper.
  final String customer;
  final ScanContext? scan;
  final SalesInvoice? existing;
  const SalesInvoiceReviewPage({super.key, this.draft, this.customer = '', this.scan, this.existing});

  @override
  State<SalesInvoiceReviewPage> createState() => _SalesInvoiceReviewPageState();
}

/// One moms rate on the invoice and its moms.
class _VatRow {
  VatRate? rate;
  final TextEditingController vat;

  /// Typed by the owner or printed on the paper: never worked out again.
  bool fixed;
  _VatRow(this.rate, String text) : vat = TextEditingController(text: text), fixed = text.isNotEmpty;
}

class _SalesInvoiceReviewPageState extends State<SalesInvoiceReviewPage> {
  final _form = GlobalKey<FormState>();
  final _dateKey = GlobalKey();
  final _totalKey = GlobalKey();
  final _vatKey = GlobalKey();
  late final TextEditingController _customer, _number, _date, _due, _total, _paidDate;
  late final List<_VatRow> _rows;
  late bool _paid;
  late PayMethod _method;
  late List<PaymentPart> _split;

  /// The split as it adds up to [total] today: the last part is always the rest.
  List<PaymentPart> _partsFor(Money total) {
    if (!_paid || _split.length < 2) return const [];
    final first = _split.sublist(0, _split.length - 1);
    return [...first, PaymentPart(_split.last.method, total - Money.sum(first.map((p) => p.amount)))];
  }

  String _paidWith(Money total) {
    final parts = _partsFor(total);
    return parts.isEmpty
        ? _method.label
        : [for (final p in parts) '${p.method.label} ${p.amount.format()}'].join('\n');
  }
  bool _edited = false;
  bool _saving = false;

  /// Writing the invoice here: only for one typed in by hand, or one written before.
  late final bool _canWrite = widget.scan == null && widget.draft == null && (widget.existing == null || widget.existing!.paper.isNotEmpty);
  late final _writer = InvoiceWriter(widget.existing?.paper ?? '');

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    final e = widget.existing;
    _customer = TextEditingController(text: e?.customer ?? widget.customer);
    _number = TextEditingController(text: e?.invoiceNumber ?? d?.invoiceNumber.value ?? '');
    _date = TextEditingController(
        text: e?.invoiceDate ?? d?.date.value ?? (d == null ? SwedishDates.iso(DateTime.now()) : ''));
    _due = TextEditingController(text: e?.dueDate ?? d?.dueDate.value ?? '');
    _total = TextEditingController(text: (e?.total ?? d?.total.value)?.toInput() ?? '');
    _paid = e?.paid ?? false;
    _paidDate = TextEditingController(text: e?.paidDate ?? '');
    _method = e?.payMethod ?? PayMethod.bank;
    _split = e?.paySplit ?? const [];
    final lines = e?.vatLines ?? d?.vatLines ?? const <InvoiceVatLine>[];
    _rows = [for (final l in lines) _VatRow(l.rate, l.vat.toInput())];
    if (_rows.isEmpty) _rows.add(_VatRow(e == null ? null : VatRate.zero, e == null ? '' : '0'));
    if (_canWrite) _startWriter();
  }

  Future<void> _startWriter() async {
    final repo = AppScope.read(context).repo;
    await _writer.fill(repo);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _writer.dispose();
    super.dispose();
  }

  /// The written rows decide the total and the moms.
  void _fromRows() {
    if (!_writer.on) return;
    final paper = _paperNow();
    _total.text = paper.total.toInput();
    _rows
      ..clear()
      ..addAll([for (final r in paper.perRate) _VatRow(r.rate, r.vat.toInput())]);
    if (_rows.isEmpty) _rows.add(_VatRow(null, ''));
  }

  InvoicePaper _paperNow() {
    InvoicePaper make([String paidWith = '']) => _writer.paper(
        number: _number.text.trim(),
        date: _date.text.trim(),
        due: _due.text.trim(),
        customer: _customer.text.trim(),
        paidDate: _paid ? _paidDate.text.trim() : '',
        paidWith: paidWith);
    final paper = make();
    return _paid ? make(_paidWith(paper.total)) : paper;
  }

  /// Set once saved, so a second print, PDF or mail updates the same sale.
  int? _savedId;

  /// Customer and number at that save.
  (String, String)? _savedFor;
  (String, String) get _who => (_customer.text.trim(), _number.text.trim());
  bool _storing = false;

  Future<void> _switched(bool on) async {
    if (on && _number.text.isEmpty) {
      _number.text = await _writer.nextNumber(AppScope.read(context).repo);
      if (!mounted) return;
    }
    setState(() {
      _edited = true;
      _fromRows();
    });
  }

  Future<void> _paperOut(PayslipPaper way) async {
    if (_writer.badRow case final bad?) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bad)));
      return;
    }
    final paper = _paperNow();
    final missing = [
      if (paper.customer.isEmpty) 'kund',
      if (paper.customerAddress.isEmpty) 'kundens adress',
      if (paper.number.isEmpty) 'fakturanummer',
      if (!SwedishDates.isValidIso(paper.date)) 'fakturadatum',
      if (!SwedishDates.isValidIso(paper.due)) 'förfallodatum',
      if (paper.rows.isEmpty || paper.total.isZero) 'minst en rad med text, antal och pris',
      if (paper.ocr.isNotEmpty && !RegExp(r'^\d+$').hasMatch(paper.ocr)) 'ett OCR-nummer med bara siffror',
      if (!_paid && paper.bankgiro.isEmpty) 'ditt bankgiro',
      if (_paid && !SwedishDates.isValidIso(paper.paidDate)) 'betalningsdatum',
    ];
    final company = await AppScope.read(context).repo.profile();
    if (!mounted) return;
    if (company.name.isEmpty || company.orgNumber.isEmpty || company.address.isEmpty) missing.add('företagets uppgifter i Inställningar');
    if (paper.vatNumber.isEmpty && paper.perRate.any((r) => !r.vat.isZero)) missing.add('ditt momsregistreringsnummer');
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fyll i först: ${missing.join(', ')}.')));
      return;
    }
    // One act: the invoice goes out and the sale is booked.
    final first = widget.existing == null && _savedId == null;
    if (!await _store() || !mounted) return;
    if (first) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Försäljningen är sparad i bokföringen.')));
    }
    // Read again: the number may be new if this became another invoice.
    await outputSalesInvoice(context, _paperNow(), way, company: company);
  }

  void _changed([String? _]) => setState(() => _edited = true);

  /// With one rate and no moms on the paper, the moms is taken out of the total.
  void _fillVat() {
    final r = _rows.first;
    if (_rows.length != 1 || r.fixed || r.rate == null) return;
    final total = Money.parse(_total.text);
    r.vat.text = total == null ? '' : VatCalculator.vatFromGross(total, r.rate!).toInput();
  }

  void _blocked(String message, GlobalKey key) {
    _form.currentState?.validate();
    showBlocked(context, message, key);
  }

  Future<void> _save() async {
    final date = _date.text.trim();
    if (await _store() && mounted) showSaved(context, date: date);
  }

  /// Books the sale as the form stands. False when something is missing or the user stopped.
  Future<bool> _store() async {
    if (_storing) return false; // a second tap while the first is still saving
    _storing = true;
    try {
      return await _book();
    } finally {
      _storing = false;
    }
  }

  Future<bool> _book() async {
    if (!await requireLicense(context) || !mounted) return false;
    if (_writer.on) {
      if (_writer.badRow case final bad?) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bad)));
        return false;
      }
    }
    // The form may have been reused for another customer after a print or save.
    // Editing a saved one is just an edit; only a new form can become a second invoice.
    if (widget.existing == null && _savedId != null && _savedFor != _who) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Ny faktura?'),
          content: Text('Du har redan sparat faktura ${_savedFor!.$2} till ${_savedFor!.$1}. Ska den ändras, eller är detta en ny?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ändra det sparade')),
            FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ny faktura')),
          ],
        ),
      );
      if (replace == null || !mounted) return false;
      if (!replace) {
        _savedId = null;
        if (_number.text.trim() == _savedFor!.$2) {
          _number.text = await _writer.nextNumber(AppScope.read(context).repo);
          if (!mounted) return false;
        }
      }
    }
    _fromRows();
    final date = _date.text.trim();
    final total = Money.parse(_total.text);
    if (!SwedishDates.isValidIso(date)) return _no('Fyll i fakturadatumet innan du sparar.', _dateKey);
    if (total == null || total.isZero) return _no('Fyll i summan att betala innan du sparar.', _totalKey);
    final lines = <InvoiceVatLine>[];
    for (final r in _rows) {
      final vat = r.rate == VatRate.zero ? Money.zero : Money.parse(r.vat.text);
      if (r.rate == null || vat == null) {
        return _no('Välj momssatsen på fakturan (0 % om den är momsfri) och fyll i momsen.', _vatKey);
      }
      lines.add(InvoiceVatLine(rate: r.rate!, vat: vat));
    }
    if (_paid && !SwedishDates.isValidIso(_paidDate.text.trim())) {
      return _no('Fyll i dagen pengarna kom in, eller stäng av Betald.', _vatKey);
    }
    final parts = _partsFor(total);
    if (parts.isNotEmpty && !PaymentPart.valid(parts, total)) {
      return _no('Delbeloppen måste vara över 0 och bli hela summan.', _vatKey);
    }
    final controller = AppScope.read(context);
    final old = widget.existing;
    var sale = SalesInvoice(
      id: old?.id ?? _savedId,
      invoiceDate: date,
      dueDate: _due.text.trim().isEmpty ? null : _due.text.trim(),
      customer: _customer.text.trim(),
      invoiceNumber: _number.text.trim(),
      ocr: _writer.on ? (_paperNow().ocr.isEmpty ? _paperNow().message : _paperNow().ocr) : old?.ocr ?? widget.draft?.ocrReference.value ?? '',
      paper: _writer.on ? jsonEncode(_paperNow().toJson()) : old?.paper ?? '',
      total: total,
      vatLines: lines,
      paidDate: _paid ? _paidDate.text.trim() : null,
      payMethod: !_paid
          ? PayMethod.bank
          : parts.isEmpty
              ? _method
              : (parts.toList()..sort((a, b) => b.amount.ore.compareTo(a.amount.ore))).first.method,
      paySplit: parts,
      meta: RecordMeta(
        source: old?.meta.source ?? (widget.scan == null ? RecordSource.manual : RecordSource.ocr),
        manuallyEdited: _edited,
        scanId: old?.meta.scanId,
      ),
    );
    final dupes = await controller.repo.findDuplicateSalesInvoices(sale);
    if (dupes.isNotEmpty && mounted) {
      final choice = await duplicateDialog(context,
          title: 'Den här fakturan kan redan vara registrerad.',
          showExistingAvailable: false,
          lines: [for (final o in dupes) '${o.invoiceDate} · ${o.customer} · ${o.total.format()}']);
      if (choice != DuplicateChoice.saveAnyway || !mounted) return false;
    }
    setState(() => _saving = true);
    try {
      final scanId = await widget.scan?.persist(controller);
      if (scanId != null) {
        sale = SalesInvoice(
            invoiceDate: sale.invoiceDate,
            dueDate: sale.dueDate,
            customer: sale.customer,
            invoiceNumber: sale.invoiceNumber,
            ocr: sale.ocr,
            total: sale.total,
            vatLines: sale.vatLines,
            paidDate: sale.paidDate,
            paper: sale.paper,
            payMethod: sale.payMethod,
            paySplit: sale.paySplit,
            meta: sale.meta.copyWith(scanId: scanId));
      }
      _savedId = await controller.repo.saveSalesInvoice(sale);
      _savedFor = _who;
      if (_writer.on) await _writer.remember(controller.repo);
      controller.dataChanged();
      if (mounted) setState(() => _saving = false);
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
      return false;
    }
  }

  bool _no(String message, GlobalKey key) {
    _blocked(message, key);
    return false;
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ta bort fakturan?'),
        content: const Text('Försäljningen tas bort från bokföringen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ta bort')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.deleteSalesInvoice(widget.existing!.id!);
    controller.dataChanged();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _rescan() async {
    final navigator = Navigator.of(context);
    await widget.scan?.discardImages();
    navigator.pop();
    if (!navigator.mounted) return;
    await startScan(navigator.context, sale: true);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    Confidence? conf(Extracted<Object?>? e) =>
        widget.scan == null || e == null ? null : (e.hasValue ? e.confidence : Confidence.low);
    final total = Money.parse(_total.text);
    final vat = Money.sum(_rows.map((r) => r.rate == VatRate.zero ? Money.zero : Money.parse(r.vat.text) ?? Money.zero));
    return ReviewScaffold(
      title: widget.existing != null ? 'Redigera försäljningsfaktura' : 'Kontrollera uppgifterna',
      scan: widget.scan,
      editing: true,
      saving: _saving,
      onSave: _save,
      onRescan: widget.scan == null ? null : _rescan,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DocTypeHeader(label: 'Försäljningsfaktura (intäkt)'),
            NoteCard(_writer.on
                ? 'Fakturan sparas som försäljning när du skriver ut, sparar eller mejlar den.'
                : 'Du har skickat fakturan till en kund. Beloppet räknas som försäljning.'),
            FormCard('Fakturauppgifter', [
            PlainField(
                controller: _customer,
                label: 'Kund',
                confidence: widget.scan == null || _customer.text.isEmpty ? null : Confidence.medium,
                enabled: true,
                onChanged: _changed),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _dateKey,
              child: DateField(
                  controller: _date, label: 'Fakturadatum', confidence: conf(d?.date), enabled: true, onChanged: _changed),
            ),
            const SizedBox(height: 12),
            DateField(
                controller: _due, label: 'Förfallodatum', confidence: conf(d?.dueDate), enabled: true, onChanged: _changed),
            const SizedBox(height: 12),
            PlainField(
                controller: _number,
                label: 'Fakturanummer',
                confidence: conf(d?.invoiceNumber),
                enabled: true,
                onChanged: _changed),
            ]),
            if (_canWrite)
              _writer.card(context, number: _number.text.trim(), onChanged: () => setState(() {
                    _edited = true;
                    _fromRows();
                  }), onSwitch: _switched),
            // While writing, the rows decide the amounts.
            if (!_writer.on) FormCard('Belopp och moms', [
            KeyedSubtree(
              key: _totalKey,
              child: MoneyField(
                  controller: _total,
                  label: 'Att betala, inkl. moms',
                  confidence: conf(d?.total),
                  enabled: true,
                  onChanged: (_) => setState(() {
                        _edited = true;
                        _fillVat();
                      })),
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _vatKey,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, r) in _rows.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: MoneyField(
                            controller: r.vat,
                            label: 'Moms',
                            // The remove button leaves no room for the longer example.
                            hint: _rows.length > 1 ? '1250,50' : 't.ex. 1250,50',
                            confidence: null,
                            enabled: r.rate != VatRate.zero,
                            onChanged: (_) => setState(() {
                                  _edited = true;
                                  r.fixed = true;
                                })),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: LabeledField('Momssats', DropdownButtonFormField<VatRate?>(
                          key: ValueKey((i, r.rate)),
                          initialValue: r.rate,
                          items: [
                            const DropdownMenuItem(value: null, child: Text('Välj')),
                            for (final v in const [VatRate.twentyFive, VatRate.twelve, VatRate.six, VatRate.zero])
                              DropdownMenuItem(value: v, child: Text(v.label)),
                          ],
                          onChanged: (v) => setState(() {
                            _edited = true;
                            r.rate = v;
                            if (v == VatRate.zero) r.vat.text = '0';
                            _fillVat();
                          }),
                        )),
                      ),
                      if (_rows.length > 1)
                        Padding(
                          // Level with the box, below its name.
                          padding: const EdgeInsets.only(top: 27),
                          child: IconButton(
                              tooltip: 'Ta bort momsraden',
                              onPressed: () => setState(() {
                                    _edited = true;
                                    _rows.removeAt(i);
                                  }),
                              icon: const Icon(AppIcons.close, size: 18)),
                        ),
                    ]),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _rows.add(_VatRow(null, ''))),
                    child: const Text('Lägg till momssats'),
                  ),
                ),
              ]),
            ),
            if (total != null)
              Text('Försäljning exkl. moms: ${(total - vat).format()}', style: Theme.of(context).textTheme.bodySmall),
            ]),
            FormCard('Betalning', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Betald'),
              subtitle: const Text('Kunden har betalat'),
              value: _paid,
              onChanged: (v) => setState(() {
                _edited = true;
                _paid = v;
                if (v && _paidDate.text.isEmpty) _paidDate.text = SwedishDates.iso(DateTime.now());
              }),
            ),
            if (_paid)
              DateField(controller: _paidDate, label: 'Betalningsdatum', confidence: null, enabled: true, onChanged: _changed),
            if (_paid)
              PayMethodChoice(
                incoming: true,
                value: _method,
                total: Money.parse(_total.text),
                split: _split,
                onSplit: (p) => setState(() {
                  _edited = true;
                  _split = p;
                }),
                onChanged: (m) => setState(() {
                  _edited = true;
                  _method = m;
                }),
              ),
            ]),
            if (_writer.on) _writer.buttons(_paperOut),
            if (widget.existing != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                  onPressed: _delete,
                  style: OutlinedButton.styleFrom(foregroundColor: AppTheme.warning),
                  icon: const Icon(AppIcons.delete, size: 18),
                  label: const Text('Ta bort fakturan')),
            ],
          ],
        ),
      ),
    );
  }
}
