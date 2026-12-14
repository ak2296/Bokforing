import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Drycka', vat: VatRate.twelve),
  Category(id: 2, name: 'Mat', vat: VatRate.twelve),
  Category(id: 3, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Mat avhämtning', vat: VatRate.six),
  Category(id: 7, name: 'Drycka avhämtning', vat: VatRate.six),
];

/// Made-up figures. In the moms rows of the "Bokföringsunderlag" the Tobak row lost its
/// amount, so Tobak's moms sits on the Mat avhämtning line and Mat's own moms is a line of
/// its own below. Truth: Drycka 120, Mat 1 120, Öl 500, Tobak 1 000, Mat avhämtning 212,
/// Drycka avhämtning 106; total 3 058.
const _paper = '''
Exempelkrogen
Z-RAPPORT
2026-12-01 11:00:00
2026-12-01 22:00:00
Periodens försäljning   3 058,00
Försäljningskvitton (30)   3 058,00
Bokföringsunderlag
129998 Avräkningskonto Kort   2 958,00
129999 Avräkningskonto Kontanter   100,00
150001 Försäljning Drycka   -107,14
150002 Försäljning Mat   -1 000,00
150004 Försäljning Öl   -400,00
150008 Försäljning Tobak   -800,00
150009 Försäljning Mat avhämtning   -200,00
150010 Försäljning Drycka avhämtning   -100,00
170001 Moms Drycka   -12,86
170002 Moms Mat   -120,00
170004 Moms Öl   -100,00
170008 Moms Tobak
170009 Moms Mat avhämtning   -200,00
-12,00
170010 Moms Drycka avhämtning   -6,00
''';

void main() {
  _rememberedRule();
  test('a moms amount one line down does not take the category name with it', () {
    final d = const ZReportParser(_cats).parse(OcrResult.fromPlainText(_paper));
    const truth = {1: 12000, 2: 112000, 3: 50000, 5: 100000, 6: 21200, 7: 10600};
    expect(d.total.value, const Money(305800));
    expect({for (final l in d.lines) l.categoryId ?? l.suggestedCategoryId: l.amount.ore}, truth);
  });
}

void _rememberedRule() {
  test('a row a saved rule moved to another category keeps the paper\'s word', () {
    const cats = [
      Category(id: 2, name: 'Mat', vat: VatRate.twelve),
      Category(id: 3, name: 'Öl', vat: VatRate.twentyFive),
      Category(id: 4, name: 'Konfektyr', vat: VatRate.twelve),
      Category(id: 5, name: 'Tobak', vat: VatRate.twentyFive),
      Category(id: 6, name: 'Mat avhämtning', vat: VatRate.six),
      Category(id: 7, name: 'Drycka avhämtning', vat: VatRate.six),
    ];
    final d = const ZReportParser(cats, aliases: {'drycka': 4}).parse(OcrResult.fromPlainText(_paper));
    final row = d.lines.singleWhere((l) => l.categoryId == 4);
    expect(row.label, 'Drycka');
  });
}
