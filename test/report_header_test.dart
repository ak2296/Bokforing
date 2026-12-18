import 'package:bokforing/export/pdf_footer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  test('a printed title is split into name and period', () {
    expect(splitReportTitle('Momsunderlag December 2026'), ('Momsunderlag', 'December 2026'));
    expect(splitReportTitle('Periodrapport Kvartal 4, okt–dec 2026'), ('Periodrapport', 'Kvartal 4, okt–dec 2026'));
    expect(splitReportTitle('Balansräkning 2026-12-31 (utkast)'), ('Balansräkning', '2026-12-31 (utkast)'));
    expect(splitReportTitle('Lånplan (utkast)'), ('Lånplan (utkast)', ''));
  });

  test('words print to the left, numbers to the right', () {
    final a = columnAlignments(3, [
      ['A1', 'Kassa', '1 250,50'],
      ['A2', 'Moms 12 %', '-3,00'],
    ]);
    expect([a[0], a[1], a[2]], [pw.Alignment.centerLeft, pw.Alignment.centerLeft, pw.Alignment.centerRight]);
  });
}
