import 'dart:io';

import 'package:bokforing/domain/agi.dart';
import 'package:bokforing/domain/balances.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/sru_ink2.dart';
import 'package:bokforing/domain/sru_ne.dart';
import 'package:bokforing/domain/voucher.dart';
import 'package:flutter_test/flutter_test.dart';

SieVoucher v(int n, String text, List<(int, int)> rows) => SieVoucher('A', n, '2026-06-01', text, [for (final (a, o) in rows) SieRow(a, '', Money(o * 100))]);

void main() {
  final vouchers = [
    v(1, 'Sälj', [(1930, 100000), (3002, -80000), (2621, -9600), (3004, -10400)]),
    v(2, 'Varor', [(4010, 30000), (2641, 3600), (1930, -33600)]),
    v(3, 'El', [(5020, 10000), (2641, 2500), (1930, -12500)]),
    v(4, 'Lön', [(7010, 20000), (7510, 6284), (2710, -4000), (2731, -6284), (1930, -16000)]),
  ];
  const sender = SruSender(name: 'Pizzeria Exempel AB', postnummer: '12345', postort: 'Skattstad', contact: AgiContact(name: 'Anna', phone: '08-1', email: 'a@b.se'));

  Ink2Draft draft({int tax = 0, OpeningBalances? opening}) {
    final all = [
      ...vouchers,
      if (tax > 0) v(5, 'Skatt', [(8910, tax), (2512, -tax)]),
    ];
    final ledger = Ledger.of(all);
    return Ink2Draft.fromLedger(ledger, idNumber: '165560000167', name: 'Pizzeria Exempel AB', from: '2026-01-01', to: '2026-12-31', opening: opening, balanceLedger: ledger);
  }

  test('the income statement and the result', () {
    final d = draft();
    expect(d.income[7410], 90400);
    expect(d.income[7413], isNull);
    expect(d.income[7512], 30000);
    expect(d.income[7513], 10000);
    expect(d.income[7514], 26284);
    expect(d.result, 90400 - 66284);
    expect(d.estimatedTax, (24116 * 0.206).round());
  });

  test('booked tax is added back, so the surplus is the same', () {
    final d = draft(tax: 4968);
    expect(d.result, 24116 - 4968);
    expect(d.taxable, 24116);
    final f = d.files(sender, DateTime(2027, 3, 1, 9, 0, 0));
    final b = f.blanketter.split('\r\n');
    expect(b.first, '#BLANKETT INK2-2026P4');
    expect(b[2], '#NAMN Pizzeria Exempel AB');
    expect(b, containsAll(['#UPPGIFT 7104 24116', '#UPPGIFT 7650 19148', '#UPPGIFT 7651 4968', '#UPPGIFT 7670 24116', '#UPPGIFT 7528 4968', '#UPPGIFT 7450 19148']));
    expect(b.where((l) => l.startsWith('#BLANKETT ')).toList(), ['#BLANKETT INK2-2026P4', '#BLANKETT INK2R-2026P4', '#BLANKETT INK2S-2026P4']);
    expect(b[b.length - 2], '#FIL_SLUT');
    final out = Platform.environment['SRU_OUT'];
    if (out != null) {
      File('$out/INFO.SRU').writeAsBytesSync(f.infoBytes);
      File('$out/BLANKETTER.SRU').writeAsBytesSync(f.blanketterBytes);
    }
  });

  test('a loss goes to the deficit fields', () {
    final l = Ledger.of([v(1, 'Sälj', [(1930, 1000), (3004, -1000)]), v(2, 'Kost', [(5020, 4000), (1930, -4000)])]);
    final d = Ink2Draft.fromLedger(l, idNumber: '165560000167', name: 'A', from: '2026-01-01', to: '2026-12-31');
    expect(d.result, -3000);
    final b = d.files(sender, DateTime(2027, 1, 1)).blanketter;
    expect(b, contains('#UPPGIFT 7114 3000'));
    expect(b, contains('#UPPGIFT 7750 3000'));
    expect(b, contains('#UPPGIFT 7770 3000'));
    expect(b, contains('#UPPGIFT 7550 3000'));
  });

  test('the balance sheet is included only when it adds up', () {
    const opening = OpeningBalances('2026-01-01', [BalanceEntry(id: '1', kind: BalanceKind.bank, name: 'Bank', amount: Money(5000000))]);
    final d = draft(tax: 4968, opening: opening);
    expect(d.balance, isNotNull);
    expect(d.balance![7281], 50000 + 100000 - 33600 - 12500 - 16000);
    expect(draft().balance, isNull);
  });
}
