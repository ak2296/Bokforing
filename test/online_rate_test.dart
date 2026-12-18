import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/online_parser.dart';
import 'package:bokforing/domain/text_patterns.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/ui/review/online_review_page.dart';
import 'package:flutter/material.dart';
import 'package:bokforing/ui/widgets/fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

OnlineSale _sale(String partner, VatRate? rate, {String date = '2026-11-01', Money? cash}) => OnlineSale(
      paymentDate: date,
      partner: partner,
      amount: Money.kr(100),
      vatRate: rate,
      cash: cash,
      meta: const RecordMeta(source: RecordSource.manual),
    );

void main() {
  setUpAll(sqfliteFfiInit);

  group('the paper', () {
    OnlineDraft read(String text) => const OnlineParser().parse(OcrResult.fromPlainText(text));

    test('without moms gives no moms and no rate: the owner\'s rate decides', () {
      final d = read('Wolt\nBetalningsbekräftelse\nBetalningsdatum 2026-11-03\nBetalt belopp 1 060,00');
      expect(d.amount.value, Money.kr(1060));
      expect(d.vat.hasValue, isFalse);
      expect(d.vatRate, isNull);
    });

    test('with moms and its rate keeps both as printed', () {
      final d = read('Wolt\nBetalningsbekräftelse\nBetalningsdatum 2026-11-03\nBetalt belopp 1 250,00\nMoms 25 % 250,00');
      expect(d.vat.value, Money.kr(250));
      expect(d.vatRate, VatRate.twentyFive);
    });

    test('with moms but no rate takes the one rate that fits the amount', () {
      final d = read('Wolt\nBetalningsbekräftelse\nBetalningsdatum 2026-11-03\nBetalt belopp 1 060,00\nVarav moms 60,00');
      expect(d.vat.value, Money.kr(60));
      expect(d.vatRate, VatRate.six);
    });
  });

  test('the rate last saved for a partner is remembered, not Svenska Spel\'s', () async {
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    expect(await repo.lastOnlineRate('Wolt'), isNull);
    await repo.saveOnlineSale(_sale('Wolt', VatRate.twelve, date: '2026-10-01'));
    await repo.saveOnlineSale(_sale('Wolt', VatRate.six, date: '2026-11-01'));
    await repo.saveOnlineSale(_sale('Butik', VatRate.twentyFive));
    await repo.saveOnlineSale(_sale('Wolt', VatRate.zero, date: '2026-12-01', cash: Money.kr(1)));
    expect(await repo.lastOnlineRate('wolt'), VatRate.six);
    expect(await repo.lastOnlineRate('Butik'), VatRate.twentyFive);
  });

  group('review page', () {
    Future<Repository> open(WidgetTester t, OnlineDraft draft, {List<OnlineSale> saved = const []}) async {
      t.view.physicalSize = const Size(412, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late Repository repo;
      await t.runAsync(() async {
        repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
        for (final s in saved) {
          await repo.saveOnlineSale(s);
        }
      });
      await t.pumpWidget(AppScope(controller: AppController(repo), child: MaterialApp(home: OnlineReviewPage(draft: draft))));
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump();
      }
      return repo;
    }

    String vatText(WidgetTester t) => t.widget<TextField>(find.descendant(of: find.widgetWithText(LabeledField, 'Moms (ur beloppet)'), matching: find.byType(TextField))).controller!.text;
    VatRate? rate(WidgetTester t) => t.widget<DropdownButtonFormField<VatRate?>>(find.byType(DropdownButtonFormField<VatRate?>)).initialValue;

    OnlineDraft draft({Money? vat, VatRate? vatRate, String partner = 'Wolt'}) => OnlineDraft(
          date: const Extracted('2026-12-01', Confidence.high),
          partner: Extracted(partner, Confidence.high),
          documentNumber: const Extracted.none(),
          amount: Extracted(Money.kr(100), Confidence.high),
          vat: vat == null ? const Extracted.none() : Extracted(vat, Confidence.high),
          vatRate: vatRate,
          notes: const [],
        );

    testWidgets('the partner\'s last rate is chosen and the moms taken out of the amount', (t) async {
      await open(t, draft(), saved: [_sale('Wolt', VatRate.six)]);
      expect(rate(t), VatRate.six);
      expect(vatText(t), '5,66');
    });

    testWidgets('a first payout has no rate until the owner picks one', (t) async {
      // The in-memory database is shared by the tests: a partner no test saved.
      await open(t, draft(partner: 'Ny partner'));
      expect(rate(t), isNull);
      expect(vatText(t), '');
      t.widget<DropdownButtonFormField<VatRate?>>(find.byType(DropdownButtonFormField<VatRate?>)).onChanged!(VatRate.twentyFive);
      await t.pump();
      expect(vatText(t), '20,00');
    });

    testWidgets('moms printed on the paper is kept, even when the partner had another rate', (t) async {
      await open(t, draft(vat: const Money(566), vatRate: VatRate.six), saved: [_sale('Wolt', VatRate.twentyFive)]);
      expect(rate(t), VatRate.six);
      expect(t.widget<TextField>(find.descendant(of: find.widgetWithText(LabeledField, 'Moms (enligt pappret)'), matching: find.byType(TextField))).controller!.text, '5,66');
    });
  });
}
