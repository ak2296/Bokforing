import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/ui/review/payslip_review_page.dart';
import 'package:bokforing/ui/theme.dart';
import 'package:bokforing/ui/widgets/fields.dart';
import 'package:bokforing/ui/app_icons.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Picker extends Fake with MockPlatformInterfaceMixin implements FilePickerPlatform {
  int saved = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #saveFile) {
      saved++;
      return Future<String?>.value('lonebesked.pdf');
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets('saving the file twice books the payslip once', (t) async {
    t.view.physicalSize = const Size(412, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final picker = _Picker();
    FilePickerPlatform.instance = picker;
    final repo = (await t.runAsync(() async =>
        Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath))))!;
    await t.runAsync(() => repo.startTrial('2999-01-01', '', ''));
    await t.pumpWidget(AppScope(
        controller: AppController(repo), child: MaterialApp(theme: AppTheme.light(), home: const PayslipReviewPage())));
    Finder field(String label) => find.descendant(
        of: find.widgetWithText(LabeledField, label), matching: find.byType(TextFormField));
    await t.enterText(field('Bruttolön'), '10000');
    await t.enterText(find.byKey(const ValueKey('skattesats')), '30');
    await t.tap(find.text('För utskrift / fil (frivilligt)'));
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await t.runAsync(() async {
        await t.ensureVisible(find.byIcon(AppIcons.save).last);
        await t.pump();
        await t.tap(find.text('PDF'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await t.pumpAndSettle();
    }
    expect(picker.saved, 2);
    final all = await t.runAsync(() => repo.payslipsBetween('2000-01-01', '2999-12-31'));
    expect(all, hasLength(1));

    // The same form reused for another person asks first, and books a second one.
    await t.enterText(field('Anställd'), 'Erik Exempel');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.ensureVisible(find.byIcon(AppIcons.save).last);
      await t.pump();
      await t.tap(find.text('PDF'));
      await Future<void>.delayed(const Duration(seconds: 1));
      await t.pump();
      await t.pumpAndSettle();
      await t.tap(find.text('Nytt'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await t.pumpAndSettle();
    expect(await t.runAsync(() => repo.payslipsBetween('2000-01-01', '2999-12-31')), hasLength(2));
  });
}
