import 'package:bokforing/domain/classifier.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/payslip_parser.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up payslips with the words different payroll programs and templates use.
// Every one is 18 500 gross, 4 100 tax, 14 400 paid out on 2026-10-27.
const layouts = {
  'plain template': '''
Lönespecifikation
Namn: Anna Exempel
Lönemånad: Oktober 2026
Utbetalningsdatum: 2026-10-27
Grundlön (brutto):   18 500 SEK
Preliminär A-skatt:   -4 100 SEK
NETTOLÖN ATT UTBETALA:   14 400 SEK
''',
  'employer of record': '''
Lönespecifikation
Utbetalningsdag   2026-10-27
Löneperiod   2026-10-01 - 2026-10-31
100 Fast lön   18 500,00
901 Preliminärskatt   -4 100,00
Bruttolön   Förmån   Skatteavdrag   Nettolön
18 500,00   0,00   4 100,00   14 400,00
Arbetsgivaravgift
5 813,00
''',
  'att utbetala': '''
LÖNESPECIFIKATION
Utbetalningsdag
2026-10-27
Löneart   Benämning   Antal   Belopp
110   Månadslön   1   18 500,00
Skatt   -4 100,00
Att utbetala   14 400,00
Sociala avgifter   5 813,00
''',
  'utbetalas': '''
Lönebesked
Utbetalas   2026-10-27
Avser period   2026-10-01 - 2026-10-31
Timlön   100 tim   185,00   18 500,00
Källskatt   4 100,00
Utbetalt belopp   14 400,00
''',
  'summary boxes': '''
Lönespecifikation
Utbet.datum 2026-10-27
Lön före skatt   Skatt   Att utbetala
18 500,00   4 100,00   14 400,00
Arbetsgivaravgifter 31,42 %   5 813,00
''',
  'columns with A-skatt': '''
Lönebesked
Utbetalningsdatum   2026-10-27
Summa bruttolön   A-skatt   Utbetalas
18 500,00   4 100,00   14 400,00
''',
};

void main() {
  for (final e in layouts.entries) {
    test(e.key, () {
      expect(const DocumentClassifier().classify(e.value).type, DocumentType.payslip, reason: 'type');
      final d = const PayslipParser().parse(OcrResult.fromPlainText(e.value));
      expect(
          [d.gross.value, d.tax.value?.abs(), d.net.value, d.payoutDate.value],
          [const Money(1850000), const Money(410000), const Money(1440000), '2026-10-27']);
      if (e.value.contains('Namn:')) expect(d.employeeName.value, 'Anna Exempel');
    });
  }
}
