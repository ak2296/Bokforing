import 'dart:convert';

import 'package:bokforing/domain/bank_statement.dart';
import 'package:bokforing/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up figures and names.
String _entry(String amount, String side, String day, String body, {String status = '<Sts>BOOK</Sts>', String ccy = 'SEK'}) =>
    '<Ntry><Amt Ccy="$ccy">$amount</Amt><CdtDbtInd>$side</CdtDbtInd>$status<BookgDt><Dt>$day</Dt></BookgDt>$body</Ntry>';

String _bal(String code, String amount, String side) =>
    '<Bal><Tp><CdOrPrtry><Cd>$code</Cd></CdOrPrtry></Tp><Amt Ccy="SEK">$amount</Amt><CdtDbtInd>$side</CdtDbtInd></Bal>';

List<int> _file(String entries, {String closing = '10750.00'}) => utf8.encode(
    '<?xml version="1.0" encoding="UTF-8"?><Document xmlns="urn:iso:std:iso:20022:tech:xsd:camt.053.001.02">'
    '<BkToCstmrStmt><Stmt><Acct><Id><IBAN>SE0000000000000000000000</IBAN></Id></Acct>'
    '${_bal('OPBD', '10000', 'CRDT')}${_bal('CLBD', closing, 'CRDT')}$entries</Stmt></BkToCstmrStmt></Document>');

void main() {
  final entries = [
    _entry('250.5', 'DBIT', '2026-11-03',
        '<NtryDtls><TxDtls><RltdPties><Cdtr><Nm>Exempel Grossist AB</Nm></Cdtr></RltdPties>'
            '<RmtInf><Strd><CdtrRefInf><Ref>123456</Ref></CdtrRefInf></Strd></RmtInf></TxDtls></NtryDtls>'),
    _entry('1000.50000', 'CRDT', '2026-11-02', '<AddtlNtryInf>Kortinbetalning</AddtlNtryInf>'),
    _entry('99', 'DBIT', '2026-11-04', '', status: '<Sts><Cd>PDNG</Cd></Sts>'),
    _entry('5', 'DBIT', '2026-11-04', '', ccy: 'EUR'),
  ].join();

  test('a camt.053 file gives booked SEK rows, oldest first, with saldo', () {
    final s = BankStatement.parse(_file(entries));
    expect([for (final r in s.rows) (r.date, r.amount, r.balance, r.text)], [
      ('2026-11-02', const Money(100050), const Money(1100050), 'Kortinbetalning'),
      ('2026-11-03', const Money(-25050), const Money(1075000), 'Exempel Grossist AB · 123456'),
    ]);
    expect(s.warnings, ['1 rad i annan valuta än SEK hoppades över.']);
    expect(s.balanceOn('2026-11-01'), (day: '2026-11-02', amount: Money.kr(10000)));
    expect(s.balanceOn('2026-11-03'), (day: '2026-11-03', amount: const Money(1100050)));
  });

  test('a closing saldo that does not follow is said', () {
    final s = BankStatement.parse(_file(entries, closing: '9000.00'));
    expect(s.warnings.join(), contains('Saldot stämmer inte'));
  });

  test('other XML is refused in Swedish', () {
    expect(() => BankStatement.parse(utf8.encode('<a><b/></a>')), throwsA(isA<FormatException>()));
    expect(() => BankStatement.parse(utf8.encode('<a>')), throwsA(isA<FormatException>()));
  });
}
