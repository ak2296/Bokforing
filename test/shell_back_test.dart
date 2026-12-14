import 'package:bokforing/app/app_controller.dart';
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
  testWidgets('back goes to Översikt before it leaves the app', (t) async {
    sqfliteFfiInit();
    // Sharing from other apps has no phone behind it here.
    final messenger = t.binding.defaultBinaryMessenger;
    for (final name in ['receive_sharing_intent/messages', 'receive_sharing_intent/events-media']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    late Repository repo;
    late AppController app;
    await t.runAsync(() async => repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath)));
    // Else "what is new" opens on top and takes the first back.
    await t.runAsync(() => repo.setSetting(SettingsKeys.notesSeen, '999'));
    await t.pumpWidget(AppScope(controller: app = AppController(repo), child: MaterialApp(theme: AppTheme.light(), home: const Shell())));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 300));
    }

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    final reportsTitle = find.descendant(of: find.byType(AppBar), matching: find.text('Rapporter'));
    app.tabRequests.value = 4;
    await settle();
    expect(reportsTitle, findsOneWidget);

    // The first back stays in the app and goes to Översikt.
    expect(await t.binding.handlePopRoute(), isTrue);
    await settle();
    expect(reportsTitle, findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
