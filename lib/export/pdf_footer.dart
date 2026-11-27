import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/dates.dart';

/// The app's logo for the footer. Null when the asset cannot be read (plain
/// Dart tests), and the footer then has the text only.
Future<pw.ImageProvider?> loadQueeMark() async {
  try {
    final data = await rootBundle.load('assets/quee_mark.png');
    return pw.MemoryImage(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } catch (_) {
    return null;
  }
}

/// The foot of every report page. [marked] adds the Quee logo and name; it is
/// left off sensitive papers and those that can go to an authority.
pw.Widget reportFooter(pw.Context context, DateTime created, {required bool marked, pw.ImageProvider? logo}) {
  const style = pw.TextStyle(fontSize: 7, color: PdfColors.grey700);
  final date = 'Skapad ${SwedishDates.iso(created)}';
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      if (!marked)
        pw.Text('$date.', style: style)
      else
        pw.Row(children: [
          if (logo != null) ...[
            pw.ClipRRect(horizontalRadius: 2.5, verticalRadius: 2.5, child: pw.Image(logo, width: 11, height: 11)),
            pw.SizedBox(width: 4),
          ],
          pw.RichText(
            text: pw.TextSpan(style: style, children: [
              pw.TextSpan(text: '$date med '),
              pw.TextSpan(text: 'Quee', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              const pw.TextSpan(text: ', bokföringsappen.'),
            ]),
          ),
        ]),
      pw.Text('Sida ${context.pageNumber} av ${context.pagesCount}', style: style),
    ],
  );
}
