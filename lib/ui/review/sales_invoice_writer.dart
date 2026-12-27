import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/repository.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/vat.dart';
import '../../export/sales_invoice_pdf.dart';
import '../app_icons.dart';
import '../widgets/fields.dart';
import 'payslip_output.dart';

/// The company's own details on an invoice, kept between invoices.
const _payeeKey = 'invoice_payee';

class _Row {
  final TextEditingController text, qty, price;
  VatRate rate;
  _Row([InvoiceRow? r])
      : text = TextEditingController(text: r?.text ?? ''),
        qty = TextEditingController(text: r == null ? '1' : '${r.quantity}'.replaceAll(RegExp(r'\.0$'), '').replaceAll('.', ',')),
        price = TextEditingController(text: r?.price.toInput() ?? ''),
        rate = r?.rate ?? VatRate.twentyFive;
}

/// The part of the sales invoice form that writes the invoice itself.
class InvoiceWriter {
  bool on = false;
  bool _fskatt = true, _ocr = false;
  final _rows = <_Row>[];
  final _address = TextEditingController();
  final _reference = TextEditingController();
  final _delivered = TextEditingController();
  final _customerVat = TextEditingController();
  final _bankgiro = TextEditingController();
  final _vatNumber = TextEditingController();
  /// The OCR number or the message, when the owner wants another than the automatic one.
  final _payRef = TextEditingController();

  InvoiceWriter(String saved) {
    if (saved.isEmpty) {
      _rows.add(_Row());
      return;
    }
    final p = InvoicePaper.fromJson(jsonDecode(saved) as Map);
    on = true;
    _rows.addAll(p.rows.map(_Row.new));
    _address.text = p.customerAddress;
    _reference.text = p.customerReference;
    _delivered.text = p.delivered;
    _customerVat.text = p.customerVat;
    _bankgiro.text = p.bankgiro;
    _vatNumber.text = p.vatNumber;
    _fskatt = p.fskatt;
    _ocr = p.ocr.isNotEmpty;
    _payRef.text = p.ocr.isEmpty ? p.message : (p.ocr == ocrReference(p.number) ? '' : p.ocr);
  }

  /// A new invoice starts with the company's details and the next number of the year.
  Future<void> fill(Repository repo) async {
    if (on) return;
    final saved = await repo.setting(_payeeKey);
    if (saved != null) {
      final j = jsonDecode(saved) as Map;
      _bankgiro.text = j['bankgiro'] as String;
      _vatNumber.text = j['vat'] as String;
      _fskatt = j['fskatt'] as bool;
      _ocr = j['ocr'] as bool;
    }
  }

  /// The next number of the year, "2026-002".
  Future<String> nextNumber(Repository repo) async {
    final year = '${DateTime.now().year}';
    var last = 0;
    for (final s in await repo.salesInvoicesBetween('$year-01-01', '$year-12-31')) {
      final n = int.tryParse(RegExp('^$year-(\\d+)\$').firstMatch(s.invoiceNumber)?[1] ?? '') ?? 0;
      if (n > last) last = n;
    }
    return '$year-${'${last + 1}'.padLeft(3, '0')}';
  }

  Future<void> remember(Repository repo) => repo.setSetting(_payeeKey,
      jsonEncode({'bankgiro': _bankgiro.text.trim(), 'vat': _vatNumber.text.trim(), 'fskatt': _fskatt, 'ocr': _ocr}));

  InvoicePaper paper({required String number, required String date, required String due, required String customer,
          String paidDate = '', String paidWith = ''}) =>
      InvoicePaper(
        number: number,
        date: date,
        due: due,
        delivered: _delivered.text.trim(),
        customer: customer,
        customerAddress: _address.text.trim(),
        customerReference: _reference.text.trim(),
        customerVat: _customerVat.text.trim(),
        bankgiro: _bankgiro.text.trim(),
        vatNumber: _vatNumber.text.trim(),
        fskatt: _fskatt,
        ocr: !_ocr ? '' : (_payRef.text.trim().isEmpty ? ocrReference(number) : _payRef.text.trim()),
        message: _ocr ? '' : _payRef.text.trim(),
        paidDate: paidDate,
        paidWith: paidWith,
        rows: [
          for (final r in _rows)
            if (r.text.text.trim().isNotEmpty && Money.parse(r.price.text) != null)
              InvoiceRow(r.text.text.trim(), double.tryParse(r.qty.text.trim().replaceAll(',', '.')) ?? 0,
                  Money.parse(r.price.text)!, r.rate),
        ],
      );

  /// The first row that is begun but not complete, or null. Empty rows are ignored.
  String? get badRow {
    for (final (i, r) in _rows.indexed) {
      final text = r.text.text.trim(), price = r.price.text.trim();
      if (text.isEmpty && price.isEmpty) continue;
      final qty = double.tryParse(r.qty.text.trim().replaceAll(',', '.'));
      if (text.isEmpty || Money.parse(price) == null || qty == null || qty <= 0) {
        return 'Rad ${i + 1} är inte klar: fyll i text, antal och pris.';
      }
    }
    return null;
  }

