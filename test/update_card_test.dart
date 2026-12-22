import 'dart:io';

import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/app/app_update.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/ui/update_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('the version shown in Om appen is the one in pubspec.yaml', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $kVersion+'));
  });

  testWidgets('Uppdatera shows only when a new version is found, and not while downloading', (t) async {
    sqfliteFfiInit();
    final repo = (await t.runAsync(() async =>
        Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath))))!;
    final controller = AppController(repo);
    await t.pumpWidget(AppScope(controller: controller, child: const MaterialApp(home: Scaffold(body: UpdateCard()))));
    expect(find.text('Uppdatera'), findsNothing);

    controller.updateAvailable.value = const UpdateInfo(2, 'Quee 1.0.1', 'https://example.invalid/Quee.apk', 0);
    await t.pump();
    expect(find.text('Uppdatera'), findsOneWidget);

    updateFlow.progress = 0.4;
    updateFlow.notifyListeners();
    await t.pump();
    expect(find.text('Uppdatera'), findsNothing);
    expect(find.text('Hämtar … 40 %'), findsOneWidget);
    expect(find.text('Uppdatering …'), findsOneWidget);

    await t.pumpWidget(AppScope(controller: controller, child: const MaterialApp(home: Scaffold(body: UpdateCard(plain: true)))));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Quee 1.0.1, 40 %'), findsOneWidget);
    expect(find.byType(Card), findsNothing);
    updateFlow.progress = null;
  });
}
