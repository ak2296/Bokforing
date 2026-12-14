import 'dart:convert';

import 'balances.dart';
import 'dates.dart';
import 'money.dart';

/// The letters of code page 437 (PC8) above ASCII that a SIE file may hold.
const pc8Letters = {
  'Ç': 0x80, 'ü': 0x81, 'é': 0x82, 'â': 0x83, 'ä': 0x84, 'à': 0x85, 'å': 0x86, 'ç': 0x87, 'ê': 0x88,
  'ë': 0x89, 'è': 0x8A, 'ï': 0x8B, 'î': 0x8C, 'ì': 0x8D, 'Ä': 0x8E, 'Å': 0x8F, 'É': 0x90, 'æ': 0x91,
  'Æ': 0x92, 'ô': 0x93, 'ö': 0x94, 'ò': 0x95, 'û': 0x96, 'ù': 0x97, 'ÿ': 0x98, 'Ö': 0x99, 'Ü': 0x9A,
  'á': 0xA0, 'í': 0xA1, 'ó': 0xA2, 'ú': 0xA3, 'ñ': 0xA4, 'Ñ': 0xA5,
};

/// Opening balances read from another program's SIE file.
class SieOpening {
  /// The date the balances are valid on.
  final String date;
  final List<BalanceEntry> entries;

  /// The file has no vouchers up to the wanted date, so its own year start is used.
  final bool movedToYearStart;
  const SieOpening(this.date, this.entries, {this.movedToYearStart = false});
}

/// Reads the balance accounts of a SIE file for [wanted] (ISO date): the file's
/// opening balances plus its vouchers before that day, or its closing balances when
/// the file's year ended before it. Equity accounts (20xx to 22xx) are left out:
/// the app works equity out as assets minus debts.
SieOpening readSieOpening(List<int> bytes, {required String wanted}) {
  final names = <int, String>{};
  final ib = <int, int>{}, ub = <int, int>{}, moved = <int, int>{};
  String? start, end;
  String verDate = '';
  var vouchers = false;
  final wantedDigits = wanted.replaceAll('-', '');

  int ore(String s) => (double.parse(s.replaceAll(',', '.')) * 100).round();

  for (final raw in const LineSplitter().convert(_decode(bytes))) {
    final t = _tokens(raw);
    if (t.isEmpty) continue;
    try {
      switch (t.first.toUpperCase()) {
        case '#RAR' when t[1] == '0':
          start = t[2];
          end = t[3];
        case '#KONTO':
          names[int.parse(t[1])] = t[2];
        case '#IB' when t[1] == '0':
          ib[int.parse(t[2])] = ore(t[3]);
        case '#UB' when t[1] == '0':
          ub[int.parse(t[2])] = ore(t[3]);
        case '#VER':
          verDate = t[3];
        case '#TRANS':
          vouchers = true;
          final account = int.parse(t[1]);
          // t[2] is the object list, t[3] the amount.
          if (verDate.compareTo(wantedDigits) < 0) moved[account] = (moved[account] ?? 0) + ore(t[3]);
      }
    } on Object {
      throw const FormatException('SIE-filen har en rad som inte går att läsa.');
    }
  }
  if (start == null || end == null || (ib.isEmpty && ub.isEmpty && !vouchers)) {
    throw const FormatException('Filen har inga ingående balanser. Be om en SIE-fil typ 4.');
  }

  String iso(String d) => '${d.substring(0, 4)}-${d.substring(4, 6)}-${d.substring(6, 8)}';
  Map<int, int> bal;
  String date;
  var toYearStart = false;
  if (wantedDigits.compareTo(end) > 0) {
    bal = ub;
    date = SwedishDates.iso(DateTime.parse(iso(end)).add(const Duration(days: 1, hours: 2)));
  } else if (wantedDigits.compareTo(start) > 0 && vouchers) {
    bal = {...ib};
    moved.forEach((a, v) => bal[a] = (bal[a] ?? 0) + v);
    date = wanted;
  } else {
    bal = ib;
    date = iso(start);
    toYearStart = wantedDigits.compareTo(start) > 0;
  }

  final accounts = bal.keys.where((a) => a >= 1000 && a < 3000 && !(a >= 2000 && a < 2300) && bal[a] != 0).toList()..sort();
  return SieOpening(date, movedToYearStart: toYearStart, [
    for (final a in accounts)
      BalanceEntry(
        id: 'sie$a',
        kind: BalanceKind.forAccount(a),
        account: a,
        name: names[a] ?? 'Konto $a',
        // Debit is positive in the file; a debt is entered as a positive amount.
        amount: Money(BalanceKind.forAccount(a).isAsset ? bal[a]! : -bal[a]!),
      ),
  ]);
}

/// SIE says PC8 (code page 437); some programs write UTF-8 anyway.
String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    final back = {for (final e in pc8Letters.entries) e.value: e.key};
    return String.fromCharCodes([for (final b in bytes) b < 0x80 ? b : (back[b] ?? '?').codeUnitAt(0)]);
  }
}

/// The fields of one line: words, "quoted texts" and {object lists}.
List<String> _tokens(String line) => [
      for (final m in RegExp(r'"((?:\\.|[^"\\])*)"|\{[^}]*\}|[^\s{}"]+').allMatches(line.trim()))
        m.group(1)?.replaceAll(r'\"', '"').replaceAll(r'\\', r'\') ?? m.group(0)!,
    ];