  Widget card(BuildContext context,
      {required String number, required VoidCallback onChanged, required ValueChanged<bool> onSwitch}) {
    Widget field(TextEditingController c, String label, {int lines = 1, TextInputType? type, String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LabeledField(label, TextFormField(
              controller: c, maxLines: lines, minLines: 1, keyboardType: type, decoration: InputDecoration(hintText: hint),
              onChanged: (_) => onChanged())),
        );
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return FormCard('Skriv fakturan', [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Gör fakturan i Quee'),
        subtitle: const Text('Skriv ut, spara eller mejla den. Försäljningen sparas samtidigt.'),
        value: on,
        onChanged: (v) {
          on = v;
          onSwitch(v);
        },
      ),
      if (on) ...[
        field(_address, 'Kundens adress', lines: 3, type: TextInputType.multiline),
        field(_reference, 'Kundens referens (frivilligt)'),
        field(_delivered, 'Leveransdatum, om det skiljer sig (frivilligt)'),
        for (final (i, r) in _rows.indexed) ...[
          const Divider(),
          field(r.text, 'Rad ${i + 1}: vad säljer du?'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: field(r.qty, 'Antal', type: decimal)),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: field(r.price, 'Pris per st, utan moms', type: decimal)),
          ]),
          // No 0 % here: such an invoice must state why, which is not built.
          LabeledField('Momssats', DropdownButtonFormField<VatRate>(
            key: ObjectKey(r),
            initialValue: r.rate,
            items: [
              for (final v in const [VatRate.twentyFive, VatRate.twelve, VatRate.six])
                DropdownMenuItem(value: v, child: Text(v.label)),
            ],
            onChanged: (v) {
              r.rate = v ?? r.rate;
              onChanged();
            },
          )),
          if (_rows.length > 1)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                  onPressed: () {
                    _rows.remove(r);
                    onChanged();
                  },
                  child: const Text('Ta bort raden')),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
              onPressed: () {
                _rows.add(_Row());
                onChanged();
              },
              child: const Text('Lägg till rad')),
        ),
        const Divider(),
        field(_bankgiro, 'Ditt bankgiro'),
        field(_vatNumber, 'Ditt momsregistreringsnummer'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Godkänd för F-skatt'),
          value: _fskatt,
          onChanged: (v) {
            _fskatt = v;
            onChanged();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('OCR-nummer'),
          subtitle: const Text('Slå på om din bank tar emot betalningar med OCR'),
          value: _ocr,
          onChanged: (v) {
            _ocr = v;
            _payRef.clear();
            onChanged();
          },
        ),
        field(_payRef, _ocr ? 'OCR-nummer' : 'Meddelande vid betalning',
            type: _ocr ? TextInputType.number : null, hint: _ocr ? ocrReference(number) : number),
        Text('Lämna tomt för att använda det förifyllda.', style: Theme.of(context).textTheme.bodySmall),
      ],
    ]);
  }

  /// Placed last on the page, so Betald is set before the paper goes out.
  Widget buttons(ValueChanged<PayslipPaper> onPaper) => Row(children: [
        for (final (way, icon, label) in const [
          (PayslipPaper.print, AppIcons.print, 'Skriv ut'),
          (PayslipPaper.pdf, AppIcons.save, 'PDF'),
          (PayslipPaper.mail, AppIcons.mail, 'Mejla'),
        ]) ...[
          if (way != PayslipPaper.print) const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                icon: Icon(icon),
                label: Text(label, maxLines: 1),
                onPressed: () => onPaper(way)),
          ),
        ],
      ]);

  void dispose() {
    for (final c in [_address, _reference, _delivered, _customerVat, _bankgiro, _vatNumber, _payRef]) {
      c.dispose();
    }
    for (final r in _rows) {
      r.text.dispose();
      r.qty.dispose();
      r.price.dispose();
    }
  }
}

/// Prints the invoice, saves it as a PDF file or mails it.
Future<void> outputSalesInvoice(BuildContext context, InvoicePaper p, PayslipPaper way,
    {required BusinessProfile company}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final kind = p.paidDate.isEmpty ? 'faktura' : 'kvitto';
    final name = '${kind}_${p.number.replaceAll(RegExp(r'[^\w-]'), '_')}.pdf';
    if (way == PayslipPaper.print) {
      await Printing.layoutPdf(format: PdfPageFormat.a4, name: name, onLayout: (_) => salesInvoicePdf(p, company));
      return;
    }
    final bytes = await salesInvoicePdf(p, company);
    if (way == PayslipPaper.mail) {
      final file = File('${(await getTemporaryDirectory()).path}/$name');
      await file.writeAsBytes(bytes);
      final subject = '${kind == 'kvitto' ? 'Kvitto' : 'Faktura'} ${p.number} från ${company.name}';
      final body = kind == 'kvitto'
          ? 'Hej,\n\nHär kommer kvitto ${p.number}. Tack för din betalning.\n\n${company.name}'
          : 'Hej,\n\nHär kommer faktura ${p.number}. Sista betalningsdag är ${p.due}.\n\n${company.name}';
      try {
        await FlutterEmailSender.send(Email(subject: subject, body: body, attachmentPaths: [file.path]));
      } catch (_) {
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: subject, text: body));
      }
      return;
    }
    final uri = await FilePicker.saveFile(dialogTitle: 'Spara faktura', fileName: name, bytes: bytes);
    if (uri != null) messenger.showSnackBar(const SnackBar(content: Text('PDF-filen har sparats.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Fakturan kunde inte skapas: $e')));
  }
}
