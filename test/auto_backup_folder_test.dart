import 'package:bokforing/export/auto_backup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a Quee folder is made inside the picked one, never Quee/Quee', () {
    expect(AutoBackup.subfolder('Documents'), ['Quee']);
    expect(AutoBackup.subfolder('Quee'), isEmpty);
    expect(AutoBackup.subfolder('quee'), isEmpty);
  });
}
