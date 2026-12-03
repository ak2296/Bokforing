import 'package:bokforing/domain/classifier.dart';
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
];

ZReportDraft _z(String t) => ZReportParser(_cats, today: DateTime(2026, 12, 4)).parse(OcrResult.fromPlainText(t));

/// Made-up figures. Sold 2 250, of which sprit 250 was returned for 125: the day is 2 125.
/// Truth: Drycka 112, Mat 224, Öl 1 000, Sprit 125, Tobak 452, Mat avhämtning 212.
const _return = '''
Z-RAPPORT
2026-12-02 11:10:00
2026-12-02 22:00:00
U 125.00
Betelmeloder
Kuntanler (9)   625,00
Korl (21)   1 500.00
Varor (60)   2 250,00
Försäljning per varugrupp exkl returer
Dr'ychu   112,00
Mul   224,00
ol   1 000,00
Spril   250,00
Ioak   452,00
Mul vliatlg   212,00
Fürsal Jnl0g per If0mSgiupp
Mom   i,00   12,00
Kvillon
Försäljningskvitton (21)   2 250,00
Relurkvilton (1)   -125,00
Bokföringsunderlag
129998 Avräkningskonto Kort   1 500,00
129999 Avräkningskonto Kontanter   625,00
150001 Försäljning Dr'ychu   -100,00
150002 Försäljning Mul   -200,00
150004 Försäljning ol   -800,00
150005 Försäljning sr1l
-100,00
150008 Försäljning Tubuk   -361,60
150009 Försäljning Mul avbatnlng   -200,00
170001 Moms Dr'ychu   -12,00
170002 Moms Mul   -24,00
170004 Moms ol   -200,00
170005 Moms sprll
-25,00
170008 Moms Tubuk   -90,40
170009 Moms Mul avhamtnng   -12,00
''';

void main() {
  test('a returned item is taken off: the day is what was paid, not the sales receipts', () {
    final d = _z(_return);
    expect(d.total.value, const Money(212500));
    expect(Money.sum([for (final l in d.lines) l.amount]), const Money(212500));
    expect(d.cash.card.value, const Money(150000));
    expect(d.cash.cash.value, const Money(62500));
  });

  test('a return without an account list gives the day, and the owner is told', () {
    final d = _z(_return.substring(0, _return.indexOf('Bokföringsunderlag')));
    expect(d.total.value, const Money(212500));
    expect(d.notes.join(), contains('retur på 125,00'));
  });

  test('names read badly are put on the right category when the moms proves it', () {
    final got = {for (final l in _z(_return).lines) l.categoryId ?? l.suggestedCategoryId: l.amount.ore};
    expect(got, {1: 11200, 2: 22400, 3: 100000, 4: 12500, 5: 45200, 6: 21200});
  });

  // No account list. Truth: Drycka 112, Mat 224 (12 %), Sprit 250 (25 %), Mat avhämtning 212 (6 %).
  const noList = '''
Z-RAPPORT
2026-12-02 22:00:00
Försäljning per varugrupp
Dryckn   112,00
Mnt   224,00
Sprtu   250,00
Mnt avhmtng   212,00
Moms per momsgrupp
Moms 6,00 %   12,00
Moms 12,00 %   36,00
Moms 25,00 %   50,00
Total försäljning   798,00
''';

  test('a report without an account list: the moms table proves the names', () {
    final d = _z(noList);
    expect({for (final l in d.lines) l.categoryId: l.amount.ore}, {1: 11200, 2: 22400, 4: 25000, 6: 21200});
  });

  test('when the moms table does not fit, the same names are only suggested', () {
    final d = _z(noList.replaceFirst('36,00', '31,00').replaceFirst('%   12,00', '%   17,00'));
    expect(d.lines.every((l) => l.categoryId == null), isTrue);
  });

  test('a name that only differs in look-alike letters counts without any moms', () {
    final d = _z('Z-rapport\nFörsäljning per varugrupp\nTubuk   49,00\nMul   90,00\nTotal försäljning   139,00');
    expect({for (final l in d.lines) l.categoryId}, {5, 2});
  });

  test('two nameless rows that could swap get no guess', () {
    final d = _z(noList.replaceFirst('Sprtu   250,00', '100,00\n150,00'));
    expect([for (final l in d.lines) if (l.label == ZLine.unnamed) l.suggestedCategoryId], everyElement(isNull));
  });

  test('a total whose first figures were misread is not used', () {
    expect(_z("Z-RAPPORT\n2026-12-02 22:00:00\nPerio0GIS t0'saljnng   7 C67.00\n").total.value, isNot(const Money(6700)));
  });

  test('a new group is not put on a category because its sums fit', () {
    final d = _z(noList.replaceFirst('Sprtu', 'Wellness'));
    expect(d.lines.singleWhere((l) => l.label == 'Wellness').categoryId, isNull);
  });

  test('without moms a name further off is suggested, never counted', () {
    final d = _z('Z-rapport\nFörsäljning per varugrupp\nTobbk   49,00\nDrvkn   90,00\nTotal försäljning   139,00');
    expect({for (final l in d.lines) l.suggestedCategoryId}, {5, 1});
    expect(d.lines.every((l) => l.categoryId == null), isTrue);
  });

  test('a category is not guessed for two rows', () {
    final d = _z('Z-rapport\nFörsäljning per varugrupp\nTobak   49,00\nTubuk   90,00\nTotal försäljning   139,00');
    expect(d.lines.first.categoryId, 5);
    expect(d.lines.last.categoryId, isNull);
  });

  group('the sales day', () {
    String date(String from, String to) => _z('Z-RAPPORT\nFrån $from\nTill $to\nPeriodens försäljning   100,00').date.value!;
    test('started right after the last closing in the evening: the day it ended', () {
      expect(date('2026-12-02 22:09:54', '2026-12-03 22:06:20'), '2026-12-03');
      expect(date('2026 12 02 22:09 :54', '2026- 12-03 22:06:20'), '2026-12-03');
    });
    test('a normal day, a night past midnight and a short late night keep the day they started', () {
      expect(date('2026-12-02 11:19:45', '2026-12-02 22:09:20'), '2026-12-02');
      expect(date('2026-12-02 11:00:00', '2026-12-03 01:30:00'), '2026-12-02');
      expect(date('2026-12-02 20:00:00', '2026-12-03 03:00:00'), '2026-12-02');
      expect(date('2026-12-02 06:00:00', '2026-12-03 05:59:00'), '2026-12-02');
    });
  });

  test('the title with spaces is a Z-report, and the year under it is not its number', () {
    const t = 'Exempelkrogen\nZ -RAPPORT\n2026-12-02 22:09:54\nexkl moms 10,00\nväxel 5,00\nOrg.nr 556000-0000\n';
    expect(const DocumentClassifier().classify(t).type, DocumentType.zReport);
    expect(_z('Z-RAPPORT   2026 12 02 22:09 :54\nPeriodens försäljning   100,00').zNumber.value, isNull);
  });

  test('words found on any paper never make it a certain invoice', () {
    final c = const DocumentClassifier().classify('Exempelkrogen\nexkl moms 10,00\nväxel 5,00\nOrg.nr 556000-0000\nnetto 4');
    expect(c.isCertain, isFalse);
    expect(const DocumentClassifier().classify('Faktura 1\nAtt betala 100,00\nBankgiro 123-4567').isCertain, isTrue);
  });
}
