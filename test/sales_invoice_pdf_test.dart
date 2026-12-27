import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/vat.dart';
import 'package:bokforing/export/sales_invoice_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the OCR number has a length digit and a mod 10 check digit', () {
    expect(ocrReference('2026-014'), '2026014' '9' '${_check('20260149')}');
    expect(ocrReference(''), '');
  });

  test('moms is counted on the sum of each rate', () {
    const paper = InvoicePaper(number: '1', date: '2026-12-27', due: '2027-01-26', customer: 'Kund', rows: [
      InvoiceRow('A', 24, Money(39500), VatRate.twelve),
      InvoiceRow('B', 6.5, Money(45000), VatRate.twentyFive),
      InvoiceRow('C', 1, Money(120000), VatRate.twentyFive),
    ]);
    expect(paper.total, const Money(1577385));
  });

  test('a message of one\'s own is kept with the paper', () {
    const paper = InvoicePaper(number: '1', date: '2026-01-01', due: '2026-01-31', customer: 'A', message: 'Julbord A', rows: []);
    expect(InvoicePaper.fromJson(paper.toJson()).message, 'Julbord A');
  });
}

/// The check digit that makes the whole number pass Luhn.
int _check(String body) => [for (var c = 0; c < 10; c++) c].firstWhere((c) {
      final all = '$body$c';
      var sum = 0;
      for (var i = 0; i < all.length; i++) {
        var d = int.parse(all[all.length - 1 - i]) * (i.isOdd ? 2 : 1);
        sum += d > 9 ? d - 9 : d;
      }
      return sum % 10 == 0;
    });
