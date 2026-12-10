import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/bank_matcher.dart';
import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/cash_summary.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/online_parser.dart';
import 'package:bokforing/domain/reports.dart';
import 'package:bokforing/domain/text_patterns.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/export/cash_report.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Svenska Spel's weekly Redovisning for a gaming machine, made-up figures.
String _slip({required String cash, required String shareMinus, required String result, required String share}) => '''
Ankan Restaurang
Partner ID: 100200
Utskrivet: 2026-12-01 10:00:00
Svenska Spel Vegas
Redovisning
Skapad: 2026-08-17 09:15:40
Redovisning vecka: 33
Period 2026-08-10 - 2026-08-16
Kundnummer: 100200
Beräkning av att inbetala / erhålla
Kronor in   5.000,00Kr
Inlösta värdebevis   -8.000,00Kr
SvSp Inlösta värdebevis   0,00Kr
(Varav avrundning 0,00Kr)
Summa kontanter   $cash
Er andel   $shareMinus
Moms   0,00Kr
SvSp övrigt   0,00Kr
Avrundning   -0,05Kr
$result
AB SVENSKA SPEL TILLHANDA   2026-08-20
BETALNINGSANSVARIG   100200
Beräkning av er andel
Kr in VLT   5.000,00Kr
Kr ut VLT   -8.000,00Kr
Kontantfritt in   4.000,00Kr
Kontantfritt ut   -800,00Kr
Netto   200,00Kr
Er andel   $share
AB SVENSKA SPEL''';

