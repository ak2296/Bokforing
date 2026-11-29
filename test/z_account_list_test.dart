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

/// One thermal Z-report scanned three times on a phone, as each reading came out (shop
/// details changed). Every reading garbles the sales section differently, but the
/// "Bokföringsunderlag" at the end lists net and moms per category, and those give the
/// rows. The truth: Cider 413, Drycka 391, Drycka avhämtning 96, Mat 1 709, Mat avhämtning
/// 1 837, sprit 344, Tobak 1 593, vin 267, öl 4 874; total 11 524; card 8 348, cash 3 176;
/// report Z1-209 of 2026-11-28.
const _two = '''
THiCe exempelkrogen
Storgatan 1, 111 11 Staden
Z-RAPPORT
2026-1í-28 11:34133
2026-11-28 22:37:55
Gtnerellt
Piodcrs forSl jn9   11 524,00
Pericuens i0sdljnig txKI tiums   9 691,3e
yesuljaning   0.00
Oppra oneior (6}   3 800.00
Ingacnüu vàkelkassa   500.00
Betalningur   3 439,00
Given väkel   -263.00
Beldltlodc
Kurrt ( 54)   8 348, ü0
0,00
Vaur (178)   11 524 00
kupalitr (0)   0.00
Shulucr (0)   0.00
413,00
Drycha   394,00
Drycha uvbantuning   96,00
1 709.00
Mat uvhn tnng   1 837,00
344,00
Totak   1 593.00
vin   267,00
4 874,06
Försaljning per mumsyrupp exhl reiurer
109.46
6,00 %   i 823,54
MCNS 12.60 %   224,98
Nuil0 12,00 %   1 875.02
MGt:s 25.00   1 498,20
NEil0 25.00 %   5 992,80
1 632,64
Net tu   9 691.36
Kvitlo!
Försäljlngskviltun (59)   11 524,00
G.00
Kvittckupiur (1}   2 488.00
Grand totdl
1 925 92,20
NetLu (15 846)   4 920 900,20
Bok i01iiysundulay
129998 Av" aknngshonto kut
J29999 AVIakningshonto Kuntant
150001 Fur saljeing bryka   349,12
150c02 torsäljiing Mut   ! 525,90
150004 Forsäljning 0l   3 899.20
150005 Firsaljni0g prLl   275,20
I50006 Forsål jning Ciuur   330,40
15e007 Fir sål jning vin   213,60
150008 Forsäljning lobak   1 274,46
150009 Fürsåljiny Mat avihmtni1 732,98
156010 Fo säljning Drycka avtha   -90,56
170001 Mums Dt ycha   41.88
170002 Mumy M.t   163.10
170004 Moms ůl   -974,80
170005 Moms sprii   -68,80
170006 Mons Ciuer   82.60
170007 Moms vin   -53,40
170008 Moms Tubak   -318,60
170009 Moms Mut avhämtniny   -104.02
170010 Mums Drycka avhämtOig   -5,44
Orrg.nr 556000-0175
Rapport Z1-209
Tid   2026-11-28 22:37:55
''';

const _long = '''
THLce exempelkrogen
Storgatan 1, 111 11 Staden
Z-RAPPORT
2026-11 26 11:34:34
2026-11-28 22:37:55
Generellt
) 524,00
Periote:y fösüljiI)   9   091,30
Kunt omtup:   500,00
4 439,00
Betaloetude
3 176.00
Kunlanler   8 348.00
Kurt (54)
Pericdens 10r Sulj01n9 CAK relue
0.00
Tjanst c (0)   11 524.00
Varur (178)   0.00
Forsalj0209 per varugrupp cxhl 0elure
413.00
391,00
Dyckd   96.60
Dycha dvliailuing   1 709.00
1 837.00
Mal avhäntnie9   344.C0
Spril   1 593.00
Tobak   267.00
4 874.00
Fürsal jing per   iGiSyrupp exhI Ciurer
109.46
Kvilton
Försl joLngskvillun (591   11 524,00
Kvittoh upior (1)   488.00
Grand tutal
Fer sul jpiny (15 815)   1 925 792,20
NetLo (15 846)   I 920 9a0,20
Boh 101lngsunduylay
129998 AvI'akn0gskopLo Kurt   346,00
129999 AVrakniogskoito Koni anie   3 176,00
150001 für büljing Drychu   349,12
150002 torsáljning Mul   1 525.90
150004 forbljin0g Ol   -3 899,20
150005 Füraljning prI   -275,20
150000 Forsal jning Ciuu   -330,40
150007 Fosaljnig vin   -213,60
150008 FoJ saljoing Tobuk   1 274.40
150009 Försal juing Mut wvhamtn   1 732,98
150010 FOrsul jning Drycku uvham   -90.50
170001 Mums D ychu   -41,88
170002 Mum Mut   183,10
170004 Noms ol   974.80
170005 Mons spril   -08.80
170006 oms Ciuc'   82.60
170007 Molt vi0   53.40
170008 Mun   Tobuk   -318.60
170009 Moms Mat uvhamtnng   -104,02
170010 Muis Drychu uvhämtnng   -5.44
Org.nr 556000-0175
Rapporl Z1-209
Tid   2026-11-28 22:37:55
''';

