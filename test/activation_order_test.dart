import 'dart:convert';

import 'package:bokforing/app/activation_service.dart';
import 'package:bokforing/app/pin_lock.dart';
import 'package:bokforing/app/settings_keys.dart';
import 'package:bokforing/data/activation_cloud.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/company_pair.dart';
import 'package:bokforing/domain/license.dart';
import 'package:bokforing/domain/models.dart';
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

/// A stand-in for the server: records the writes and answers like Firebase.
class _Server {
  bool trialTaken = false;
  String status = 'ny';
  String code = '';

  /// What a list of this phone's own orders gives: (status, code, createdAt).
  List<(String, String, String)> own = [];
  int lists = 0;
  final writes = <Map<String, dynamic>>[];

  /// A server with the old rules: an order with address fields is refused.
  bool rejectAddress = false;

  /// Own orders as (document name, fields), returned by the list instead of [own] when set.
  List<(String, Map<String, String>)> docs = [];
  final patches = <http.Request>[];
  bool refusePatch = false;

  MockClient get client => MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('accounts:signUp')) {
          return http.Response(jsonEncode({'idToken': 't', 'refreshToken': 'r', 'expiresIn': '3600', 'localId': 'u1'}), 200);
        }
        if (url.endsWith(':commit')) {
          final w = (jsonDecode(req.body)['writes'] as List).first as Map<String, dynamic>;
          if (rejectAddress && ((w['update']['fields'] as Map?)?.containsKey('street') ?? false)) return http.Response('{}', 403);
          writes.add(w);
          if ((w['update']['name'] as String).contains('/trials/')) {
            if (trialTaken) return http.Response('{}', 409);
            return http.Response(jsonEncode({'commitTime': '2026-11-16T20:00:00Z'}), 200);
          }
          return http.Response(jsonEncode({'commitTime': '2026-11-16T20:00:00Z'}), 200);
        }
        if (req.method == 'PATCH') {
          patches.add(req);
          return http.Response('{}', refusePatch ? 403 : 200);
        }
        if (url.endsWith(':runQuery')) {
          lists++;
          if (docs.isNotEmpty) {
            return http.Response(
                jsonEncode([
                  for (final d in docs)
                    {
                      'document': {
                        'name': d.$1,
                        'fields': {for (final e in d.$2.entries) e.key: {'stringValue': e.value}},
                      }
                    }
                ]),
                200);
          }
          return http.Response(
              jsonEncode([
                for (final o in own)
                  {
                    'document': {
                      'fields': {
                        'status': {'stringValue': o.$1},
                        'code': {'stringValue': o.$2},
                        'createdAt': {'timestampValue': o.$3},
                      }
                    }
                  },
              ]),
              200);
        }
        if (url.contains('/requests/')) {
          return http.Response(
              jsonEncode({
                'fields': {'status': {'stringValue': status}, 'code': {'stringValue': code}}
              }),
              200);
        }
        if (url.contains('/trials/')) return http.Response('{}', 403);
        return http.Response('{}', 404);
      });
}

const _org = '556016-0680';

