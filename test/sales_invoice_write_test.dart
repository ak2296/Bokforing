// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:bokforing/app/app_controller.dart';
import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/pay_method.dart';
import 'package:bokforing/export/sie_export.dart';
import 'package:bokforing/ui/review/sales_invoice_review_page.dart';
import 'package:bokforing/ui/theme.dart';
import 'package:bokforing/ui/widgets/fields.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Picker extends Fake with MockPlatformInterfaceMixin implements FilePickerPlatform {
  int saved = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName != #saveFile) return super.noSuchMethod(i);
    final bytes = i.namedArguments[#bytes] as Uint8List?;
    if (bytes != null && bytes.isNotEmpty) saved++;
    return Future<Uri?>.value(Uri.file('faktura.pdf'));
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets('writing an invoice and saving it twice books one sale', (t) async {
    t.view.physicalSize = const Size(412, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // The test font is far wider than the app's, so the real one is loaded.
    await t.runAsync(() async {
      for (final family in ['Inter', 'Roboto']) {
        final l = FontLoader(family);
        for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
          l.addFont(Future.value(ByteData.view(File('assets/fonts/Inter-$w.otf').readAsBytesSync().buffer)));
        }
        await l.load();
      }
    });
    final picker = _Picker();
    FilePickerPlatform.instance = picker;
    final repo = (await t.runAsync(() async {
      final r = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
      await r.saveProfile(const BusinessProfile(name: 'Ditt Företag AB', orgNumber: '556000-0000', address: 'Exempelgatan 1'));
      await r.startTrial('2999-01-01', 'Ditt Företag AB', '556000-0000');
      return r;
    }))!;
    await t.pumpWidget(AppScope(
        controller: AppController(repo), child: MaterialApp(theme: AppTheme.light(), home: const SalesInvoiceReviewPage())));
    Finder field(String label) =>
        find.descendant(of: find.widgetWithText(LabeledField, label), matching: find.byType(EditableText));
    Future<void> settle() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await t.pumpAndSettle();
    }

    await settle();
    await t.tap(find.text('Gör fakturan i Quee'));
    await t.pumpAndSettle();
    await t.enterText(field('Kund'), 'Kundbolaget AB');
    await t.enterText(field('Förfallodatum'), '2027-01-26');
    await t.enterText(field('Kundens adress'), 'Kundvägen 5');
    await t.enterText(field('Rad 1: vad säljer du?'), 'Catering');
    await t.enterText(field('Pris per st, utan moms'), '1000');
    await t.enterText(field('Ditt momsregistreringsnummer'), 'SE556000000001');
    await t.enterText(field('Ditt bankgiro'), '123-4567');
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await t.runAsync(() async {
        await t.ensureVisible(find.text('PDF'));
        await t.pump();
        await t.tap(find.text('PDF'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await t.pumpAndSettle();
    }
    expect(picker.saved, 2);
    final all = (await t.runAsync(() => repo.salesInvoicesBetween('2000-01-01', '2999-12-31')))!;
    expect(all.single.total, Money.kr(1250));
    expect(all.single.invoiceNumber, endsWith('-001'));
    expect(all.single.paper, contains('Catering'));

    // Betald shows the betalsätt, and the sale keeps a cash and card split.
    await t.ensureVisible(find.text('Betald'));
    await t.tap(find.text('Betald'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Dela upp betalningen'));
    await t.tap(find.text('Dela upp betalningen'));
    await t.pumpAndSettle();
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '0,00'), '500');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.ensureVisible(find.text('PDF'));
      await t.pump();
      await t.tap(find.text('PDF'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await t.pumpAndSettle();
    final paid = (await t.runAsync(() => repo.salesInvoicesBetween('2000-01-01', '2999-12-31')))!.single;
    expect(paid.paid, isTrue);
    expect(paid.parts.map((p) => (p.method, p.amount)), [(PayMethod.cash, Money.kr(500)), (PayMethod.bank, Money.kr(750))]);
    final sie = SieExport.build(
        profile: const BusinessProfile(name: 'Ditt Företag AB'),
        fromIso: '2000-01-01',
        toIso: '2999-12-31',
        yearStartIso: '2000-01-01',
        yearEndIso: '2999-12-31',
        sales: [],
        invoices: [],
        billed: [paid]);
    expect(sie, allOf(contains('#TRANS 1910 {} 500.00'), contains('#TRANS 1930 {} 750.00')));

    // The same form reused for another customer asks, and books a second sale.
    await t.enterText(field('Kund'), 'Annan AB');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.ensureVisible(find.text('PDF'));
      await t.pump();
      await t.tap(find.text('PDF'));
      await Future<void>.delayed(const Duration(seconds: 1));
      await t.pump();
      await t.tap(find.text('Ny faktura'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await t.pumpAndSettle();
    final two = (await t.runAsync(() => repo.salesInvoicesBetween('2000-01-01', '2999-12-31')))!;
    expect(two.map((s) => s.invoiceNumber.split('-').last), ['001', '002']);
  });
}
