part of '../invoice_parser.dart';

extension _PaymentDetails on InvoiceParser {
  /// The date beside a BETALD stamp, which OCR often splits ("2026 -10/3 0").
  String? _stampDate(List<TextRow> rows) {
    for (var i = 0; i < rows.length; i++) {
      if (!PaymentDetector.isStampRow(TextPatterns.normalize(rows[i].text))) continue;
      for (final j in [i + 1, i - 1, i + 2, i]) {
        if (j < 0 || j >= rows.length) continue;
        final found = TextPatterns.dates(rows[j].text.replaceAll(' ', '').replaceAll('/', '-'));
        if (found.isNotEmpty) return found.first;
      }
    }
    return null;
  }

  /// Bankgiro "123-4567"/"1234-5678", plusgiro "12 34 56-7"; label required.
  /// The number follows the label on its row, or is on one of the two rows
  /// below a label that stands alone ("Till bankgironr").
  Extracted<String> _giro(List<TextRow> rows, (RegExp, RegExp) re) {
    final (label, number) = re;
    for (var i = 0; i < rows.length; i++) {
      final l = label.allMatches(rows[i].text).lastOrNull;
      if (l == null) continue;
      final m = number.firstMatch(rows[i].text.substring(l.end));
      if (m != null) return Extracted(m[0]!.replaceAll(' ', ''), Confidence.medium, source: rows[i].text);
      if (number.hasMatch(rows[i].text)) continue;
      for (var j = i + 1; j <= i + 2 && j < rows.length; j++) {
        if (label.hasMatch(rows[j].text)) break;
        final below = number.firstMatch(rows[j].text);
        if (below != null) {
          return Extracted(below[0]!.replaceAll(' ', ''), Confidence.low, source: '${rows[i].text} / ${rows[j].text}');
        }
      }
    }
    return const Extracted.none();
  }
}
