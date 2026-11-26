import 'package:bokforing/domain/ocr_models.dart';
import 'package:bokforing/domain/text_merge.dart';
import 'package:bokforing/domain/z_report_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? z(String read, List<String> history) => ZReportParser.zFromHistory(read, history);

  test('a 2 becomes a Z only when earlier reports prove it', () {
    expect(z('21-208', ['Z1-207', 'Z1-206']), 'Z1-208');
    expect(z('21-207', ['Z1-207']), 'Z1-207', reason: 'the same report scanned again');
    expect(z('2l-208', ['Z1-207']), 'Z1-208');
    expect(z('23-16', ['Z3-15']), 'Z3-16');
  });

  test('without proof nothing is changed', () {
    expect(z('21-208', const []), isNull);
    expect(z('24-118', ['Z1-207']), isNull, reason: 'another prefix');
    expect(z('21-300', ['Z1-207']), isNull, reason: 'does not follow on');
    expect(z('21-206', ['Z1-207']), isNull, reason: 'an earlier number');
    expect(z('21-208', ['21-207', 'Z1-100']), isNull, reason: 'the owner keeps this till as numbers');
    expect(z('Z1-208', ['Z1-207']), isNull);
  });

  test('the parser suggests the learned number and says why', () {
    final d = const ZReportParser([], zHistory: ['Z1-207']).parse(OcrResult.fromPlainText('Z-RAPPORT\nRapport 21-208'));
    expect(d.zNumber.value, 'Z1-208');
    expect(d.notes.join(' '), contains('föreslås som Z1-208'));
  });

  test('parts of a paper: a second reading of one photo is kept only when the whole reads better', () {
    OcrResult t(String s) => OcrResult.fromPlainText(s);
    // Doubts: how many rows still hold a question mark.
    int doubts(String s) => '?'.allMatches(s).length;
    String parse(OcrResult r) => r.rows().map((x) => x.text).join('|');
    final result = TextMerge.bestPages(
      [t('Alfa 1\nBeta ?'), t('Gamma ?\nDelta 4')],
      [
        [t('Alfa 1\nBeta 2')],
        [t('Gamma ??\nDelta ?')],
      ],
      parse,
      doubts,
    );
    expect(result.$2, contains('Beta 2'));
    expect(result.$2, contains('Gamma ?'));
    expect(result.$2, contains('Delta 4'));
  });
}
