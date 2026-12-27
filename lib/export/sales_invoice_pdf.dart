import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/vat.dart';

const _accent = PdfColor.fromInt(0xFF0B6B4E);
const _orange = PdfColor.fromInt(0xFFE2600D);
const _tint = PdfColor.fromInt(0xFFF1F7F4);
const _rule = PdfColors.grey300;
const _small = pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700);

/// One row of an invoice the owner writes. [price] is per unit, without moms.
class InvoiceRow {
  final String text;
  final double quantity;
  final Money price;
  final VatRate rate;
  const InvoiceRow(this.text, this.quantity, this.price, this.rate);

  Money get net => Money((price.ore * quantity).round());

  Map<String, Object> toJson() => {'text': text, 'qty': quantity, 'ore': price.ore, 'bp': rate.basisPoints};
  factory InvoiceRow.fromJson(Map j) => InvoiceRow(
      j['text'] as String, (j['qty'] as num).toDouble(), Money(j['ore'] as int), VatRate(j['bp'] as int));
}

/// An OCR reference from the invoice number: its digits, a length digit and a
/// mod 10 (Luhn) check digit, the form banks accept with an OCR agreement.
String ocrReference(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '';
  final body = '$digits${(digits.length + 2) % 10}';
  var sum = 0;
  for (var i = 0; i < body.length; i++) {
    var d = int.parse(body[body.length - 1 - i]) * (i.isEven ? 2 : 1);
    sum += d > 9 ? d - 9 : d;
  }
  return '$body${(10 - sum % 10) % 10}';
}

/// What is printed on the invoice besides the company's own details.
class InvoicePaper {
  final String number, date, due, delivered;
  final String customer, customerAddress, customerReference, customerVat;
  final String bankgiro, vatNumber;

  /// The day it was paid: the paper is then a kvitto. Empty for an invoice.
  final String paidDate;

  /// On a kvitto: how it was paid, one line per way.
  final String paidWith;

  /// What the customer writes on the payment when it is neither OCR nor the number.
  final String message;

  /// Printed instead of the invoice number when the company pays in with OCR.
  final String ocr;
  final bool fskatt;
  final List<InvoiceRow> rows;
  const InvoicePaper({
    required this.number,
    required this.date,
    required this.due,
    this.delivered = '',
    required this.customer,
    this.customerAddress = '',
    this.customerReference = '',
    this.customerVat = '',
    this.bankgiro = '',
    this.ocr = '',
    this.message = '',
    this.paidDate = '',
    this.paidWith = '',
    this.vatNumber = '',
    this.fskatt = true,
    required this.rows,
  });

  /// Kept with the sale, so the same invoice can be printed again.
  Map<String, Object> toJson() => {
        'number': number, 'date': date, 'due': due, 'delivered': delivered, 'customer': customer,
        'address': customerAddress, 'reference': customerReference, 'customerVat': customerVat,
        'bankgiro': bankgiro, 'vat': vatNumber, 'fskatt': fskatt, 'ocr': ocr, 'message': message,
        'rows': [for (final r in rows) r.toJson()],
      };
  factory InvoicePaper.fromJson(Map j) => InvoicePaper(
        number: j['number'] as String, date: j['date'] as String, due: j['due'] as String,
        delivered: j['delivered'] as String, customer: j['customer'] as String,
        customerAddress: j['address'] as String, customerReference: j['reference'] as String,
        customerVat: j['customerVat'] as String, bankgiro: j['bankgiro'] as String,
        vatNumber: j['vat'] as String, fskatt: j['fskatt'] as bool, ocr: j['ocr'] as String, message: j['message'] as String? ?? '',
        rows: [for (final r in j['rows'] as List) InvoiceRow.fromJson(r as Map)],
      );

  /// Net and moms per rate, highest rate first. Moms is counted on the sum of each rate.
  List<({VatRate rate, Money net, Money vat})> get perRate {
    final rates = {for (final r in rows) r.rate}.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final rate in rates)
        () {
          final net = Money.sum(rows.where((r) => r.rate == rate).map((r) => r.net));
          return (rate: rate, net: net, vat: VatCalculator.vatFromNet(net, rate));
        }(),
    ];
  }

  Money get total => Money.sum(perRate.map((r) => r.net + r.vat));
}

