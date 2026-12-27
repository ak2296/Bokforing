import 'dart:io';

import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A database file as an earlier release left it: made by the current code, then taken
/// back to version 13 (no tax payments, no post code and city) with the data kept.
Future<String> oldDatabase(Directory dir) async {
  final path = '${dir.path}/old.db';
  final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
  final repo = Repository(db);
  await repo.saveProfile(const BusinessProfile(name: 'Exempel AB', orgNumber: '556000-0167', address: 'Storgatan 1'));
  await repo.setSetting('agi_contact', 'kept');
  await db.execute('DROP TABLE tax_payments');
  await db.execute('DROP TABLE sales_invoices');
  await db.execute('ALTER TABLE business_profile DROP COLUMN post_code');
  await db.execute('ALTER TABLE business_profile DROP COLUMN city');
  await db.execute('ALTER TABLE business_profile DROP COLUMN email');
  await db.execute('ALTER TABLE payslips DROP COLUMN pay_method');
  await db.execute('ALTER TABLE payslips DROP COLUMN pay_split');
  await db.execute('ALTER TABLE payslips DROP COLUMN details');
  await db.execute('ALTER TABLE invoices DROP COLUMN eu_purchase');
  await db.execute('ALTER TABLE invoices DROP COLUMN fx_note');
  await db.execute('ALTER TABLE invoices DROP COLUMN paid_on_paper');
  await db.execute('PRAGMA user_version = 13');
  await db.close();
  return path;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('a version 13 database upgrades: new table and columns, old data kept', () async {
    final dir = Directory.systemTemp.createTempSync('quee-db-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await oldDatabase(dir);

    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    final repo = Repository(db);
    expect(await db.getVersion(), AppDatabase.version);

    final profile = await repo.profile();
    expect((profile.name, profile.orgNumber, profile.address), ('Exempel AB', '556000-0167', 'Storgatan 1'));
    expect((profile.postCode, profile.city), ('', ''));
    expect(await repo.setting('agi_contact'), 'kept');

    // The new parts work on the upgraded file.
    await repo.saveProfile(profile.copyWith(postCode: '123 45', city: 'Skattstad'));
    expect((await repo.profile()).postLine, '123 45 Skattstad');
    await repo.saveTaxPayment(const TaxPayment(kind: TaxPayment.agi, tag: '2026-11', paidDate: '2026-12-14', amount: Money(100000)));
    expect((await repo.taxPayment(TaxPayment.agi, '2026-11'))?.amount, const Money(100000));
    await repo.saveSalesInvoice(const SalesInvoice(invoiceDate: '2026-12-01', customer: 'Kund AB', total: Money(125000), meta: RecordMeta(source: RecordSource.manual)));
    expect((await repo.salesInvoicesBetween('2026-12-01', '2026-12-31')).single.total, const Money(125000));
    await repo.savePayslip(const Payslip(
        payoutDate: '2026-12-01', gross: Money(100000), employerFee: Money(31420), tax: Money(30000),
        details: {'anstnr': '12', 'skattesats': '30', 'arbetad': '160'}, meta: RecordMeta(source: RecordSource.manual)));
    expect((await repo.payslipsBetween('2026-12-01', '2026-12-31')).single.details, {'anstnr': '12', 'skattesats': '30'});
    await db.close();
  });

  test('opening an upgraded database again changes nothing', () async {
    final dir = Directory.systemTemp.createTempSync('quee-db-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await oldDatabase(dir);
    final first = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    await Repository(first).saveTaxPayment(const TaxPayment(kind: TaxPayment.moms, tag: '2026-K4', paidDate: '2026-12-10', amount: Money(5000)));
    await first.close();
    final again = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    expect((await Repository(again).taxPaymentsOf(TaxPayment.moms)).keys, ['2026-K4']);
    await again.close();
  });

  test('a fresh database has the same shape as an upgraded one', () async {
    final fresh = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    Future<Set<String>> columns(String table) async => {for (final r in await fresh.rawQuery('PRAGMA table_info($table)')) '${r['name']}'};
    expect(await columns('business_profile'), containsAll(['post_code', 'city', 'email']));
    expect(await columns('tax_payments'), containsAll(['kind', 'period_tag', 'paid_date', 'amount_ore', 'tax_ore']));
    await fresh.close();
  });
}
