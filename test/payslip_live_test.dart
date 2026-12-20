import 'package:bokforing/domain/money.dart';
import 'package:bokforing/ui/review/payslip_review_page.dart';
import 'package:bokforing/ui/theme.dart';
import 'package:bokforing/ui/widgets/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the summary follows every amount as it is typed', (t) async {
    t.view.physicalSize = const Size(412, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const PayslipReviewPage()));
    Finder field(String label) => find.descendant(
        of: find.widgetWithText(LabeledField, label), matching: find.byType(TextFormField));
    Future<void> type(String label, String text) async {
      await t.enterText(field(label), text);
      await t.pump();
    }

    String kr(int ore) => Money(ore).format();

    await type('Bruttolön', '1');
    expect(find.text(kr(131)), findsOneWidget, reason: 'cost after the first digit');
    await type('Bruttolön', '10000');
    expect(find.text(kr(1314200)), findsOneWidget);
    expect(find.text(kr(1000000)), findsOneWidget, reason: 'paid out before any tax is typed');
    await t.enterText(find.byKey(const ValueKey('skattesats')), '30');
    await t.pump();
    expect(find.text('Skatt: ${kr(300000)}'), findsOneWidget);
    expect(find.text(kr(700000)), findsOneWidget);
    await t.tap(find.widgetWithText(InkWell, 'kr'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('skattebelopp')), '3000');
    await t.pump();
    expect(find.text(kr(700000)), findsOneWidget);
    await type('Arbetsgivaravgift', '1000');
    expect(find.text(kr(1100000)), findsOneWidget);
    expect(find.text('Arbetsgivaravgift att betala till Skatteverket'), findsOneWidget);
    expect(find.text(kr(100000)), findsOneWidget);

    // The print-only card starts closed.
    expect(find.text('Anställningsnummer'), findsNothing);
    await t.tap(find.text('För utskrift / fil (frivilligt)'));
    await t.pumpAndSettle();
    expect(find.text('Anställningsnummer'), findsOneWidget);
  });
}
