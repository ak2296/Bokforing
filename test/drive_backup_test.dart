import 'dart:convert';
import 'dart:typed_data';

import 'package:bokforing/export/drive_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A tiny Drive: one folder list and one file list.
MockClient _drive(List<String> log, {bool hasFolder = true, List<String> files = const []}) => MockClient((r) async {
      final q = r.url.queryParameters['q'];
      log.add('${r.method} ${q != null ? (q.startsWith("name=") ? 'folders' : 'files') : r.url.path}');
      expect(r.headers['authorization'], 'Bearer t');
      if (q != null) {
        final names = q.startsWith('name=') ? [if (hasFolder) 'Quee'] : files;
        return http.Response(jsonEncode({'files': [for (final n in names) {'id': 'id-$n', 'name': n}]}), 200);
      }
      return http.Response(jsonEncode({'id': 'new'}), 200);
    });

void main() {
  final ours = RegExp(r'^quee_\d{4}-\d{2}-\d{2}\.bkp$');
  Future<Set<String>> save(MockClient c, String name, [List<String> mine = const []]) => DriveBackup(client: c, token: () async => 't')
      .save(name, Uint8List.fromList([1, 2, 3]), keep: 3, ours: ours, mine: {for (final n in mine) 'id-$n'});

  test('makes the folder, uploads, and keeps the three newest of its own files', () async {
    final log = <String>[];
    final old = ['quee_2026-01-01.bkp', 'quee_2026-01-02.bkp', 'quee_2026-01-03.bkp'];
    final ids = await save(_drive(log, hasFolder: false, files: [...old, 'note.txt']), 'quee_2026-01-04.bkp', old);
    expect(ids, {'new', 'id-quee_2026-01-03.bkp', 'id-quee_2026-01-02.bkp'});
    expect(log, [
      'GET folders',
      'POST /drive/v3/files',
      'GET files',
      'POST /upload/drive/v3/files',
      'DELETE /drive/v3/files/id-quee_2026-01-01.bkp',
    ]);
  });

  test("replaces today's file", () async {
    final log = <String>[];
    await save(_drive(log, files: ['quee_2026-01-04.bkp']), 'quee_2026-01-04.bkp', ['quee_2026-01-04.bkp']);
    expect(log, ['GET folders', 'GET files', 'PATCH /upload/drive/v3/files/id-quee_2026-01-04.bkp']);
  });

  test("a new phone never replaces or removes the old phone's copies", () async {
    final log = <String>[];
    await save(_drive(log, files: [for (var d = 1; d <= 4; d++) 'quee_2026-01-0$d.bkp']), 'quee_2026-01-04.bkp');
    expect(log, ['GET folders', 'GET files', 'POST /upload/drive/v3/files']);
  });

  test('without access it asks for a new connection', () async {
    final drive = DriveBackup(client: _drive([]), token: () async => null);
    expect(drive.save('a', Uint8List(0), keep: 3, ours: ours, mine: {}), throwsA(anything));
  });
}
