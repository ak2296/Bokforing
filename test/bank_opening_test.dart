import 'dart:convert';

import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';

BankStatement _file(String body) => BankStatement.parse(utf8.encode('Bokföringsdag;Beskrivning;Belopp;Saldo\n$body'));

void main() {
  test('the balance when the year began, newest row first', () {
    final s = _file('2026-01-05;Kort;-200,00;9 800,00\n2026-01-02;Hyra;-1 000,00;10 000,00\n2025-12-30;Insättning;500,00;11 000,00\n');
    expect(s.balanceOn('2026-01-01'), (day: '2026-01-01', amount: Money.kr(11000)));
  });

  test('a file that starts late gives the balance before its first row, on that day', () {
    final s = _file('2026-01-03;Hyra;-1 000,00;10 000,00\n2026-01-05;Kort;-200,00;9 800,00\n');
    expect(s.balanceOn('2026-01-01'), (day: '2026-01-03', amount: Money.kr(11000)));
  });

  test('no saldo column gives nothing', () {
    final s = BankStatement.parse(utf8.encode('Bokföringsdag;Beskrivning;Belopp\n2026-01-03;Hyra;-1 000,00\n'));
    expect(s.balanceOn('2026-01-01'), isNull);
  });
}