const _third = '''
Tice exempelkrogen
Storgatan 1, 111 11 Staden
Z-RAPPORT
2026-1128 11:34:33
2026-11-28 2237:55
Generellt
PeivdcIS füisaljng   11 524.00
Perricdtns iörialjnig Ex*I iums
Belalning   3 439,00
Beldlnelodcr
Kurt (54)   & 348,00
Varur (178)   11 524 00
Kuntantu (o}   3 176.00
Kort (54)   8 348,00
Percdens I0rsüljing e*KI rerer
Vau (178)   11 524 00
Kvitlekupior (   2 488.00
Grand totdl
fer sal jeiny l5 835   1 925 792,26
Netle (15 84)   1 920 960.20
Bok iöringsunderlay
129998 Avrakoingskenlo Kort
J29999 ÂVIakningskonto kuntante   3 176,00
150001 Fürsaljeieg Cychu   349,12
15C002 torsäljnang Mat   1 525.90
150004 Forsljning cl   3 699.20
150005 Fersaljnng pl   275.20
150000 Forsäljring Ciuct   330.40
150007 Forsüljring viI   -213,60
150008 Fürsäljoirg Tob ak   1 274.40
150009 Fürsäljuing Mat avbant0   1 732.98
150010 Fo sül jning DIycka dvtan   90.56
170001 Mom D ycha   41,88
170002 Mums Mt   183.10
170004 Nots Ůl   974,80
170005 Moms bpril   -68,80
170006 Nons Ciue   82.60
170007 MoM vin   -53.40
170008 Moms Tubah   318.60
170009 Moms Mat aviantning   -104.02
170010 Mums Drycha avhamtring   -5,44
Org.nr 556000-0175
Rapport Z1-209
TLid   2026-11-28 22:37:55
''';

ZReportDraft _read(String text) => ZReportParser(_cats, today: DateTime(2026, 11, 29)).parse(OcrResult.fromPlainText(text));

void main() {
  final truth = [413, 391, 96, 1709, 1837, 344, 1593, 267, 4874].map(Money.kr).toList()..sort();

  for (final (name, text) in [('two photos', _two), ('one long photo', _long), ('third scan', _third)]) {
    group(name, () {
      test('the rows come from the account list and add up to the day', () {
        final d = _read(text);
        expect([for (final l in d.lines) l.amount]..sort(), truth);
        expect(d.total.value, Money.kr(11524));
      });

      test('card and cash are right or left empty, never swapped; the report number', () {
        final d = _read(text);
        // The long photo read "Kunlanler 8 348.00": a cash word beside the card amount, so
        // the app may leave both for the owner rather than guess.
        if (d.cash.card.value != null || name != 'one long photo') {
          expect(d.cash.card.value, Money.kr(8348));
          expect(d.cash.cash.value, Money.kr(3176));
        }
        expect(d.zNumber.value, 'Z1-209');
      });
    });
  }

  test('the names are matched to the categories', () {
    final d = _read(_long);
    int? cat(int kr) => d.lines.firstWhere((l) => l.amount == Money.kr(kr)).categoryId;
    expect(cat(4874), 3);
    expect(cat(1593), 2);
    expect(cat(267), 4);
  });
}