/// The customer invoice, A4. Carries what the moms law asks of a full invoice.
Future<Uint8List> salesInvoicePdf(InvoicePaper p, BusinessProfile company) async {
  final paid = p.paidDate.isNotEmpty;
  final kind = paid ? 'Kvitto' : 'Faktura';
  final doc = pw.Document(title: '$kind ${p.number}', author: company.name);
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
  String qty(double q) => q == q.roundToDouble() ? '${q.round()}' : q.toStringAsFixed(2).replaceAll('.', ',');

  pw.Widget fact(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Row(children: [pw.SizedBox(width: 92, child: pw.Text(label, style: _small)), pw.Text(value, style: bold)]),
      );
  pw.Widget sum(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text(label), pw.Text(value)]),
      );
  pw.Widget pay(String label, String value) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.white)),
          pw.SizedBox(height: 3),
          pw.Text(value, style: pw.TextStyle(fontSize: 13, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
        ]),
      );
  pw.Widget foot(String label, List<String> lines) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _accent)),
          for (final l in lines.where((l) => l.isNotEmpty)) pw.Text(l, style: _small),
        ]),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(48, 44, 48, 36),
    footer: (c) => pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Container(height: 1, color: _accent),
      pw.SizedBox(height: 8),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        foot('Adress', [company.name, company.address, company.postLine]),
        if (company.email.isNotEmpty) foot('Kontakt', [company.email]),
        foot('Företaget', [
          'Org.nr ${company.orgNumber}',
          if (p.vatNumber.isNotEmpty) 'Momsreg.nr ${p.vatNumber}',
          if (p.fskatt) 'Godkänd för F-skatt',
        ]),
        foot('Betalning', [if (p.bankgiro.isNotEmpty) 'Bankgiro ${p.bankgiro}']),
      ]),
    ]),
    build: (c) => [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Text(company.name, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _accent))),
        pw.Text(kind, style: pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold)),
      ]),
      pw.SizedBox(height: 4),
      pw.Container(width: 44, height: 3, color: _orange),
      pw.SizedBox(height: 22),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            fact('Fakturanummer', p.number),
            fact('Fakturadatum', p.date),
            paid ? fact('Betald', p.paidDate) : fact('Förfallodatum', p.due),
            if (p.delivered.isNotEmpty) fact('Leveransdatum', p.delivered),
            if (p.customerReference.isNotEmpty) fact('Er referens', p.customerReference),
          ]),
        ),
        pw.Container(
          width: 220,
          padding: const pw.EdgeInsets.all(12),
          decoration: const pw.BoxDecoration(color: _tint),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Till', style: _small),
            pw.SizedBox(height: 3),
            pw.Text(p.customer, style: bold),
            for (final l in p.customerAddress.split('\n').where((l) => l.isNotEmpty)) pw.Text(l),
            if (p.customerVat.isNotEmpty) pw.Text('Momsreg.nr ${p.customerVat}', style: _small),
          ]),
        ),
      ]),
      pw.SizedBox(height: 26),
      pw.TableHelper.fromTextArray(
        headers: ['Beskrivning', 'Antal', 'À-pris exkl. moms', 'Moms', 'Belopp exkl. moms'],
        data: [
          for (final r in p.rows) [r.text, qty(r.quantity), r.price.format(unit: false), r.rate.label, r.net.format(unit: false)],
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(4),
          1: pw.FlexColumnWidth(1),
          2: pw.FlexColumnWidth(2),
          3: pw.FlexColumnWidth(1),
          4: pw.FlexColumnWidth(2),
        },
        headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _accent),
        cellStyle: const pw.TextStyle(fontSize: 10),
        headerDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _accent, width: 1))),
        rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.5))),
        border: null,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 7),
        cellAlignment: pw.Alignment.centerRight,
        cellAlignments: {0: pw.Alignment.centerLeft},
        headerAlignment: pw.Alignment.centerRight,
        headerAlignments: {0: pw.Alignment.centerLeft},
      ),
      pw.SizedBox(height: 14),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
        pw.SizedBox(
          width: 240,
          child: pw.Column(children: [
            sum('Summa exkl. moms', Money.sum(p.perRate.map((r) => r.net)).format()),
            for (final r in p.perRate)
              sum('Moms ${r.rate.label} på ${r.net.format(unit: false)}', r.vat.format()),
          ]),
        ),
      ]),
      pw.SizedBox(height: 18),
      pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: const pw.BoxDecoration(color: _accent),
        child: pw.Row(children: paid ? [pay('Betalt', p.total.format()), pay('Betalningsdatum', p.paidDate), pay('Betalsätt', p.paidWith)] : [
          pay('Att betala', p.total.format()),
          pay('Senast', p.due),
          if (p.bankgiro.isNotEmpty) pay('Bankgiro', p.bankgiro),
          p.ocr.isEmpty ? pay('Ange vid betalning', p.message.isEmpty ? p.number : p.message) : pay('OCR-nummer', p.ocr),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.Text(paid ? 'Tack för din betalning.' : 'Dröjsmålsränta enligt räntelagen tas ut vid försenad betalning.', style: _small),
    ],
  ));
  return doc.save();
}
