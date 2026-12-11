import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/ui/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('a settings card lists what is inside and unfolds in place, one at a time', (t) async {
    t.view.physicalSize = const Size(412, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Repository repo;
    await t.runAsync(() async {
      repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    });
    await t.pumpWidget(AppScope(controller: AppController(repo), child: const MaterialApp(home: SettingsPage())));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump();
    }

    expect(find.text('Stängda dagar, kategorier, fält på Z-rapport'), findsOneWidget);
    expect(find.text('Stängda dagar'), findsNothing);

    await t.tap(find.text('Försäljning'));
    await t.pump();
    expect(find.text('Stängda dagar'), findsOneWidget);

    await t.tap(find.text('Data'));
    await t.pump();
    expect(find.text('Stängda dagar'), findsNothing);
    expect(find.text('Behåll originalbilder'), findsOneWidget);
    expect(find.text('Lagring'), findsOneWidget);

    await t.tap(find.text('Data'));
    await t.pump();
    expect(find.text('Lagring'), findsNothing);
    // Search with the user's own word, not the entry's name.
    await t.tap(find.byTooltip('Sök i inställningar'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'skatten');
    await t.pump();
    expect(find.textContaining('uppskattad skatt'), findsOneWidget);
    expect(find.text('Försäljningskategorier'), findsNothing);
    await t.enterText(find.byType(TextField), 'backup');
    await t.pump();
    expect(find.text('Säkerhetskopiering'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.runAsync(() => repo.db.close());
  });
}
