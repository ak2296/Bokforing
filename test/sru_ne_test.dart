import 'dart:io';

import 'package:bokforing/domain/agi.dart';
import 'package:bokforing/domain/ledger.dart';
import 'package:bokforing/domain/money.dart';
import 'package:bokforing/domain/sru_ne.dart';
import 'package:bokforing/domain/voucher.dart';
import 'package:flutter_test/flutter_test.dart';

SieVoucher v(String text, List<(int, int)> rows) => SieVoucher('A', 1, '2026-06-01', text, [for (final (a, o) in rows) SieRow(a, '', Money(o * 100))]);

void main() {
  final ledger = Ledger.of([
    v('Sälj', [(1930, 100000), (3002, -80000), (2621, -9600), (3004, -10400)]),
    v('Varor', [(4010, 30000), (2641, 3600), (1930, -33600)]),
    v('El', [(5020, 10000), (2641, 2500), (1930, -12500)]),
    v('Lön', [(7010, 20000), (7510, 6284), (2710, -4000), (2731, -6284), (1930, -16000)]),
  ]);
  final draft = NeDraft.fromLedger(ledger, idNumber: '198202252386', name: 'Anna Exempel', from: '2026-01-01', to: '2026-12-31');

  test('the bookkeeping becomes the rows of NE', () {
    expect((draft.r1, draft.r2), (80000, 10400));
    expect((draft.r5, draft.r6, draft.r7), (30000, 10000, 26284));
    expect(draft.result, 90400 - 66284);
    expect(draft.blankett, 'NE-2026P4');
  });

  test('the SRU files follow the layout', () {
    final f = SruFiles.ne(draft, const SruSender(name: 'Anna Exempel', postnummer: '12345', postort: 'Skattstad', contact: AgiContact(name: 'Anna', phone: '08-1', email: 'a@b.se')), DateTime(2027, 3, 1, 9, 5, 7));
    expect(f.info.split('\r\n').first, '#DATABESKRIVNING_START');
    expect(f.info, contains('#ORGNR 198202252386\r\n#NAMN Anna Exempel\r\n#POSTNR 12345\r\n#POSTORT Skattstad'));
    final b = f.blanketter.split('\r\n');
    expect(b.first, '#BLANKETT NE-2026P4');
    expect(b[1], '#IDENTITET 198202252386 20270301 090507');
    expect(b, containsAll(['#UPPGIFT 7400 80000', '#UPPGIFT 7401 10400', '#UPPGIFT 7440 24116', '#UPPGIFT 7630 24116']));
    expect(b.where((l) => l.startsWith('#BLANKETTSLUT')), hasLength(1));
    expect(b[b.length - 2], '#FIL_SLUT');
    final out = Platform.environment['SRU_OUT'];
    if (out != null) {
      File('$out/INFO.SRU').writeAsBytesSync(f.infoBytes);
      File('$out/BLANKETTER.SRU').writeAsBytesSync(f.blanketterBytes);
    }
  });

  test('a deficit goes to R48 as a positive number, and negative in R11', () {
    const d = NeDraft(idNumber: '198202252386', name: 'A', from: '2026-01-01', to: '2026-12-31', r1: 1000, r2: 0, r5: 3000, r6: 0, r7: 0, r8: 0, r9: 0, r10: 0);
    final f = SruFiles.ne(d, const SruSender(name: 'A', postnummer: '12345', postort: 'X'), DateTime(2027, 1, 1));
    expect(f.blanketter, contains('#UPPGIFT 7440 -2000'));
    expect(f.blanketter, contains('#UPPGIFT 7730 2000'));
    expect(f.blanketter, isNot(contains('7630')));
  });

  test('postnummer and postort from an address', () {
    expect(SruSender.parsePost('Storgatan 1, 123 45 Skattstad'), ('12345', 'Skattstad'));
    expect(SruSender.parsePost('Storgatan 1'), isNull);
  });
}