void main() {
  group('The company pair', () {
    test('capitals, spaces, dots and hyphens do not matter', () {
      expect(CompanyPair.same('Pizzeria Roma AB', '556016-0680', ' pizzeria  roma ab. ', '5560160680'), isTrue);
      expect(CompanyPair.same('Pizzeria Roma AB', _org, 'Pizzeria Roma HB', _org), isFalse);
      expect(CompanyPair.same('Pizzeria Roma AB', _org, 'Pizzeria Roma AB', '556123-4567'), isFalse);
    });

    test('only an org number with a right check digit passes', () {
      expect(CompanyPair.orgValid('556016-0680'), isTrue);
      expect(CompanyPair.orgValid('5560160680'), isTrue);
      expect(CompanyPair.orgValid('556016-0681'), isFalse);
      expect(CompanyPair.orgValid('12345'), isFalse);
      expect(CompanyPair.orgValid(''), isFalse);
    });

    test('the hash is 64 hex characters and equal for the same pair', () async {
      final h = await CompanyPair.hash('Pizzeria Roma AB', _org);
      expect(h, '1d5dd5577498f1d8d09212a7762bf7fb26452946260be5767249e8fabf6e576b');
      expect(await CompanyPair.hash('pizzeria roma ab', '5560160680'), h);
    });
  });

  group('On the phone', () {
    late Repository repo;
    late _Server server;
    late ActivationService service;
    setUp(() async {
      sqfliteFfiInit();
      repo = Repository(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath),
          now: () => DateTime(2026, 11, 16, 20));
      server = _Server();
      service = ActivationService(
          repo, ActivationCloud(_Mem(), client: server.client, now: () => DateTime.utc(2026, 11, 16, 20)));
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org, address: 'Storgatan 1', postCode: '123 45', city: 'Skattstad', email: 'info@roma.se'));
    });
    tearDown(() => repo.db.close());

    test('an order gives a one-week trial, locked to the company', () async {
      expect(await service.placeOrder(), isNull);
      var s = await repo.licenseState();
      expect(s.status, LicenseStatus.active);
      expect(s.license!.isTrial, isTrue);
      expect(s.license!.until, '2026-11-23');
      // changing the name stops the trial; putting it back starts it again
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma HB', orgNumber: _org, address: 'Storgatan 1'));
      expect((await repo.licenseState()).status, LicenseStatus.mismatch);
      await repo.saveProfile(const BusinessProfile(name: 'pizzeria roma ab', orgNumber: '5560160680'));
      expect((await repo.licenseState()).status, LicenseStatus.active);
      // the server got the order with the hash, not a second trial claim
      expect(server.writes.length, 2);
    });

    test('the order carries the address when it is filled in, and nothing when it is not', () async {
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org, address: 'Storgatan 1', postCode: '123 45', city: 'Skattstad', email: 'info@roma.se'));
      expect(await service.placeOrder(), isNull);
      final f = server.writes.firstWhere((w) => (w['update']['name'] as String).contains('/requests/'))['update']['fields'] as Map;
      expect(f['street'], {'stringValue': 'Storgatan 1'});
      expect(f['zip'], {'stringValue': '123 45'});
      expect(f['city'], {'stringValue': 'Skattstad'});
      expect(f['email'], {'stringValue': 'info@roma.se'});
      expect(f['name'], {'stringValue': 'Pizzeria Roma AB'});
    });

    test('a server with the old rules refuses the address: the order is sent again without it', () async {
      server.rejectAddress = true;
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org, address: 'Storgatan 1', postCode: '123 45', city: 'Skattstad', email: 'info@roma.se'));
      expect(await service.placeOrder(), isNull);
      final f = server.writes.firstWhere((w) => (w['update']['name'] as String).contains('/requests/'))['update']['fields'] as Map;
      expect(f.keys, isNot(contains('street')));
      expect(f['name'], {'stringValue': 'Pizzeria Roma AB'});
      expect(await repo.order(), isNotNull);
    });

    group('sending the address to orders already made', () {
      Future<void> company({String street = 'Storgatan 1'}) =>
          repo.saveProfile(BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org, address: street, postCode: '123 45', city: 'Skattstad'));

      test('an activated phone writes it to its own order, once a day and again when it changes', () async {
        server.docs = [('projects/p/databases/(default)/documents/requests/abc', {'org': _org, 'status': 'skickad'})];
        await repo.setSetting(SettingsKeys.licenseCode, 'x');
        await company();
        await service.syncAddress(now: DateTime(2026, 12, 13));
        expect(server.patches, hasLength(1));
        expect(server.patches.single.url.path, endsWith('/requests/abc'));
        expect(server.patches.single.url.query, contains('updateMask.fieldPaths=street&updateMask.fieldPaths=zip&updateMask.fieldPaths=city'));
        expect(jsonDecode(server.patches.single.body)['fields'].keys, ['street', 'zip', 'city']);
        await service.syncAddress(now: DateTime(2026, 12, 13));
        expect(server.patches, hasLength(1));
        await company(street: 'Nygatan 2');
        await service.syncAddress(now: DateTime(2026, 12, 13));
        expect(server.patches, hasLength(2));
      });

      test('a refusal is tried again', () async {
        server.docs = [('projects/p/databases/(default)/documents/requests/abc', {'org': _org})];
        server.refusePatch = true;
        await repo.setSetting(SettingsKeys.licenseCode, 'x');
        await company();
        await service.syncAddress(now: DateTime(2026, 12, 13));
        server.refusePatch = false;
        await service.syncAddress(now: DateTime(2026, 12, 13));
        expect(server.patches, hasLength(2));
      });

      test('another company, an order that already has it, and no order send nothing', () async {
        await company();
        await service.syncAddress();
        expect(server.patches, isEmpty);
        expect(server.lists, 0);
        await repo.setSetting(SettingsKeys.licenseCode, 'x');
        server.docs = [
          ('projects/p/databases/(default)/documents/requests/other', {'org': '556000-0167'}),
          ('projects/p/databases/(default)/documents/requests/done', {'org': _org, 'street': 'Storgatan 1', 'zip': '123 45', 'city': 'Skattstad'}),
        ];
        await service.syncAddress();
        expect(server.patches, isEmpty);
      });
    });

    test('without address and e-mail nothing is sent', () async {
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org, city: 'Skattstad'));
      expect(await service.placeOrder(), startsWith('Fyll i adress, postnummer, e-post under'));
      expect(server.writes, isEmpty);
    });

    test('a pair that has had its trial gets no second one', () async {
      server.trialTaken = true;
      expect(await service.placeOrder(), isNull);
      expect((await repo.licenseState()).status, LicenseStatus.missing);
      expect((await repo.order())!.name, 'Pizzeria Roma AB');
    });

    test('a missing name or a wrong org number sends nothing', () async {
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: '556016-0681'));
      expect(await service.placeOrder(), contains('Företag'));
      expect(server.writes, isEmpty);
    });

    test('a code from the owner activates the app by itself, once', () async {
      await service.placeOrder();
      expect((await service.collect()).activated, isFalse);
      server.status = 'betald';
      expect((await service.collect()).status, 'betald');
      server.status = 'skickad';
      server.code = 'hej'; // not a valid code: refused, nothing changes
      expect((await service.collect()).activated, isFalse);
      expect((await repo.order()), isNotNull);
    });
  
    test('an activated phone takes a new code with another last day, checking once a day', () async {
      // Signed with the published RFC 8032 test key (see license_test), never the owner's.
      const noEnd =
          'BOK1.dGVzdC0xfHx8._3I1GjUaz1eme1Z_ENKtXVb_DwGnZlySl96xHfglvquXe03JoNY1JuO-LjYdwZ4LyuuRs3HjTGKOZ7LN6jobCQ';
      const until2030 =
          'BOK1.QzF8RXhlbXBlbCBBQnw1NTYwMDAtMDAwMHwyMDMwLTA2LTMw.dAfuPz-FoqJivZq4hzYiLKoSLFXILS82CH1qvOKSU3lwS1aaQCAA4puykDe_V_WeOI23Mip-aGTw67FQptY5BA';
      final key = base64Url
          .encode([
            0xd7, 0x5a, 0x98, 0x01, 0x82, 0xb1, 0x0a, 0xb7, 0xd5, 0x4b, 0xfe, 0xd3, 0xc9, 0x64, 0x07, 0x3a,
            0x0e, 0xe1, 0x72, 0xf3, 0xda, 0xa6, 0x23, 0x25, 0xaf, 0x02, 0x1a, 0x68, 0xf7, 0x07, 0x51, 0x1a,
          ])
          .replaceAll('=', '');
      final checker = LicenseChecker(publicKey: key, revoked: const {});
      service = ActivationService(repo, ActivationCloud(_Mem(), client: server.client, now: () => DateTime.utc(2026, 11, 16, 20)),
          checker: checker);
      // No address, so that the only list asked for is the one for a newer code.
      await repo.saveProfile(const BusinessProfile(name: 'Pizzeria Roma AB', orgNumber: _org));
      await repo.setSetting(SettingsKeys.licenseCode, noEnd);
      server.own = [('skickad', noEnd, '2026-10-01T10:00:00Z'), ('ny', '', '2026-11-20T10:00:00Z'), ('skickad', until2030, '2026-11-01T10:00:00Z')];
      final day = DateTime(2026, 11, 16, 9);
      expect((await service.collect(now: day)).changed, isTrue);
      expect(await repo.setting(SettingsKeys.licenseCode), until2030);
      expect((await repo.licenseState(checker: checker)).license!.until, '2030-06-30');
      // Asked once a day only.
      server.own = [('skickad', noEnd, '2026-12-01T10:00:00Z')];
      expect((await service.collect(now: day)).changed, isFalse);
      expect(server.lists, 1);
      expect((await service.collect(now: day.add(const Duration(days: 1)))).changed, isTrue);
      expect(await repo.setting(SettingsKeys.licenseCode), noEnd);
    });
  });
}
