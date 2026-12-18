import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/text_patterns.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:bokforing/ui/review/z_review_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  Future<(Repository, List<Category>)> open(WidgetTester t, Widget Function(List<Category>) page) async {
    t.view.physicalSize = const Size(412, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Repository repo;
    late List<Category> cats;
    await t.runAsync(() async {
      repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
      await repo.saveCategories(const [
        Category(name: 'Drycka', vat: VatRate.twelve),
        Category(name: 'Mat med ett mycket långt kategorinamn', vat: VatRate.twelve),
      ]);
      cats = await repo.categories();
    });
    await t.pumpWidget(AppScope(controller: AppController(repo), child: MaterialApp(home: page(cats))));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump();
    }
    return (repo, cats);
  }

  Finder names() => find.byType(DropdownButton<String>);
  String nameAt(WidgetTester t, int i) => t.widget<DropdownButton<String>>(names().at(i)).value!;
  int categoryAt(WidgetTester t, int i) => t.widget<DropdownButton<int>>(find.byType(DropdownButton<int>).at(i)).value!;

  Future<void> choose(WidgetTester t, int row, String name) async {
    await t.tap(names().at(row));
    await t.pumpAndSettle();
    await t.tap(find.text(name).last);
    await t.pumpAndSettle();
  }

  testWidgets('a saved report: picking a name changes the category, and back again', (t) async {
    final (repo, cats) = await open(
        t,
        (cats) => ZReviewPage(
              existing: DailySales(
                id: 1,
                businessDate: '2026-12-01',
                reportedTotal: const Money(12000),
                items: [SalesItem(categoryId: cats[0].id, categoryName: cats[0].name, vat: cats[0].vat, amount: const Money(12000), sourceLabel: 'Xyz')],
                meta: const RecordMeta(source: RecordSource.manual),
              ),
            ));
    expect(names(), findsOneWidget);
    expect(nameAt(t, 0), cats[0].name);
    await choose(t, 0, cats[1].name);
    expect(nameAt(t, 0), cats[1].name);
    expect(categoryAt(t, 0), cats[1].id);
    await choose(t, 0, cats[0].name);
    expect(categoryAt(t, 0), cats[0].id);
    // A long category name is one line that ends in dots.
    await choose(t, 0, cats[1].name);
    final shown = find.descendant(of: find.byType(DropdownButton<int>), matching: find.text(cats[1].name));
    expect(t.widget<Text>(shown.first).overflow, TextOverflow.ellipsis);
    expect(t.takeException(), isNull);
    await t.runAsync(() => repo.db.close());
  });

  testWidgets('a scanned report: a picked name sets the category and is never offered as a rule', (t) async {
    final (repo, cats) = await open(
        t,
        (cats) => ZReviewPage(
              draft: ZReportDraft(
                date: const Extracted('2026-12-01', Confidence.high),
                otherDates: const [],
                zNumber: const Extracted.none(),
                total: const Extracted(Money(12000), Confidence.high),
                lines: const [ZLine(label: 'Xyz', amount: Money(12000), match: MatchKind.none)],
                sectionFound: true,
                notes: const [],
              ),
            ));
    expect(nameAt(t, 0), 'Xyz');
    await choose(t, 0, cats[1].name);
    expect(nameAt(t, 0), cats[1].name);
    expect(categoryAt(t, 0), cats[1].id);
    expect(find.textContaining('Kom ihåg'), findsNothing);
    expect(t.takeException(), isNull);
    await t.runAsync(() => repo.db.close());
  });
}