void main() {
  test('Att erhålla: the shop paid out more cash than came in, Svenska Spel pays the bank', () {
    final text = _slip(cash: '-3.000,00Kr', shareMinus: '-70,00Kr', result: 'ATT ERHALLA   3.070,05Kr', share: '70,00Kr');
    expect(OnlineParser.isSvenskaSpel(text), isTrue);
    expect(OnlineParser.looksLikeOnline(text), isTrue);
    final d = const OnlineParser().parse(OcrResult.fromPlainText(text));
    expect(d.game, isTrue);
    expect(d.partner.value, 'Svenska Spel');
    expect(d.date.value, '2026-08-17');
    expect(d.settleDate.value, '2026-08-20');
    expect(d.documentNumber.value, 'Vecka 33');
    expect(d.amount.value, Money.kr(70));
    expect(d.cash.value, Money.kr(-3000));
    expect(d.settlement.value, const Money(307005));
    expect(d.vatRate, VatRate.zero);
    expect(d.amount.confidence, Confidence.high);
    expect(d.notes, isEmpty);
  });

  test('Att inbetala: the shop kept more cash than its share, Svenska Spel takes it from the bank', () {
    final text = _slip(cash: '2.500,00Kr', shareMinus: '-1.000,00Kr', result: 'ATT INBETALA   1.499,95Kr', share: '1.000,00Kr');
    final d = const OnlineParser().parse(OcrResult.fromPlainText(text));
    expect(d.amount.value, Money.kr(1000));
    expect(d.cash.value, Money.kr(2500));
    expect(d.settlement.value, const Money(-149995));
    final sale = OnlineSale(
      paymentDate: d.date.value!,
      partner: 'Svenska Spel',
      amount: d.amount.value!,
      cash: d.cash.value,
      settlement: d.settlement.value,
      meta: const RecordMeta(source: RecordSource.ocr),
    );
    expect(sale.isGame, isTrue);
    expect(sale.rounding, const Money(5));
  });

  final game = OnlineSale(
    paymentDate: '2026-08-17',
    partner: 'Svenska Spel',
    documentNumber: 'Vecka 33',
    amount: Money.kr(70),
    vatRate: VatRate.zero,
    cash: Money.kr(-3000),
    settlement: const Money(307005),
    settleDate: '2026-08-20',
    meta: const RecordMeta(source: RecordSource.ocr),
  );

  test('booked as commission without moms: cash in the till, the rest in the bank, rounding apart', () {
    final v = SieExport.vouchers(fromIso: '2026-08-01', toIso: '2026-08-31', sales: const [], invoices: const [], online: [game]).single;
    expect(v.balances, isTrue);
    final byAccount = {for (final r in v.lines) r.account: r.amount};
    expect(byAccount, {1910: Money.kr(-3000), 1930: const Money(307005), 3004: Money.kr(-70), 3740: const Money(-5)});
  });

  test('cash counts in the till and the settlement in the bank', () {
    final c = CashSummary.of(const [], const [], online: [game]);
    expect(c.cashIn, Money.kr(-3000));
    expect(c.bankNet, const Money(307005));
  });

  test('the settlement is found in the bank file near Tillhanda', () {
    BankRow row(String date, int ore) => BankRow(date: date, text: 'SVENSKA SPEL', amount: Money(ore));
    expect(BankMatcher.settlementFound([row('2026-08-21', 307005)], game), isTrue);
    expect(BankMatcher.settlementFound([row('2026-08-21', 307000)], game), isFalse);
    expect(BankMatcher.settlementFound([row('2026-09-01', 307005)], game), isFalse);
  });

  test('saved and read back with cash, settlement and Tillhanda', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    final back = (await repo.onlineSale(await repo.saveOnlineSale(game)))!;
    expect(back.isGame, isTrue);
    expect(back.cash, Money.kr(-3000));
    expect(back.settlement, const Money(307005));
    expect(back.settleDate, '2026-08-20');
    final plain = (await repo.onlineSale(await repo.saveOnlineSale(OnlineSale(
        paymentDate: '2026-08-01', partner: 'Wolt', amount: Money.kr(100), meta: const RecordMeta(source: RecordSource.ocr)))))!;
    expect(plain.isGame, isFalse);
  });

  test('OCR misreads: split words, ERHÁLLA with á and 4,531,5O still read the slip in full', () {
    const text = '''
Redovisning
Skapad: 2026-08-17 09:15:40
Redovisn ing vecka: 33
Per iod 2026-08-10 2026-08-16
Kundnummer: 100200
Beräkn ing av att inbetala /erhálla
Kronor in   8.200,00Kr
Inlösta värdebevis   -12.666,00Kr
Summa kon tan terSKA S -4.466,00Kr
Er andel   -65,45Kr
Moms   0,00Kr
Avrundning   -0,05Kr
ATT ERHÁLLA   4,531,5OKr
AB SVENSKA SPEL TILLHANDA   2026-08-20
Beräkning av er ande ]
Netto   187,00Kr
Er andel VENSKA SPE 65,45Kr
AB SVENSKA SPEL''';
    expect(OnlineParser.isSvenskaSpel(text), isTrue);
    final d = const OnlineParser().parse(OcrResult.fromPlainText(text));
    expect(d.amount.value, const Money(6545));
    expect(d.cash.value, Money.kr(-4466));
    expect(d.settlement.value, const Money(453150));
    expect(d.settleDate.value, '2026-08-20');
    expect(d.documentNumber.value, 'Vecka 33');
    expect(d.amount.confidence, Confidence.high);
    expect(d.notes, isEmpty);
  });

  test('the month report keeps Svenska Spel apart from online sales', () {
    const meta = RecordMeta(source: RecordSource.manual);
    final r = const ReportGenerator().monthly(year: 2026, month: 8, categories: const [], sales: const [], invoices: const [], online: [
      OnlineSale(paymentDate: '2026-08-17', partner: 'Svenska Spel', amount: const Money(6545), cash: Money.kr(-4466), settlement: const Money(453150), meta: meta),
      OnlineSale(paymentDate: '2026-08-18', partner: 'Foodora', amount: Money.kr(1000), meta: meta),
    ]);
    expect(r.totalOnline, Money.kr(1000));
    expect(r.onlineCount, 1);
    expect(r.totalGames, const Money(6545));
    expect(r.gameCount, 1);
    expect(r.totalAllSales, const Money(106545));
  });

  test('Svenska Spel counts as income: cash in Kontant in, the settlement in Kort och Swish in, a row in the Kassarapport', () {
    const meta = RecordMeta(source: RecordSource.manual);
    final game = OnlineSale(
        paymentDate: '2026-08-17', partner: 'Svenska Spel', documentNumber: 'Vecka 33', amount: const Money(6545),
        cash: Money.kr(-4466), settlement: const Money(453150), meta: meta);
    final s = CashSummary.of(const [], const [], online: [game]);
    expect(s.cashIn, Money.kr(-4466));
    expect(s.cardIn, const Money(453150));
    expect(s.bankNet, const Money(453150));
    final t = cashReportTable(const [], 'augusti 2026', online: [game]);
    expect(t.rows.single.take(2), ['2026-08-17', 'Svenska Spel Vecka 33']);
  });
}
