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
  Category(id: 5, name: 'Sprit', vat: VatRate.twentyFive),
  Category(id: 7, name: 'Konfektyr', vat: VatRate.twelve),
  Category(id: 8, name: 'Avhämtning', vat: VatRate.six),
];

/// An A4 Z-report printed from the till's back office and photographed, as the phone
/// read it (shop details changed). The amounts stand far right of their names, and the
/// phone gave each amount on the line before its name. "1 518,00" was read as "151800",
/// and the name "öl" of the last row was lost.
/// The truth: Drycka 158, Drycka avhämtning 125, Mat 2 085, Mat avhämtning 2 987,
/// Tobak 1 518, sprit 4 833, öl 6 583; total 18 289.
const _report = '''
2026-11-28 20:16   Z-Rar
Z-Rapport: Alla kassor (1 st)   2026-11-27
00:00 - 2026-11-27 23.59
Från:   2026-11-27 11:25 Org.nr:
556000-0175   Företag: Exempelkrogen
Till:   2026-11-27 23:00 Tid:   2026-11-28
20:16 Adress: Storgatan 1 111 11 Staden
Underlag: 21-208
GENERELLT
Periodens försäljning   18 289,00 kr
Periodens försäljning exkl moms   15 2P5,70
Oresutjämning   0,00
Förskottsbetalningar   0.00
Öppna notor   5970 05 Ke
Dricks
KASSALADA OCH VÄXELKASSA
Antal lådöppningar
Kontanter:
Ingående växelkassa   500.00 r
Betalningar   234,03
Given växel   31.00 KG
Utgående växelkassa   683.90
BETALMETODER
************
Kort   x 132
Kuntanter   x3   183,00 kt
PERIODENS FÖRSALJNING EXKL RETURER
Tjänster
13 289,00 XF
Varor
Rabatter
0.00K
Skulder
ORSALJNING PER VARUGRUPP EXKL RETURER
..   t***s*****************s*e*************
158,00 KN
Drycka
125,00 K
Drycka avhämtning
2 085,00K
Mat
2 987,00 i
Mai avhämining
151800
Tobak
4 833,00 KE
sprit
6 583,00 K
FORSAL JNING PER AOMSGRUPP EXKL RETURER
''';

ZReportDraft _read(String text) => ZReportParser(_cats, today: DateTime(2026, 11, 28)).parse(OcrResult.fromPlainText(text));

void main() {
  test('amounts read on the line before their names are paired with the right name', () {
    final d = _read(_report);
    Money? amountOf(String label) => d.lines.where((l) => l.label.toLowerCase() == label.toLowerCase()).firstOrNull?.amount;
    expect(amountOf('Drycka'), Money.kr(158));
    expect(amountOf('Drycka avhämtning'), Money.kr(125));
    expect(amountOf('Mat'), Money.kr(2085));
    expect(amountOf('sprit'), Money.kr(4833));
  });

  test('"151800" in the amount column is read as 1 518,00 when the rows then add up', () {
    final d = _read(_report);
    expect(d.lines.map((l) => l.amount), contains(Money.kr(1518)));
    expect(Money.sum(d.lines.map((l) => l.amount)), Money.kr(18289));
  });

  test('without the repair, the layout is still seen: amounts before names', () {
    final d = _read(_report.replaceFirst('151800', '1 5l8,0'));
    Money? amountOf(String label) => d.lines.where((l) => l.label.toLowerCase() == label.toLowerCase()).firstOrNull?.amount;
    expect(amountOf('Drycka'), Money.kr(158));
    expect(amountOf('Mat'), Money.kr(2085));
  });
}
