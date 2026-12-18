import 'package:bokforing/ui/widgets/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a screen reader hears the name above the box on the box itself', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PlainField(controller: TextEditingController(), label: 'Leverantör'))));
    final node = t.getSemantics(find.byType(EditableText));
    expect(node.label, contains('Leverantör'));
    expect(node.getSemanticsData().flagsCollection.isTextField, isTrue);
    handle.dispose();
  });
}
