import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/app/settings_keys.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/ui/shell.dart';
import 'package:bokforing/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('the circle counts unpaid invoices and says so on tap; none without them', (t) async {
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
    final circle = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_UnpaidDot');
    expect(circle, findsNothing);

    await t.runAsync(() => repo.saveInvoice(const Invoice(
        invoiceDate: '2026-01-02', supplier: 'Grossisten AB', total: Money(125000), vatTotal: Money(25000), dueDate: '2099-01-01', meta: RecordMeta(source: RecordSource.manual))));
    app.dataChanged();
    await settle();
    expect(circle, findsOneWidget);
    await t.tap(circle);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('1 obetald faktura'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpWidget(const SizedBox());
  });
}
