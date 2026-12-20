import 'package:bokforing/ui/widgets/fields.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a return amount gets its minus while typing', () {
    String type(String old, String next) => MinusFormatter()
        .formatEditUpdate(TextEditingValue(text: old), TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length)))
        .text;
    expect(type('', '5'), '-5');
    expect(type('-5', '-50'), '-50');
    expect(type('', '-5'), '-5');
    expect(type('-5', '-'), '');
  });
}
