import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The layers of lib/ may only depend downwards. A move that breaks this fails here,
/// not later in a screen (see dokument/projekt/08-architecture-review.md).
const _forbidden = {
  'domain': {'ui', 'data', 'app', 'export', 'notify', 'ocr', 'imaging', 'ai'},
  'data': {'ui'},
  'export': {'ui'},
  'imaging': {'ui'},
  'ocr': {'ui'},
};

/// The internal imports of every file in lib/, as (from, to) paths under lib/.
List<(String, String)> _imports() {
  final lib = Directory('lib').absolute;
  final out = <(String, String)>[];
  final directive = RegExp(r'''^\s*(?:import|export)\s+'([^']+)'\s*''', multiLine: true);
  for (final f in lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final from = f.absolute.path.substring(lib.path.length + 1).replaceAll(r'\', '/');
    for (final m in directive.allMatches(f.readAsStringSync())) {
      final uri = m[1]!;
      if (uri.startsWith('dart:') || (uri.startsWith('package:') && !uri.startsWith('package:bokforing/'))) continue;
      final to = uri.startsWith('package:bokforing/')
          ? uri.substring('package:bokforing/'.length)
          : Uri.parse('file:///$from').resolve(uri).path.substring(1);
      out.add((from, to));
    }
  }
  return out;
}

String _layer(String path) => path.contains('/') ? path.split('/').first : '';

void main() {
  test('no layer imports a layer above it', () {
    final wrong = [
      for (final (from, to) in _imports())
        if (_forbidden[_layer(from)]?.contains(_layer(to)) ?? false) '$from -> $to'
    ];
    expect(wrong, isEmpty);
  });

  test('domain code does not use Flutter', () {
    final lib = Directory('lib/domain');
    final flutter = [
      for (final f in lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        if (f.readAsStringSync().contains("import 'package:flutter/")) f.path
    ];
    expect(flutter, isEmpty);
  });

  test('the import check sees the files', () {
    expect(_imports().length, greaterThan(500));
  });
}
