import 'package:bokforing/domain/z_field_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fields = [(name: 'Drycka', categoryId: 2), (name: 'Mat', categoryId: 1)];

  test('a badly read row takes the name of the closest field counted the same way', () {
    expect(zFieldName('Drycku', 2, fields), 'Drycka');
    expect(zFieldName('Drycka', 2, fields), 'Drycka');
    // Counted as something else, too far off, or not counted: the read word stays.
    expect(zFieldName('Drycku', 1, fields), isNull);
    expect(zFieldName('Konfektyr', 2, fields), isNull);
    expect(zFieldName('Drycku', null, fields), isNull);
  });
}
