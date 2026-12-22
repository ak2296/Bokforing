import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../domain/invoice_parser.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/text_patterns.dart';
import '../../domain/vat.dart';
import '../app_icons.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../theme.dart';
import '../settings/activation_page.dart';
import '../widgets/fields.dart';
import 'review_common.dart';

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
  bool _edited = false;
  bool _saving = false;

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
    final lines = e?.vatLines ?? d?.vatLines ?? const <InvoiceVatLine>[];
    _rows = [for (final l in lines) _VatRow(l.rate, l.vat.toInput())];
    if (_rows.isEmpty) _rows.add(_VatRow(e == null ? null : VatRate.zero, e == null ? '' : '0'));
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
    if (!await requireLicense(context) || !mounted) return;
    final date = _date.text.trim();
    final total = Money.parse(_total.text);
    if (!SwedishDates.isValidIso(date)) return _blocked('Fyll i fakturadatumet innan du sparar.', _dateKey);
    if (total == null || total.isZero) return _blocked('Fyll i summan att betala innan du sparar.', _totalKey);
    final lines = <InvoiceVatLine>[];
    for (final r in _rows) {
      final vat = r.rate == VatRate.zero ? Money.zero : Money.parse(r.vat.text);
      if (r.rate == null || vat == null) {
        return _blocked('Välj momssatsen på fakturan (0 % om den är momsfri) och fyll i momsen.', _vatKey);
      }
      lines.add(InvoiceVatLine(rate: r.rate!, vat: vat));
    }
    if (_paid && !SwedishDates.isValidIso(_paidDate.text.trim())) {
      return _blocked('Fyll i dagen pengarna kom in, eller stäng av Betald.', _vatKey);
    }
    final controller = AppScope.read(context);
    final old = widget.existing;
    var sale = SalesInvoice(
      id: old?.id,
      invoiceDate: date,
      dueDate: _due.text.trim().isEmpty ? null : _due.text.trim(),
      customer: _customer.text.trim(),
      invoiceNumber: _number.text.trim(),
      ocr: old?.ocr ?? widget.draft?.ocrReference.value ?? '',
      total: total,
      vatLines: lines,
      paidDate: _paid ? _paidDate.text.trim() : null,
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
      if (choice != DuplicateChoice.saveAnyway || !mounted) return;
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
            meta: sale.meta.copyWith(scanId: scanId));
      }
      await controller.repo.saveSalesInvoice(sale);
      controller.dataChanged();
      if (mounted) showSaved(context, date: date);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
    }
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
            const NoteCard('Du har skickat fakturan till en kund. Beloppet räknas som försäljning.'),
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
            FormCard('Belopp och moms', [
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
              subtitle: const Text('Pengarna har kommit in på banken'),
              value: _paid,
              onChanged: (v) => setState(() {
                _edited = true;
                _paid = v;
                if (v && _paidDate.text.isEmpty) _paidDate.text = SwedishDates.iso(DateTime.now());
              }),
            ),
            if (_paid)
              DateField(controller: _paidDate, label: 'Betalningsdatum', confidence: null, enabled: true, onChanged: _changed),
            ]),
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
