import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/pay_method.dart';
import 'pdf_footer.dart';

const _accent = PdfColor.fromInt(0xFF0B6B4E);
const _orange = PdfColor.fromInt(0xFFE2600D);
const _tint = PdfColor.fromInt(0xFFF1F7F4);
const _rule = PdfColors.grey300;
const _small = pw.TextStyle(fontSize: 9, color: PdfColors.grey700);

/// The lönebesked the employer hands to the employee, one A4 page.
Future<Uint8List> payslipPdf(Payslip p, BusinessProfile company,
    {List<Payslip> earlier = const [], DateTime? createdAt}) async {
  // The year so far, this payslip included: the same person by personnummer, else by name.
  bool same(Payslip e) => p.personnummer.isNotEmpty
      ? e.personnummer == p.personnummer
      : e.employeeName.toLowerCase() == p.employeeName.toLowerCase();
  final year = [
    for (final e in earlier)
      if ((e.id == null || e.id != p.id) && same(e) && e.payoutDate.compareTo(p.payoutDate) <= 0) e,
    p,
  ];
  final number = p.details['anstnr'];
  final address = p.details['adress'];
  final rate = p.details['skattesats'];
  final paid = Money.sum([for (final part in p.parts) part.method == PayMethod.cash ? part.amount.roundedToKr() : part.amount]);
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);

  pw.Widget fact(String label, String value) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(label, style: _small),
        pw.SizedBox(height: 2),
        pw.Text(value.isEmpty ? '-' : value, style: bold),
      ]);
  pw.Widget head(String title, {String note = ''}) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(title.toUpperCase(), style: pw.TextStyle(fontSize: 9, color: _accent, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
          pw.Text(note, style: _small),
        ]),
      );
  pw.Widget line(String label, Money amount) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.5))),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(label),
          pw.Text(amount.format(), style: bold),
        ]),
      );
  // The optional blocks: shown only when something in them was typed.
  final blocks = [
    for (final group in const [
      ('Arbetstid i perioden', 'Timmar', ['arbetad', 'overtid', 'franvaro', 'flextid']),
      ('Semesterdagar', 'Dagar', ['sembetalda', 'semobetalda', 'semsparade']),
    ])
      if (group.$3.any(p.details.containsKey))
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          head(group.$1, note: group.$2),
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            for (final k in group.$3)
              pw.Expanded(child: fact(Payslip.detailLabels[k]!.split(' (').first.replaceAll(' semesterdagar', ''), p.details[k] ?? '')),
          ]),
        ]),
  ];
  final employee = [
    fact('Anställd', p.employeeName),
    fact('Personnummer', p.personnummer),
    fact('Utbetalningsdag', p.payoutDate),
  ];

  final doc = pw.Document(title: 'Lönespecifikation ${p.employeeName}', author: company.name);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(48),
    build: (context) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(children: [
        pw.Expanded(flex: 9, child: pw.Container(height: 3, color: _accent)),
        pw.Expanded(child: pw.Container(height: 3, color: _orange)),
      ]),
      pw.SizedBox(height: 24),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Lönespecifikation', style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)),
            if (p.periodFrom != null && p.periodTo != null) ...[
              pw.SizedBox(height: 6),
              pw.Text('Löneperiod  ${p.periodFrom} - ${p.periodTo}', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
            ],
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(company.name, style: bold),
          for (final t in [
            if (company.orgNumber.isNotEmpty) 'Org.nr ${company.orgNumber}',
            company.address,
            '${company.postCode} ${company.city}'.trim(),
          ])
            if (t.isNotEmpty) pw.Text(t, style: _small),
        ]),
      ]),
      pw.SizedBox(height: 16),
      pw.Divider(height: 1, thickness: 0.5, color: _rule),
      pw.SizedBox(height: 20),
      head('Anställningsuppgifter'),
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(color: _tint, border: pw.Border.all(color: _rule, width: 0.7)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Row(children: [for (final f in employee) pw.Expanded(child: f)]),
          if (number != null || address != null) ...[
            pw.SizedBox(height: 10),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(child: number == null ? pw.SizedBox() : fact('Anställningsnummer', number)),
              pw.Expanded(flex: 2, child: address == null ? pw.SizedBox() : fact('Adress', address)),
            ]),
          ],
        ]),
      ),
      pw.SizedBox(height: 22),
      head('Lön och utbetalning'),
      pw.Divider(height: 1, thickness: 0.5, color: _rule),
      line('Bruttolön', p.shownGross),
      line(rate == null ? 'Preliminär skatt' : 'Preliminär skatt ($rate %)', Money(-p.tax.ore)),
      pw.SizedBox(height: 10),
      // A border, not a solid fill, so it also reads in black and white.
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: pw.BoxDecoration(color: _tint, border: pw.Border.all(color: _accent, width: 1.5)),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Att utbetala', style: pw.TextStyle(fontSize: 13, color: _accent, fontWeight: pw.FontWeight.bold)),
          pw.Text(paid.format(), style: pw.TextStyle(fontSize: 26, color: _accent, fontWeight: pw.FontWeight.bold)),
        ]),
      ),
      pw.SizedBox(height: 4),
      for (final part in p.parts)
        line('Utbetalas ${part.method == PayMethod.cash ? 'kontant' : 'till konto'}',
            part.method == PayMethod.cash ? part.amount.roundedToKr() : part.amount),
      pw.SizedBox(height: 22),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          flex: 2,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            head('Arbetsgivaravgift'),
            pw.Text('Betalas av arbetsgivaren utöver lönen.', style: _small),
            pw.SizedBox(height: 8),
            pw.Text(p.employerFee.format(), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          ]),
        ),
        pw.SizedBox(width: 24),
        pw.Expanded(
          flex: 3,
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            head('Hittills i år', note: p.payoutDate.substring(0, 4)),
            line('Ackumulerad bruttolön', Money.sum([for (final e in year) e.shownGross])),
            line('Ackumulerad preliminär skatt', Money.sum([for (final e in year) e.tax])),
            line('Ackumulerad arbetsgivaravgift', Money.sum([for (final e in year) e.employerFee])),
          ]),
        ),
      ]),
      if (blocks.isNotEmpty) ...[
        pw.SizedBox(height: 22),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: blocks.first),
          pw.SizedBox(width: 24),
          pw.Expanded(child: blocks.length > 1 ? blocks.last : pw.SizedBox()),
        ]),
      ],
      pw.Spacer(),
      reportFooter(context, createdAt ?? DateTime.now(), marked: false),
    ]),
  ));
  return doc.save();
}
