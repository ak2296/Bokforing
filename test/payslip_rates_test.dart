import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/payslip_rates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int fee(String pnr, [String day = '2026-10-27', int gross = 1850000]) => employerFee(Money(gross), feeAgeFor(pnr, day), day).ore;

  test('the fee follows the age, to the öre', () {
    expect(fee(''), 581270);
    expect(fee('900101-0000'), 581270);
    expect(fee('580101-0000'), 188885); // 67+ at the start of 2026
    expect(fee('19370101-0000'), 0);
    expect(fee('050101-0000'), 384985); // 21: the temporary rate
    expect(fee('050101-0000', '2026-03-27'), 581270);
    expect(fee('050101-0000', '2026-10-27', 3000000), 520250 + 157100);
  });

  test('tax from a percentage', () {
    expect(taxFor(const Money(1850050), '30')!.ore, 555015);
    expect(taxFor(const Money(1000000), '22,5 %')!.ore, 225000);
    expect(taxFor(const Money(100), 'x'), isNull);
  });
}
