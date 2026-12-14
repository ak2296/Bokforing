import 'text_patterns.dart';
import 'z_report_parser.dart';

/// The owner's field (Fält på Z-rapport) a read row stands for: the closest name among
/// the fields counted the same way, at most about one letter off ("Drycku" is "Drycka").
/// The row is then shown by the field's name, not by how it was read.
String? zFieldName(String read, int? categoryId, List<({String name, int? categoryId})> fields) {
  if (categoryId == null) return null;
  final n = ZReportParser.normalizeLabel(read);
  String? best;
  var score = 0.8;
  for (final f in fields) {
    if (f.categoryId != categoryId) continue;
    final s = TextPatterns.similarity(n, ZReportParser.normalizeLabel(f.name));
    if (s >= score) {
      score = s;
      best = f.name;
    }
  }
  return best;
}
