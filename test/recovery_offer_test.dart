import 'dart:convert';

import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/app/pin_lock.dart';
import 'package:bokforing/data/activation_cloud.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/export/auto_backup.dart';
import 'package:bokforing/export/drive_backup.dart';
import 'package:bokforing/ui/settings/backup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Mem implements LockStore {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
  @override
  Future<void> delete(String key) async => m.remove(key);
}

void main() {
  testWidgets('a phone with backup already on is asked once, with room for the e-mail', (t) async {
    FlutterSecureStorage.setMockInitialValues({'auto_backup_password': 'hemligt123'});
    sqfliteFfiInit();
    final repo = (await t.runAsync(() async =>
        Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath))))!;
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      if (req.url.toString().contains('accounts:signUp')) {
        return http.Response(jsonEncode({'idToken': 't', 'refreshToken': 'r', 'expiresIn': '3600', 'localId': 'u1'}), 200);
      }
      sent.add((jsonDecode(req.body)['writes'] as List).first['update']['fields'] as Map<String, dynamic>);
      return http.Response('{}', 200);
    });
    final auto = AutoBackup(repo,
        drive: DriveBackup(client: client, token: () async => null), cloud: ActivationCloud(_Mem(), client: client));
    late BuildContext context;
    await t.pumpWidget(AppScope(
      controller: AppController(repo, autoBackup: auto),
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }))),
    ));
    Future<void> wait() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.runAsync(() => repo.saveProfile(const BusinessProfile(name: 'Ditt Företag AB', orgNumber: '556016-0680')));
    // Backup off: nothing to ask.
    offerRecoveryOnce(context);
    await wait();
    expect(find.text('Slå på'), findsNothing);

    await t.runAsync(() => repo.setSetting(AutoBackup.driveKey, '1'));
    offerRecoveryOnce(context);
    await wait();
    await t.enterText(find.byType(TextField), 'info@dittforetag.se');
    await t.tap(find.byType(Checkbox));
    await t.pump();
    await t.tap(find.text('Slå på'));
    await wait();
    expect((await t.runAsync(() => repo.profile()))!.email, 'info@dittforetag.se');
    expect(await t.runAsync(() => auto.recoveryCode()), isNotNull);
    expect(sent.where((f) => f.containsKey('code')), hasLength(1));

    offerRecoveryOnce(context);
    await wait();
    expect(find.text('Slå på'), findsNothing);
  });
}
