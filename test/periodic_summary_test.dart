import 'dart:io';

import 'package:bokforing/domain/agi.dart';
import 'package:bokforing/domain/periodic_summary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const contact = AgiContact(name: 'Test Kontakt', phone: '0123-45690', email: 'test@example.com');
  PeriodicSummary make(List<EuSale> rows, {String code = '2611'}) =>
      PeriodicSummary(vatNumber: 'SE556000016701', periodCode: code, contact: contact, rows: rows);

  test('the file follows Skatteverket\'s layout', () {
    final s = make(const [
      EuSale(vat: 'FI01409351', goods: 16400),
      EuSale(vat: 'DK31283522', goods: 21700, triangular: 13600),
      EuSale(vat: 'es a2848 0514', goods: 3200, services: 15300),
    ]);
    expect(s.problem, isNull);
    expect(s.toText().split('\r\n'), [
      'SKV574008',
      'SE556000016701;2611;Test Kontakt;0123-45690;test@example.com',
      'FI01409351;16400;;;',
      'DK31283522;21700;13600;;',
      'ESA28480514;3200;;15300;',
      '',
    ]);
    final out = Platform.environment['PS_OUT'];
    if (out != null) File(out).writeAsBytesSync(s.toBytes());
  });

  test('the same buyer is added up, a credit is negative', () {
    final s = make(const [EuSale(vat: 'DK31283522', goods: 1000), EuSale(vat: 'DK 3128 3522', goods: -400, services: 50)]);
    expect(s.merged, hasLength(1));
    expect(s.toText(), contains('DK31283522;600;;50;'));
  });

  test('spaces in the phone number are left out', () {
    final s = PeriodicSummary(
        vatNumber: 'SE556000016701', periodCode: '2611', contact: const AgiContact(name: 'A', phone: '070-000 00 00'), rows: const [EuSale(vat: 'DK13585628', goods: 5)]);
    expect(s.problem, isNull);
    expect(s.toText(), contains(';A;070-0000000;'));
  });

  test('problems are named', () {
    expect(EuSale.vatProblem('SE556000016701'), contains('inte ett annat EU-land'));
    expect(EuSale.vatProblem('D1'), contains('landskod'));
    expect(EuSale.vatProblem('DE123456789012345'), contains('för långt'));
    expect(EuSale.vatProblem('EL123456789'), isNull);
    expect(make(const []).problem, contains('minst en köpare'));
    expect(PeriodicSummary(vatNumber: 'SE556000016701', periodCode: '2611', contact: const AgiContact(name: 'A', phone: 'abc'), rows: const [EuSale(vat: 'DK31283522')]).problem, contains('Telefonnumret'));
  });

  test('codes, the company number and the due date', () {
    expect(PeriodicSummary.vatNumberOf('556000-0167'), 'SE556000016701');
    expect(PeriodicSummary.vatNumberOf('1'), isNull);
    expect(PeriodicSummary.monthCode(2026, 3), '2603');
    expect(PeriodicSummary.quarterCode(2026, 4), '26-4');
    expect(PeriodicSummary.due(2026, 12), DateTime(2027, 1, 25));
  });
}
