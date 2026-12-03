part of '../z_report_parser.dart';

extension _ZNumber on ZReportParser {
  Extracted<String> _zNumber(List<TextRow> rows, List<String> norm) {
    final re = RegExp(
        r'(?:z[-\s]?(?:nr|nummer|rapport\s*(?:nr|nummer)?)|rapport\s*nr|rapportnummer|löpnummer|l[øo]penummer|sequence\s*number|report\s*number)\s*[:.#]?\s*(\d{1,8})',
        caseSensitive: false);
    for (var i = 0; i < rows.length; i++) {
      final m = re.firstMatch(rows[i].text);
      // "Z-RAPPORT 2026-11 -17 11:16": a date, not the report number.
      if (m != null && RegExp(r'^\s*[-./]\s*\d{1,2}\s*[-./]').hasMatch(rows[i].text.substring(m.end))) continue;
      // "Z-RAPPORT 2026-1í-28": a year with a misread date after it.
      if (m != null && RegExp(r'^(19|20)\d\d$').hasMatch(m.group(1)!) && RegExp(r'^\s*[-./\s]\s*\d').hasMatch(rows[i].text.substring(m.end))) continue;
      if (m != null) return Extracted(m.group(1)!, Confidence.medium, source: rows[i].text);
    }
    // "Rapport 21-207" on a row of its own.
    final own = RegExp(r'^\s*rappor[tl1i]\s+([z]?\d[\dlI]{0,3}-\d{1,6})\s*$', caseSensitive: false);
    for (final r in rows) {
      final m = own.firstMatch(r.text);
      if (m == null) continue;
      // Kept as read: a "Z" read as a 2 cannot be told from a real 2.
      return Extracted(m.group(1)!, Confidence.medium, source: r.text);
    }
    // "Underlag: Z1-180"
    final underlag = RegExp(r'underlag\s*[:.]?\s*([a-z]{0,2}\d[\w-]*)', caseSensitive: false);
    for (final r in rows) {
      final m = underlag.firstMatch(r.text);
      if (m != null) return Extracted(m.group(1)!, Confidence.high, source: r.text);
    }
    return const Extracted.none();
  }
}
