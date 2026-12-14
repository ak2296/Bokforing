import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One scan as a zip file the owner saves on the phone and sends to us when the
/// app reads a paper wrong: the photos, the text the phone read, and the rows with
/// their positions on the page (one-photo scans only), plus the build that read it.
/// A Z-report also takes the categories and rules, which decide what a row counts as.
/// Nothing is sent by the app itself.
Uint8List buildScanDebugZip({
  required Map<String, Uint8List> images,
  required String ocrText,
  String? ocrJson,
  Map<String, Object?>? settings,
  required String kind,
  required int build,
  required DateTime created,
}) {
  final archive = Archive();
  void add(String name, List<int> bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes));
  images.forEach(add);
  add('avlast-text.txt', utf8.encode(ocrText));
  if (ocrJson != null) add('rader-med-positioner.json', utf8.encode(ocrJson));
  if (settings != null) add('installningar.json', utf8.encode(jsonEncode(settings)));
  add('info.json', utf8.encode(jsonEncode({'kind': kind, 'build': build, 'created': created.toIso8601String()})));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
