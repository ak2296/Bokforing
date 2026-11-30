import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

ZReportDraft _read(String rows, {Map<String, int> aliases = const {}}) => ZReportParser(_cats, aliases: aliases)
    .parse(OcrResult.fromPlainText('Z-RAPPORT\nDatum 2026-11-27\nFörsäljning per varugrupp\n$rows\nTotalt 1 000,00'));

int? _cat(ZReportDraft d, String label) => d.lines.where((l) => l.label == label).firstOrNull?.categoryId;

void main() {
  test('a name read without its dots counts as that name', () {
    final d = _read('Avhamtning   125,00\nMat   875,00');
    expect(_cat(d, 'Avhamtning'), 8);
  });

  test('an own rule read without its dots counts as that rule', () {
    final d = _read('Mat avhamtning   125,00\nMat   875,00', aliases: {'Mat avhämtning': 1});
    expect(_cat(d, 'Mat avhamtning'), 1);
  });

  test('when the dots could mean two names, the owner decides', () {
    const cats = [
      Category(id: 1, name: 'Mat', vat: VatRate.twelve),
      Category(id: 3, name: 'Kål', vat: VatRate.twelve),
      Category(id: 4, name: 'Käl', vat: VatRate.twelve),
    ];
    final d = const ZReportParser(cats)
        .parse(OcrResult.fromPlainText('Z-RAPPORT\nDatum 2026-11-27\nKal   125,00\nMat   875,00\nTotalt 1 000,00'));
    expect(_cat(d, 'Kal'), isNull);
  });
}
