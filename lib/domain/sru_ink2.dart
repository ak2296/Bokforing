// Inkomstdeklaration 2 for an aktiebolag as SRU files: INK2 (page 1), INK2S (tax
// adjustments) and INK2R (balance sheet and income statement). Field codes from
// Skatteverket's field tables INK2, INK2S and INK2R for 2026P4.
import 'balances.dart';
import 'ledger.dart';
import 'money.dart';
import 'sru_ne.dart';

class Ink2Draft {
  final String idNumber;
  final String name;
  final String from;
  final String to;

  /// INK2R's income statement, by field code, in whole kronor and as positive numbers.
  final Map<int, int> income;

  /// INK2R's balance sheet by field code; null when it cannot be made to add up.
  final Map<int, int>? balance;

  /// The tax on the year's result that is booked (8910), as a positive number.
  final int bookedTax;
  const Ink2Draft({required this.idNumber, required this.name, required this.from, required this.to, required this.income, required this.balance, required this.bookedTax});

  /// The year's result after tax: row 3.26 or 3.27.
  int get result => (income[7450] ?? 0) - (income[7550] ?? 0);

  /// The result before the booked tax, which is what is taxed when nothing else is adjusted.
  int get taxable => result + bookedTax;

  String get year => to.substring(0, 4);

  /// Skatteverket's estimate base: the surplus before tax, 20.6 %, to the krona.
  int get estimatedTax => taxable <= 0 ? 0 : (taxable * 206 / 1000).round();

  factory Ink2Draft.fromLedger(
    Ledger l, {
    required String idNumber,
    required String name,
    required String from,
    required String to,
    OpeningBalances? opening,
    Ledger? balanceLedger,
  }) {
    int sum(bool Function(int) test, {bool credit = false}) {
      var s = Money.zero;
      for (final a in l.accounts) {
        if (test(a.number)) s += credit ? -a.balance : a.balance;
      }
      return s.roundedToKr().ore ~/ 100;
    }

    final rows = <int, int>{
      7410: sum((n) => n >= 3000 && n < 3800, credit: true),
      7413: sum((n) => n >= 3800 && n < 4000, credit: true),
      7512: sum((n) => n >= 4000 && n < 5000),
      7513: sum((n) => n >= 5000 && n < 7000),
      7514: sum((n) => n >= 7000 && n < 7700),
      7515: sum((n) => n >= 7700 && n < 7900),
      7517: sum((n) => n >= 7900 && n < 8000),
      7417: sum((n) => n >= 8300 && n < 8400, credit: true),
      7522: sum((n) => n >= 8400 && n < 8500),
      7528: sum((n) => n >= 8900 && n < 9000),
    };
    final result = rows[7410]! + rows[7413]! + rows[7417]! - rows[7512]! - rows[7513]! - rows[7514]! - rows[7515]! - rows[7517]! - rows[7522]! - rows[7528]!;
    rows[result >= 0 ? 7450 : 7550] = result.abs();
    rows.removeWhere((k, v) => v == 0);

    Map<int, int>? balance;
    if (opening != null && !opening.isEmpty && balanceLedger != null) {
      final sheet = BalanceSheet.build(opening, balanceLedger, to);
      if (sheet.balances) {
        final bal = BalanceSheet.accountBalances(opening, balanceLedger);
        int a(int lo, int hi) => Money.sum([for (final e in bal.entries) if (e.key >= lo && e.key < hi) e.value]).roundedToKr().ore ~/ 100;
        int d(int lo, int hi) => -a(lo, hi);
        final equity = sheet.equityDebtRows.firstWhere((r) => r.label == 'Summa eget kapital').amount.roundedToKr().ore ~/ 100;
        final m = <int, int>{
          7201: a(1000, 1100),
          7214: a(1100, 1200),
          7215: a(1200, 1300),
          7235: a(1300, 1400),
          7243: a(1400, 1500),
          7251: a(1500, 1600),
          7261: a(1600, 1700) + a(1800, 1900),
          7263: a(1700, 1800),
          7281: a(1900, 2000),
          7302: equity,
          7352: d(2300, 2400),
          7365: d(2400, 2500),
          7368: d(2500, 2600),
          7369: d(2600, 2900),
          7370: d(2900, 3000),
        };
        // The form takes no negative numbers here.
        if (m.values.every((v) => v >= 0)) balance = {for (final e in m.entries) if (e.value != 0) e.key: e.value};
      }
    }
    return Ink2Draft(idNumber: idNumber, name: name, from: from, to: to, income: rows, balance: balance, bookedTax: rows[7528] ?? 0);
  }

  String get blankettPeriod => '${to.substring(0, 4)}P4';

  String? get problem => RegExp(r'^16\d{10}$').hasMatch(idNumber) ? null : 'Organisationsnumret saknas eller är fel.';

  /// The three blankett blocks and INFO.SRU.
  SruFiles files(SruSender sender, DateTime created) {
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${created.year}${two(created.month)}${two(created.day)}';
    final time = '${two(created.hour)}${two(created.minute)}${two(created.second)}';
    String t(String s) => s.replaceAll(RegExp(r'[#\r\n]'), ' ').trim();
    String d8(String iso) => iso.replaceAll('-', '');
    final surplus = taxable >= 0;
    String block(String blankett, List<(int, int)> fields) => [
          '#BLANKETT $blankett-$blankettPeriod',
          '#IDENTITET $idNumber $date $time',
          '#NAMN ${t(name)}',
          '#UPPGIFT 7011 ${d8(from)}',
          '#UPPGIFT 7012 ${d8(to)}',
          for (final (code, v) in fields)
            if (v != 0) '#UPPGIFT $code $v',
          '#BLANKETTSLUT',
        ].join('\r\n');
    final ink2 = block('INK2', [(surplus ? 7104 : 7114, taxable.abs())]);
    final ink2s = block('INK2S', [
      (result >= 0 ? 7650 : 7750, result.abs()),
      // The tax is booked as a cost but is not deductible, so it is added back.
      (7651, bookedTax),
      (surplus ? 7670 : 7770, taxable.abs()),
    ]);
    final ink2r = block('INK2R', [
      for (final e in (balance ?? const <int, int>{}).entries) (e.key, e.value),
      for (final e in income.entries) (e.key, e.value),
    ]);
    final info = SruFiles.ne(
      NeDraft(idNumber: idNumber, name: name, from: from, to: to, r1: 0, r2: 0, r5: 0, r6: 0, r7: 0, r8: 0, r9: 0, r10: 0),
      sender,
      created,
    ).info;
    return SruFiles(info, '$ink2\r\n$ink2r\r\n$ink2s\r\n#FIL_SLUT\r\n');
  }
}
