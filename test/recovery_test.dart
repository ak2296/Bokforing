import 'dart:convert';

import 'package:bokforing/app/pin_lock.dart';
import 'package:bokforing/data/activation_cloud.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/export/auto_backup.dart';
import 'package:bokforing/export/backup.dart';
import 'package:bokforing/export/recovery_code.dart';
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
  final data = {'format': Backup.format, 'tables': <String, dynamic>{'settings': []}};

  test('a code is twenty characters and is read back however it is typed', () {
    final code = RecoveryCode.generate();
    expect(code, matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{5}(-[0-9A-HJKMNP-TV-Z]{5}){3}$')));
    expect(RecoveryCode.normalize(' ${code.toLowerCase().replaceAll('-', ' ')} '), code);
    expect(RecoveryCode.normalize('mittlösenord'), isNull);
  });

  test('a file with a code opens with the password and with the code, not with another', () async {
    final code = RecoveryCode.generate();
    final bytes = await Backup.encrypt(data, 'hemligt123', code: code);
    expect((jsonDecode(utf8.decode(bytes)) as Map)['version'], 3);
    expect(utf8.decode(bytes), isNot(contains(code)));
    // The code travels inside, so a restore with the password keeps it.
    expect((await Backup.decrypt(bytes, 'hemligt123'))['recovery_code'], code);
    expect((await Backup.decrypt(bytes, code.toLowerCase()))['recovery_code'], code);
    expect(Backup.decrypt(bytes, RecoveryCode.generate()), throwsA(isA<BackupException>()));
    expect(Backup.decrypt(bytes, 'fel lösenord'), throwsA(isA<BackupException>()));
  });

  test('without a code the file is written as before', () async {
    final bytes = await Backup.encrypt(data, 'hemligt123');
    final env = jsonDecode(utf8.decode(bytes)) as Map;
    expect((env['version'], env.containsKey('keys')), (2, false));
    expect((await Backup.decrypt(bytes, 'hemligt123')).containsKey('recovery_code'), isFalse);
  });

  test('the code is made once and left with Quee again only when the details change', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    addTearDown(() => repo.db.close());
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      if (req.url.toString().contains('accounts:signUp')) {
        return http.Response(jsonEncode({'idToken': 't', 'refreshToken': 'r', 'expiresIn': '3600', 'localId': 'u1'}), 200);
      }
      sent.add((jsonDecode(req.body)['writes'] as List).first['update']['fields'] as Map<String, dynamic>);
      return http.Response('{}', 200);
    });
    final auto = AutoBackup(repo, cloud: ActivationCloud(_Mem(), client: client));
    const company = BusinessProfile(name: 'Ditt Företag AB', orgNumber: '556016-0680', email: 'info@dittforetag.se');
    await repo.saveProfile(company);
    await auto.syncRecovery();
    expect(sent, isEmpty);
    await auto.setRecoveryCode();
    final code = await auto.recoveryCode();
    await auto.setRecoveryCode();
    expect(await auto.recoveryCode(), code);
    await auto.syncRecovery();
    await auto.syncRecovery();
    expect(sent, hasLength(1));
    expect(sent.single['code'], {'stringValue': code});
    expect(sent.single['email'], {'stringValue': 'info@dittforetag.se'});
    expect(await auto.recoverySent(), isTrue);
    await repo.saveProfile(company.copyWith(email: 'ny@dittforetag.se'));
    expect(await auto.recoverySent(), isFalse);
    await auto.syncRecovery();
    expect(sent, hasLength(2));
  });

  test('a restore keeps the backup folder and Drive of this phone and takes the code', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({'auto_backup_password': 'hemligt123'});
    sqfliteFfiInit();
    Future<Repository> phone(DatabaseFactory factory) async {
      final repo = Repository(await AppDatabase.open(factory: factory, path: inMemoryDatabasePath));
      addTearDown(() => repo.db.close());
      return repo;
    }

    final old = await phone(databaseFactoryFfiNoIsolate);
    await old.saveProfile(const BusinessProfile(name: 'Ditt Företag AB', email: 'info@dittforetag.se'));
    await old.setSetting(AutoBackup.folderKey, 'content://old');
    await old.setSetting(AutoBackup.driveKey, '1');
    await old.setSetting(AutoBackup.driveFilesKey, 'a,b');
    final code = RecoveryCode.generate();
    final backup = await Backup.decrypt(await Backup.encrypt(await Backup.collect(old.db), 'hemligt123', code: code), code);

    final fresh = await phone(databaseFactoryFfi);
    await fresh.setSetting(AutoBackup.driveFilesKey, 'c');
    final auto = AutoBackup(fresh);
    await auto.restore(backup);
    expect((await fresh.profile()).email, 'info@dittforetag.se');
    expect(await auto.recoveryCode(), code);
    expect(await fresh.setting(AutoBackup.folderKey), isNull);
    expect(await auto.driveActive(), isFalse);
    expect((await fresh.setting(AutoBackup.driveFilesKey))!.split(',').toSet(), {'a', 'b', 'c'});

    await auto.turnOn('content://new', 'Documents', null);
    expect(await const FlutterSecureStorage().read(key: 'auto_backup_password'), 'hemligt123');
  });
}
