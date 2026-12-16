import 'package:bokforing/ui/widgets/adaptive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<bool> tabletAt(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    late bool r;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      r = isTablet(c);
      return const SizedBox();
    })));
    return r;
  }

  testWidgets('a tablet is 600 dp on the shortest side; a phone never is, also sideways', (t) async {
    expect(await tabletAt(t, const Size(412, 915)), isFalse);
    expect(await tabletAt(t, const Size(915, 412)), isFalse);
    expect(await tabletAt(t, const Size(1280, 800)), isTrue);
    expect(await tabletAt(t, const Size(800, 1280)), isTrue);
  });

  testWidgets('AdaptiveList: one list on a phone, two columns on a wide tablet', (t) async {
    Future<int> lists(Size size) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: AdaptiveList(left: [Text('a')], right: [Text('b')]))));
      return find.byType(ListView).evaluate().length;
    }

    expect(await lists(const Size(915, 412)), 1);
    expect(await lists(const Size(800, 1280)), 1);
    expect(await lists(const Size(1280, 800)), 2);
  });
}
