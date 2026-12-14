import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bokforing/export/scan_debug_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the debug file holds the photos, the read text, the rows and the build', () {
    final zip = buildScanDebugZip(
      images: {'bild-1.jpg': Uint8List.fromList([1, 2, 3])},
      ocrText: 'Z-RAPPORT\nAvhämtning 125,00',
      ocrJson: '{"blocks":[]}',
      settings: {'regler': [{'text': 'drycka', 'kategori': 2}]},
      kind: 'Z-rapport',
      build: 29934175,
      created: DateTime(2026, 11, 30, 15),
    );
    final files = {for (final f in ZipDecoder().decodeBytes(zip)) f.name: f.content as List<int>};
    expect(utf8.decode(files['installningar.json']!), contains('drycka'));
    expect(files['bild-1.jpg'], [1, 2, 3]);
    expect(utf8.decode(files['avlast-text.txt']!), contains('Avhämtning'));
    expect(utf8.decode(files['rader-med-positioner.json']!), '{"blocks":[]}');
    expect(jsonDecode(utf8.decode(files['info.json']!))['build'], 29934175);
  });

  test('a multi-photo scan has no positions file', () {
    final zip = buildScanDebugZip(images: {}, ocrText: 'x', kind: 'Faktura', build: 0, created: DateTime(2026));
    expect(ZipDecoder().decodeBytes(zip).map((f) => f.name), isNot(contains('rader-med-positioner.json')));
  });
}
