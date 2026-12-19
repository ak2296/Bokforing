import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/app/month_data.dart';
import 'package:bokforing/app/settings_keys.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/ui/shell.dart';
import 'package:bokforing/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('a month picked on one page is picked on the others', (t) async {
    sqfliteFfiInit();
    final messenger = t.binding.defaultBinaryMessenger;
    for (final name in ['receive_sharing_intent/messages', 'receive_sharing_intent/events-media']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    late Repository repo;
    late AppController app;
    await t.runAsync(() async => repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath)));
    await t.runAsync(() => repo.setSetting(SettingsKeys.notesSeen, '999'));
    await t.pumpWidget(AppScope(controller: app = AppController(repo), child: MaterialApp(theme: AppTheme.light(), home: const Shell())));

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await settle();
    final now = YearMonth.now();

    // Försäljning one month back.
    app.tabRequests.value = 1;
    await settle();
    await t.tap(find.byTooltip('Föregående månad').first);
    await settle();
    expect(app.month.value, now.previous);

    // Utgifter shows it, and so does Rapporter.
    app.tabRequests.value = 3;
    await settle();
    expect(find.text(now.previous.title), findsWidgets);
    app.tabRequests.value = 4;
    await settle();

    // Picked back on Rapporter: Försäljning follows.
    await t.tap(find.byTooltip('Nästa').first);
    await settle();
    expect(app.month.value, now);
    app.tabRequests.value = 1;
    await settle();
    expect(find.text(now.title), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
