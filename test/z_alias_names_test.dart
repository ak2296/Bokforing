import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Konfektyr', vat: VatRate.twelve),
  Category(id: 3, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Kaffe', vat: VatRate.twelve),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

void main() {
  test('a name read badly is matched against the names in the owner\'s rules, not only the categories', () {
    // "Drychu" is the paper's Drycka, which the owner counts as Konfektyr.
    const text = '''
Exempelkrogen
Z-RAPPORT
2026-12-01 22:00
Försäljning per varugrupp
Drychu   120,00
Mat   1 143,00
Tobak   849,00
Total försäljning   2 112,00
''';
    final d = const ZReportParser(_cats, aliases: {'drycka': 2}).parse(OcrResult.fromPlainText(text));
    expect(d.total.value, const Money(211200));
    final l = d.lines.singleWhere((l) => l.amount == const Money(12000));
    expect(l.categoryId ?? l.suggestedCategoryId, 2);
    expect(l.warning, contains('Konfektyr'));
  });
}
