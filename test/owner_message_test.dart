import 'dart:convert';

import 'package:bokforing/app/activation_service.dart';
import 'package:bokforing/app/pin_lock.dart';
import 'package:bokforing/data/activation_cloud.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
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
  sqfliteFfiInit();
  var text = 'Hej';
  var refuse = false;
  var calls = 0;
  String? toAll;

  final client = MockClient((req) async {
    calls++;
    final url = req.url.toString();
    if (url.contains('securetoken')) {
      return http.Response(jsonEncode({'id_token': 't', 'expires_in': '3600', 'refresh_token': 'r', 'user_id': 'u'}), 200);
    }
    if (req.method == 'PATCH') {
      expect(url, contains('updateMask.fieldPaths=message&currentDocument.updateTime='));
      if (refuse) return http.Response('{}', 403);
      text = '';
      return http.Response('{}', 200);
    }
    if (url.endsWith('broadcast/all')) {
      return toAll == null
          ? http.Response('{}', 404)
          : http.Response(jsonEncode({'updateTime': toAll, 'fields': {'message': {'stringValue': 'Till alla'}}}), 200);
    }
    return http.Response(
        jsonEncode([
          {
            'document': {
              'name': 'projects/p/databases/(default)/documents/requests/a',
              'updateTime': '2026-12-28T10:00:00Z',
              'fields': {'message': {'stringValue': text}},
            }
          }
        ]),
        200);
  });

  Future<ActivationService> service(_Mem store) async => ActivationService(
      Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath)),
      ActivationCloud(store, client: client, now: () => DateTime.utc(2026, 12, 28)));

  test('a phone that never ordered asks nothing', () async {
    calls = 0;
    expect(await (await service(_Mem())).messages(), isEmpty);
    expect(calls, 0);
  });

  test('a message to all shows once, again when rewritten, never after 30 days', () async {
    final s = await service(_Mem()..m['cloud_refresh'] = 'r');
    text = '';
    toAll = '2026-12-27T10:00:00Z';
    await s.dismiss((await s.messages()).single);
    expect(await s.messages(), isEmpty);
    toAll = '2026-12-27T11:00:00Z';
    expect((await s.messages()).single.text, 'Till alla');
    toAll = '2026-11-01T10:00:00Z';
    expect(await s.messages(), isEmpty);
    toAll = null;
    text = 'Hej';
  });

  test('a closed message is emptied, or kept quiet until it can be', () async {
    final s = await service(_Mem()..m['cloud_refresh'] = 'r');
    refuse = true;
    final m = (await s.messages()).single;
    expect(m.text, 'Hej');
    await s.dismiss(m);
    expect(await s.messages(), isEmpty);
    text = 'Nytt';
    expect((await s.messages()).single.text, 'Nytt');
    refuse = false;
    await s.dismiss((await s.messages()).single);
    expect(text, '');
  });
}
