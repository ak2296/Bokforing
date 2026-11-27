import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _cats = [
  Category(id: 1, name: 'Mat', vat: VatRate.twelve),
  Category(id: 2, name: 'Tobak', vat: VatRate.twentyFive),
  Category(id: 3, name: 'Öl', vat: VatRate.twentyFive),
  Category(id: 4, name: 'Vin', vat: VatRate.twentyFive),
  Category(id: 5, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 6, name: 'Cider', vat: VatRate.twentyFive),
  Category(id: 7, name: 'Konfektyr', vat: VatRate.twelve),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

/// A second scan of the same paper (shop details left out). The two photos did not
/// overlap: the rows for takeaway drinks, food and takeaway food are on neither.
const _report = '''
Z-RAPPORT
2026-11-26 11:19:06
iill   2026-11-26 22: 08:44
GCierellt
D ichS (0)   0.00
Kuntante:
Iyacnde vaxelhassa   500 00
Beialnang   269,00
Givee vakcl   166 00
lyacidu vånulkass   603,00
betelmetoder
Huntlr (2)   203,00
Kurl (?1)   7 906.00
Per lodtens Iosjg CaKI returer
Jànstr (0)   0,G0
Vai ur (132)   8 169.00
Rabalier (0)   0.00
Shuldc (0)
For säl jing ptr varugr upp exhl retUr cr
Drycha   137,00
sprit   333,00
Totak
703.00
vin   176,00
3 593,00
Forsaljng per momsgrupp exki returer
Mcts   140,57
Neile 6.00 %   2 342,43
Mums 12,00 %   94.18
Nello 12.00 %   784.82
Mums   25.00   961.40
Nelle 25.00   3 845,60
Moms   1 196.15
Nellu   6 972,85
Kvition
Försilyningskviiton (74)   & 169,G6
Rlrkvilion (o)   Ú, 00
Övningskvitton (0)   0.00
kviliukopio (2)   378.00
Faklurauiderly i0)   6.00
Kieuitunterrl ag (0)   0,00
Graid totdl
Forsäljning (15 641)   1 895 979.20
Relure (11)   4 632,G0
Nelle (15 652)   1 891 147,20
Bok Löringsunderlay
129998 Avrakningskonlu Kur1   8 O66,00
129999 Avräkningskonto Kuntante   103.00
150001 Forsäl jning Drycha   122,32
150002 Försäljs:irg Mut   662,50
150004 Fürsäl joing öl   -2 874,40
150005 Försäljning 5p:ll   -266.4C
156007 Försäljring vin   142,40
150908 Försä! jing Tobak   562 40
150009 Försäljoing Mal avhaLni   -2 088.66
150010 Fürsül jning D'ycha dvham   - 253,77
170001 Mums Diycha   -14,68
170002 Mums Mal   -79,50
170004 Mums öl   -718,60
170005 Motis sprit   -66,60
170007 Mums vin   -35,60
170008 Mutns Tubuk   -140,60
179009 Moms Mal uvhanLnlng   125,34
170010 Mums Drycha avhamtnng   -15,23
Rapport 21-207
Tid   2026-11-26 22:08:44
''';

ZReportDraft read(String text) =>
    ZReportParser(_cats, today: DateTime(2026, 11, 28), zHistory: const ['Z1-207']).parse(OcrResult.fromPlainText(text));

void main() {
  test('a garbled "8 169,G6" never gives a total of 6, and nothing negative is worked out', () {
    final d = read(_report);
    expect(d.total.value, Money.kr(8169));
    expect(d.cash.card.value, Money.kr(8066));
    expect(d.cash.cash.value, Money.kr(103));
  });

  test('rows the two photos missed come from the account list, marked, and the rows make the total', () {
    final d = read(_report);
    expect(d.lines.map((l) => l.amount), unorderedEquals([for (final kr in [137, 333, 703, 178, 3593, 742, 2214, 269]) Money.kr(kr)]));
    final added = d.lines.where((l) => l.warning?.startsWith(ZReportParser.missingRow) ?? false);
    expect(added.map((l) => l.amount), unorderedEquals([Money.kr(742), Money.kr(2214), Money.kr(269)]));
    expect(d.notes.join(' '), contains('överlappa'));
  });

  test('rows are not added when everything would then not make up the total', () {
    // Settled cash read 100 kr too high: the day's sales are then 8 269, which no rows make up.
    final d = read(_report.replaceAll('Kuntante   103.00', 'Kuntante   203.00'));
    expect(d.lines.where((l) => l.warning?.startsWith(ZReportParser.missingRow) ?? false), isEmpty);
  });

  test('without any settled figures a card or cash figure is never below zero', () {
    final d = read(_report.replaceAll(RegExp(r'1299\d\d .*\n'), ''));
    expect(d.cash.card.value?.isNegative ?? false, isFalse);
    expect(d.cash.cash.value?.isNegative ?? false, isFalse);
  });

  test('a reading that lost rows is never preferred over a fuller one', () {
    // The same paper without its account list, once with all rows read and once with two lost.
    final base = _report.replaceAll(RegExp(r'1[57]\d{4} .*\n'), '').replaceAll('sprit   333,00', 'sprit   333,00\nMat   742,00');
    final fuller = read(base);
    final lost = read(base.replaceAll('sprit   333,00\n', '').replaceAll('Mat   742,00\n', ''));
    expect(ZReportParser.weaknessOf(fuller), lessThan(ZReportParser.weaknessOf(lost)));
  });
}
