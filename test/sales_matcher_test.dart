import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/sales_matcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

SalesInvoice _sale(int id, {String date = '2026-11-01', String number = 'F-1001', String ocr = '', String customer = 'Exempelbutiken AB', int ore = 125000, String? paid}) =>
    SalesInvoice(id: id, invoiceDate: date, invoiceNumber: number, ocr: ocr, customer: customer, total: Money(ore), paidDate: paid, meta: const RecordMeta(source: RecordSource.manual));

BankRow _in(String date, String text, [int ore = 125000]) => BankRow(date: date, text: text, amount: Money(ore));

void main() {
  test('OCR, invoice number or name, to the öre', () {
    final open = [_sale(1, number: 'F-1001', ocr: '10017')];
    for (final text in ['10017', 'betalning f-1001', 'EXEMPELBUTIKEN']) {
      expect(SalesMatcher.match([_in('2026-11-20', text)], open).single.sure, isTrue, reason: text);
    }
    expect(SalesMatcher.match([_in('2026-11-20', 'okand')], open).single.sure, isFalse);
    expect(SalesMatcher.match([_in('2026-11-20', '10017', 124999)], open), isEmpty);
    expect(SalesMatcher.match([_in('2026-10-31', '10017')], open), isEmpty, reason: 'before the invoice date');
    expect(SalesMatcher.match([_in('2026-11-20', '10017', -125000)], [_sale(1, ore: -125000)]), isEmpty, reason: 'kreditfaktura');
  });

  test('with equal amounts the oldest is proposed, unticked, unless a number says otherwise', () {
    final open = [_sale(2, date: '2026-12-01', number: 'F-1002'), _sale(1)];
    final byName = SalesMatcher.match([_in('2026-12-20', 'Exempelbutiken')], open).single;
    expect((byName.invoice.id, byName.sure, byName.note != null), (1, false, true));
    final byNumber = SalesMatcher.match([_in('2026-12-20', 'F-1002')], open).single;
    expect((byNumber.invoice.id, byNumber.sure), (2, true));
  });

  test('reading the same file again does not pay the next invoice', () {
    final sales = [_sale(1, paid: '2026-11-30'), _sale(2, date: '2026-11-15', number: 'F-1002')];
    expect(SalesMatcher.match([_in('2026-11-30', 'Exempelbutiken')], sales), isEmpty);
  });

  test('marking paid changes only the paid date', () async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    final repo = Repository(db);
    final id = await repo.saveSalesInvoice(const SalesInvoice(
        invoiceDate: '2026-11-01', customer: 'Exempelbutiken AB', invoiceNumber: 'F-1001', ocr: '10017', total: Money(125000), meta: RecordMeta(source: RecordSource.ocr)));
    await repo.setSalesInvoicePaid(id, '2026-11-20');
    final s = (await repo.salesInvoice(id))!;
    expect((s.paidDate, s.ocr, s.total.ore, s.meta.manuallyEdited), ('2026-11-20', '10017', 125000, false));
    await db.close();
  });
}
