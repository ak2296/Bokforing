import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show compute;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../domain/ocr_models.dart';
import '../imaging/preprocess.dart';

/// On-device text recognition with ML Kit's bundled Latin model (offline).
class OcrService {
  final TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// Reads [path]. A paper photographed sideways or upside down is turned and
  /// read again; the file is replaced when that reads better, so the review
  /// screen also shows it upright.
  Future<OcrResult> recognizeFile(String path, {int width = 0, int height = 0}) async {
    final first = await _read(path, width, height);
    final upsideDown = !first.looksSideways && first.looksUpsideDown;
    if (!first.looksSideways && !upsideDown) return first;
    final original = await File(path).readAsBytes();
    final turns = <(OcrResult, List<int>)>[];
    for (final degrees in upsideDown ? const [180] : const [90, 270]) {
      final turned = await compute(rotateJpeg, PreprocessRotate(original, degrees));
      final tmp = '$path.$degrees.jpg';
      await File(tmp).writeAsBytes(turned);
      turns.add((await _read(tmp, width, height), turned));
      await File(tmp).delete();
    }
    final pick = pickTurn(first, [for (final t in turns) t.$1], upsideDown: upsideDown);
    if (pick == null) return first;
    await File(path).writeAsBytes(turns[pick].$2);
    return turns[pick].$1;
  }

  /// Which turned reading to keep, or null for none. Upside down, the same text is read
  /// either way; it must now run the right way round without losing much of it. Sideways
  /// (a photo taken in landscape), both quarter turns read well, since the text recogniser
  /// also reads text that stands on its head: the one that is not upside down wins, so the
  /// page is not left standing on its head.
  static int? pickTurn(OcrResult first, List<OcrResult> turned, {required bool upsideDown}) {
    if (upsideDown) {
      final r = turned.first;
      return !r.looksUpsideDown && r.uprightLetters >= first.uprightLetters * 0.8 ? 0 : null;
    }
    final ok = [
      for (var i = 0; i < turned.length; i++)
        if (turned[i].uprightLetters > first.uprightLetters * 1.5) i
    ];
    if (ok.isEmpty) return null;
    final upright = ok.where((i) => !turned[i].looksUpsideDown).toList();
    final from = upright.isNotEmpty ? upright : ok;
    from.sort((a, b) => turned[b].uprightLetters.compareTo(turned[a].uprightLetters));
    return from.first;
  }

  /// A second, slower reading for a page that came out tilted: the photo is
  /// turned by [degrees] in both directions (the sign ML Kit uses is not
  /// documented) and read again. Returns both readings; the caller keeps the
  /// one that reads best. The file itself is not changed.
  Future<List<OcrResult>> recognizeStraightened(String path, double degrees, {int width = 0, int height = 0}) async {
    final original = await File(path).readAsBytes();
    final out = <OcrResult>[];
    for (final d in [degrees, -degrees]) {
      final turned = await compute(rotateJpeg, PreprocessRotate(original, d));
      final tmp = '$path.tilt${d < 0 ? 'm' : 'p'}.jpg';
      await File(tmp).writeAsBytes(turned);
      try {
        out.add(await _read(tmp, width, height));
      } finally {
        await File(tmp).delete();
      }
    }
    return out;
  }

  /// A second reading of small print: the photo is enlarged [factor] times and
  /// read again. The file itself is not changed.
  Future<OcrResult?> recognizeEnlarged(String path, {double factor = 2.0}) async {
    final original = await File(path).readAsBytes();
    final bigger = await compute(scaleJpeg, PreprocessScale(original, factor));
    if (identical(bigger, original) || bigger.length == original.length) return null;
    final tmp = '$path.big.jpg';
    await File(tmp).writeAsBytes(bigger);
    try {
      return await _read(tmp, 0, 0);
    } finally {
      await File(tmp).delete();
    }
  }

  Future<OcrResult> _read(String path, int width, int height) async {
    final recognized = await _recognizer.processImage(InputImage.fromFilePath(path));
    OcrBox box(Rect r) => OcrBox(r.left, r.top, r.right, r.bottom);
    return OcrResult(
      text: recognized.text,
      imageWidth: width,
      imageHeight: height,
      blocks: [
        for (final b in recognized.blocks)
          OcrBlock(b.text, box(b.boundingBox), [
            for (final l in b.lines)
              OcrLine(
                l.text,
                box(l.boundingBox),
                confidence: l.confidence,
                angle: l.angle,
                words: [
                  for (final e in l.elements) OcrElement(e.text, box(e.boundingBox), confidence: e.confidence),
                ],
              ),
          ]),
      ],
    );
  }

  Future<void> close() => _recognizer.close();
}
