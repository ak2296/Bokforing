import 'package:bokforing/ui/widgets/ledger_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only the month itself opens the picker; the sides step a month', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: MonthPill(
              title: 'December 2026',
              onPrevious: () => taps.add('previous'),
              onNext: () => taps.add('next'),
              onTitle: (_) => taps.add('picker'),
            ),
          ),
        ),
      ),
    ));
    final pill = tester.getRect(find.byType(MonthPill));
    await tester.tapAt(Offset(pill.left + 50, pill.center.dy));
    await tester.tap(find.text('December 2026'));
    await tester.tapAt(Offset(pill.right - 50, pill.center.dy));
    expect(taps, ['previous', 'picker', 'next']);
  });
}
