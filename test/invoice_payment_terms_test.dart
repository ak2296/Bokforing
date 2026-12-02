import 'package:bokforing/domain/invoice_parser.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/text_patterns.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDraft _read(String t) => const InvoiceParser().parse(OcrResult.fromPlainText(t));

const _head = '''
Exempel Grossist AB
Faktura
Fakturanummer 1001
Fakturadatum 2026-11-20
''';

void main() {
  test('payment terms with no due date give the invoice date plus the days, to check', () {
    for (final terms in [
      'Betalningsvillkor: 30 dagar netto',
      'Villkor 30 dgr netto',
      'Netto 30 dagar',
      'Betalas inom 30 dagar',
    ]) {
      final d = _read('$_head$terms\nAtt betala SEK 1 734,00\n');
      expect(d.dueDate.value, '2026-12-20', reason: terms);
      expect(d.dueDate.confidence, Confidence.medium, reason: terms);
    }
  });

  test('a printed due date wins over the terms', () {
    final d = _read('${_head}Förfallodatum 2026-12-10\nBetalningsvillkor 30 dagar netto\nAtt betala 100,00\n');
    expect(d.dueDate.value, '2026-12-10');
  });

  test('days to make a complaint are not payment terms', () {
    final d = _read('''$_head
Eventuella anmärkningar på fakturan skall
göras 8 dagar efter fakturadatum.   Att betala SEK   1 734,00
Reklamation inom 8 dagar
''');
    expect(d.dueDate.hasValue, isFalse);
  });
}
