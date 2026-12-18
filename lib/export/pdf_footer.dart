import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/dates.dart';
import '../domain/models.dart';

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

/// Where the period starts in a title like "Momsunderlag December 2026".
final _periodStart = RegExp(
    r'\s+((Januari|Februari|Mars|April|Maj|Juni|Juli|Augusti|September|Oktober|November|December|Kvartal|Halvår|Året|Räkenskapsåret)\b.*|\d{4}.*)$');

/// "Momsunderlag December 2026" as ('Momsunderlag', 'December 2026').
(String, String) splitReportTitle(String title) {
  final m = _periodStart.firstMatch(title);
  return m == null ? (title, '') : (title.substring(0, m.start), m.group(1)!);
}

/// One colour per family of reports: moms and Skatteverket, the ledger, the
/// checks, and green for the rest.
PdfColor reportAccent(String title) {
  bool starts(List<String> names) => names.any(title.startsWith);
  if (starts(['Momsunderlag', 'Arbetsgivarunderlag', 'Betalningar till Skatteverket'])) return const PdfColor.fromInt(0xFF5B3FC4);
  if (starts(['Verifikationslista', 'Huvudbok', 'Saldobalans', 'Resultaträkning'])) return const PdfColor.fromInt(0xFF8A2D66);
  if (starts(['Kontroll', 'Att känna till'])) return const PdfColor.fromInt(0xFF8A5A00);
  return const PdfColor.fromInt(0xFF0B6B4E);
}

/// The head of every report page: what it is on the left, whose on the right.
pw.Widget reportHeader(BusinessProfile profile, String title) {
  final (name, period) = splitReportTitle(title);
  final accent = reportAccent(title);
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 10),
    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
      pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Container(width: 24, height: 3, color: accent),
          pw.SizedBox(height: 5),
          pw.Text(name, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          if (period.isNotEmpty) pw.Text(period, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent)),
        ]),
      ),
      pw.SizedBox(width: 12),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text(profile.name.toUpperCase(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        if (profile.orgNumber.isNotEmpty) pw.Text('Org.nr ${profile.orgNumber}', style: const pw.TextStyle(fontSize: 9)),
      ]),
    ]),
  );
}

final _number = RegExp(r'^[-+−]?[0-9][0-9 \u00a0]*([,.][0-9]+)?( ?(kr|%))?$');

/// Numbers to the right, words to the left; a column is numeric when every
/// filled cell in it is.
Map<int, pw.Alignment> columnAlignments(int columns, List<List<String>> data) => {
      for (var i = 0; i < columns; i++)
        i: () {
          final cells = [for (final row in data) if (i < row.length && row[i].trim().isNotEmpty && row[i] != '–') row[i].trim()];
          return i > 0 && cells.every(_number.hasMatch) ? pw.Alignment.centerRight : pw.Alignment.centerLeft;
        }(),
    };
