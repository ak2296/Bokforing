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
  Category(id: 4, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Mat avhämtning', vat: VatRate.six),
  Category(id: 7, name: 'Drycka avhämtning', vat: VatRate.six),
];

/// A thermal Z-report taken in parts (shop details changed). In the "Bokföringsunderlag"
/// the first sales row lost its amount, so the next names were read beside the amount of
/// the row above them: "Mat" with Drycka's 107,16, "ol" with Mat's 1 020,53. The moms rows
/// were read right. Truth: Drycka 120, Mat 1 143, Öl 3 410, Sprit 566, Tobak 849,
/// Mat avhämtning 1 240, Drycka avhämtning 427; total 7 755.
const _shifted = '''
Exempelkrogen
Z-RAPPORT
2026-12-01 11:16:26
2026-12-01 22:00:28
Geierellt
Furlulis teSalIG   7 755,00
Fersaljingskviiiun (721   7 755,00
Bon iorng»underlay
129998 AvraknaIyskorto hurt   6 548,00
129999 AvraknsIgshonto Kuntante
1 207,00
150001 Forsuljning D ycha
150002 Forsal jnig Mat   107,16
150004 Forsjnng ol   1 020,53
150005 forsaljniig spr   2 728,00
150005 Fosäl jping sprit   452.80
150008 Forsaljning Tobak   679,20
150009 För saljng Mat avhaLnL   1 169,80
150010 Fersalnng Drycka avham   -402,83
170001 Mums Dycha   12,84
170002 Moms Mat   -122,47
170004 Moms öl   682.00
70005 Mums sstil   -113,20
170008 Mums Tobak   -169,80
1?0009 Moms Mal avhamínng   -70.20
170010 Moms Dychu aviamieing   -24,17
''';

void main() {
  test('a sales row read beside the amount of the row above is put back by its moms row', () {
    final d = const ZReportParser(_cats).parse(OcrResult.fromPlainText(_shifted));
    const truth = {1: 12000, 2: 114300, 3: 341000, 4: 56600, 5: 84900, 6: 124000, 7: 42700};
    expect(d.total.value, const Money(775500));
    expect(Money.sum([for (final l in d.lines) l.amount]), const Money(775500));
    for (final l in d.lines) {
      final id = l.categoryId ?? l.suggestedCategoryId;
      if (id != null) expect(l.amount.ore, truth[id], reason: '${l.label} ${l.amount}');
    }
    // The rows that were shifted now sit on the right category.
    expect(d.lines.where((l) => l.categoryId == 2).single.amount, const Money(114300));
    expect(d.lines.where((l) => l.categoryId == 3).single.amount, const Money(341000));
    // Names read badly fit one category each, and the moms on the paper proves the rate.
    for (final id in [1, 6, 7]) {
      expect(d.lines.singleWhere((l) => l.categoryId == id).warning, contains('Kontrollera'));
    }
  });
}
