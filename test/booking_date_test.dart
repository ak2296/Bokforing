import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';

Invoice _bill({bool paid = false, String? paidDate, bool onPaper = false}) => Invoice(
    invoiceDate: '2026-10-01',
    dueDate: '2026-10-30',
    supplier: 'Leverantör',
    total: const Money(10000),
    vatTotal: Money.zero,
    paid: paid,
    paidDate: paidDate,
    paidOnPaper: onPaper,
    meta: const RecordMeta(source: RecordSource.manual));

void main() {
  test('a payment typed after the due date is not one written on the paper', () {
    bool on(String paid) => Invoice.writtenOnPaper(paid, date: '2026-10-01', due: '2026-10-30');
    expect(on('2026-11-03'), isFalse);
    expect(on('2026-10-25'), isTrue);
  });

  test('a payment date on the paper counts, one marked later does not', () {
    expect(_bill().bookingDate, '2026-10-30');
    expect(_bill(paid: true, paidDate: '2026-10-25', onPaper: true).bookingDate, '2026-10-25');
    expect(_bill(paid: true, paidDate: '2026-11-03').bookingDate, '2026-10-30');
  });
}
