import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/text_patterns.dart';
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
];

/// A thermal Z-report as a phone read it, with the reading mistakes it made (shop
/// details left out). The truth: sales 8 169, card 7 966 and cash 203 as paid, but
/// "Avräkningskonto" says card 8 066 and cash 103, because 100 kr was paid out.
const _report = '''
Z-RAPPORT
frár   2026-11-20 11:19:06
ill   2026-11-26 22:08:44
Gelerellt
Frlodcns for5aljnng   8 l69. Ü0
Perivuens försaljning exkl moms   6 972,&5
Önesutjianning   0,00
Dya nulur (8)   5 179,00
Kuntanler:
ycnde vaxclhassa   500.00
Butulig   2u9,00
Iu6 00
LlyacndL vWnclh   u03,00
belnetoder
203,00
Kort (7)   7 966.00
Perivdens Lorsaljng eaKI returer
Var (132)   8 169,00
Rabaliur (0)   0.00
For sal lng pti varuyr upp exhi relur er
Drychá   137.00
D: ycha dvlaniA0g   269.00
Mat   742.00
Mal avthäntning   2 214.CO
333.00
Tulak   703.00
176.00
3 593,0G
Forsal jning per momsyrupp exhi reiurer
6.00   140.57
Neilu 6.00   2 342,43
iutis 12,00 %   94.18
ietlu 12.00 %   784.82
Mues 25,00   961,40
clto 25.00   3 845,60
1 190,15
6 972,85
Kvitton
for sal )ngskvitun (741   8 169,00
Hulnkvilton (0)
0,00
Hvittukupir (2)   378.00
Grrand total
Forsaljnng (15 641|   1 895 979.20
Relur 11)   4 832,00
Nellu (15 652)   1 891 147,20
Boklöringsunderlay
129998 Avräkningshontu Kort   8 U66.00
129999 ÀVräkningskonto Kuntante   103.00
150001 Försäljning Drycha   122.32
150002 Försülj:ing Mut   602.50
150004 Fürsäl joing öl   2 874.40
150605 Försäljning spril   -266.40
150007 Fürsäljiing vin   142,40
150008 FörsäljLDg Tobah   562.40
150009 Försäljoing u avhàntni   2 088,00
150010. Försüljning Drychu avhaM   -253,77
170001 Muma Diycka   -14,68
170002 Mums Mut   -79,50
170004 Mums öl   -718,60
170005 Motms sp1|
170007 Mus vin   -35,60
170008 Mutms Tobuk   140,60
170009 Moins Mat avhamtning   125,34
170010 Mums Drychu avhäLing   15,23
Rapport 21-207
Tid   2026-11-26 22:08:44
''';

ZReportDraft _read(String text) => ZReportParser(_cats, today: DateTime(2026, 11, 27)).parse(OcrResult.fromPlainText(text));

void main() {
  test('Avräkningskonto wins over Betalmetoder, and the difference is said', () {
    final d = _read(_report);
    expect(d.cash.card.value, Money.kr(8066));
    expect(d.cash.cash.value, Money.kr(103));
    expect(d.total.value, Money.kr(8169));
    expect(d.notes.join(' '), contains('203'));
  });

  test('the VAT table is not read as sales rows, and nameless rows get no guess when there are several', () {
    final d = _read(_report);
    final labels = [for (final l in d.lines) l.label];
    expect(d.lines.map((l) => l.amount), isNot(contains(Money(14057))));
    expect(d.lines.map((l) => l.amount), isNot(contains(Money(234243))));
    expect(d.lines.map((l) => l.amount), isNot(contains(Money(697285))));
    // Without the account list there is nothing to name them by, so no guess is made.
    final bare = _read(_report.replaceAll(RegExp(r'1[57]\d{4}\.? .*\n'), ''));
    expect(bare.lines.where((l) => l.label == ZLine.unnamed).length, 3);
    expect(bare.lines.where((l) => l.label == ZLine.unnamed).map((l) => l.suggestedCategoryId), everyElement(isNull));
    expect(labels, isNotEmpty);
  });

  test('without Avräkningskonto the Betalmetoder figures are used', () {
    final d = _read(_report.replaceAll(RegExp(r'1299\d\d .*\n'), ''));
    expect(d.cash.card.value, Money.kr(7966));
  });

  test('"Rapport 21-207" is kept as read, with a word that a Z can be read as a 2', () {
    final d = _read(_report);
    expect(d.zNumber.value, '21-207');
    expect(d.notes.join(' '), contains('Z som 2'));
  });

  test('a misread "Från" date gives way to the date the paper prints twice, to be checked', () {
    final d = _read(_report);
    expect(d.date.value, '2026-11-26');
    expect(d.date.confidence, Confidence.medium);
  });

  test('the account list names the nameless rows and puts right the misread digit; the rows make the total', () {
    final d = _read(_report);
    expect(d.lines.map((l) => l.amount), unorderedEquals([for (final kr in [137, 269, 742, 2214, 333, 703, 178, 3593]) Money.kr(kr)]));
    expect(Money.sum(d.lines.map((l) => l.amount)), Money.kr(8169));
    String named(int kr) {
      final l = d.lines.firstWhere((x) => x.amount == Money.kr(kr));
      final id = l.categoryId ?? l.suggestedCategoryId;
      return id == null ? l.label : _cats.firstWhere((c) => c.id == id).name;
    }

    expect(named(333), 'Sprit');
    expect(named(178), 'Vin');
    expect(named(3593), 'Öl');
    expect(d.lines.firstWhere((x) => x.amount == Money.kr(178)).warning, contains('Rättat från 176'));
  });

  test('a second misread sales row is put right from the account list too', () {
    final d = _read(_report.replaceAll('Mat   742.00', 'Mat   752.00'));
    expect(d.lines.map((l) => l.amount), unorderedEquals([for (final kr in [137, 269, 742, 2214, 333, 703, 178, 3593]) Money.kr(kr)]));
  });
}
