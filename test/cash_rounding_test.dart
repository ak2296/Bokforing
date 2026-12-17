import 'package:bokforing/data/database.dart';
import 'package:bokforing/data/repository.dart';
import 'package:bokforing/domain/cash_summary.dart';
import 'package:bokforing/domain/models.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/pay_method.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _meta = RecordMeta(source: RecordSource.manual);

Invoice _inv(int total, {PayMethod method = PayMethod.bank, List<PaymentPart> split = const [], bool paid = true}) => Invoice(
      invoiceDate: '2026-10-10',
      total: Money(total),
      vatTotal: Money(total ~/ 5),
      paid: paid,
      payMethod: method,
      paymentSplit: split,
      meta: _meta,
    );

Payslip _slip({PayMethod method = PayMethod.bank, List<PaymentPart> split = const []}) => Payslip(
      payoutDate: '2026-10-27',
      gross: const Money(1850050),
      employerFee: const Money(581300),
      tax: const Money(410000),
      payMethod: method,
      paymentSplit: split,
      meta: _meta,
    );

void main() {
  test('an invoice paid in cash is whole kronor, with rounding off', () {
    expect(_inv(52134, method: PayMethod.cash).forShow(false).total, const Money(52100));
    expect(_inv(52134).forShow(false).total, const Money(52134));
    expect(_inv(52134, method: PayMethod.cash, paid: false).forShow(false).total, const Money(52134));
    expect(_inv(52134).forShow(true).total, const Money(52100));
  });

  test('a split payment rounds its cash part only', () {
    final i = _inv(10075, split: const [PaymentPart(PayMethod.cash, Money(4050)), PaymentPart(PayMethod.bank, Money(6025))]);
    final s = i.forShow(false);
    expect(s.paymentSplit[0].amount, const Money(4100));
    expect(s.paymentSplit[1].amount, const Money(6025));
    expect(s.total, const Money(10125));
  });

  test('a payslip paid in cash costs a whole-kronor bruttolön', () {
    final p = _slip(method: PayMethod.cash);
    expect(p.shownGross, const Money(1850100));
    expect(p.shownCost(false), const Money(1850100 + 581300));
    expect(p.asExpenses().first.total, const Money(1850100));
    expect(_slip().shownCost(false), const Money(1850050 + 581300));
    expect(_slip().shownGross, const Money(1850050));
  });

  test('a payslip split between cash and bank rounds the cash part', () {
    final net = _slip().net;
    final p = _slip(split: [PaymentPart(PayMethod.cash, const Money(500050)), PaymentPart(PayMethod.bank, net - const Money(500050))]);
    expect(p.cashRounding, const Money(50));
    expect(p.shownGross, const Money(1850100));
  });

  test('the cash summary takes cash pay out of the till in whole kronor', () {
    final p = _slip(method: PayMethod.cash);
    final c = CashSummary.of(const [], [_inv(10050, method: PayMethod.cash)], payslips: [p]);
    expect(c.cashOut, const Money(10100 + 1440100));
  });

  test('the arbetsgivaravgift of a cash payslip is never cash: not in the till, not paid with cash', () {
    final p = _slip(method: PayMethod.cash);
    final fee = p.asExpenses().firstWhere((e) => e.costType == 'sociala');
    expect(fee.total, p.employerFee);
    expect(fee.payMethod, PayMethod.bank);
    expect(fee.parts.every((x) => x.method != PayMethod.cash), isTrue);
    // Only the net pay (whole kronor) leaves the till.
    expect(CashSummary.of(const [], const [], payslips: [p]).cashOut, const Money(1440100));
  });

  test('how a payslip was paid is saved and read back', () async {
    sqfliteFfiInit();
    final repo = Repository(await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath));
    final net = _slip().net;
    final id = await repo.savePayslip(
        _slip(split: [PaymentPart(PayMethod.cash, const Money(500000)), PaymentPart(PayMethod.bank, net - const Money(500000))]));
    final back = (await repo.payslip(id))!;
    expect(back.paymentSplit.length, 2);
    expect(back.paymentSplit.first.method, PayMethod.cash);
    final id2 = await repo.savePayslip(_slip(method: PayMethod.cash));
    expect((await repo.payslip(id2))!.payMethod, PayMethod.cash);
    expect((await repo.payslip(id2))!.paymentSplit, isEmpty);
  });
}
