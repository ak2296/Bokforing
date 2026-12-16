import 'dart:convert';

import 'balances.dart';
import 'money.dart';

/// The stock counted at the end of a financial year (inventering).
///
/// Skatteverket: the opening stock of a year is the closing stock of the year
/// before, at the same amount. The cost of goods is opening stock + purchases
/// minus closing stock, so what is left over lowers the year's cost.
class ClosingStock {
  /// The last day of the financial year, ISO.
  final String date;
  final List<StockRow> rows;

  /// Valued at 97 % of the cost price (Skatteverket's schablonregel) instead of the lower of cost
  /// and selling value.
  final bool reserve97;

  /// A small stock left out of the books (förenklat årsbokslut, at most half a prisbasbelopp):
  /// the purchases stay a cost and nothing is booked.
  final bool skipped;
  const ClosingStock(this.date, {this.rows = const [], this.reserve97 = false, this.skipped = false});

  Money get counted => Money.sum(rows.map((r) => r.total));

  /// What goes in the books.
  Money get value => skipped ? Money.zero : (reserve97 ? Money(counted.ore * 97 ~/ 100) : counted);

  ClosingStock copyWith({List<StockRow>? rows, bool? reserve97, bool? skipped}) =>
      ClosingStock(date, rows: rows ?? this.rows, reserve97: reserve97 ?? this.reserve97, skipped: skipped ?? this.skipped);

  Map<String, Object?> toJson() => {
        'date': date,
        if (reserve97) 'r97': true,
        if (skipped) 'skip': true,
        if (rows.isNotEmpty) 'rows': [for (final r in rows) [r.name, r.quantity, r.unit.ore]],
      };

  static ClosingStock fromJson(Map<String, Object?> j) => ClosingStock(
        '${j['date']}',
        reserve97: j['r97'] == true,
        skipped: j['skip'] == true,
        rows: [for (final r in (j['rows'] as List? ?? const [])) StockRow('${r[0]}', (r[1] as num).toDouble(), Money((r[2] as num).toInt()))],
      );

  static String encodeAll(List<ClosingStock> all) => jsonEncode([for (final c in all) c.toJson()]);

  static List<ClosingStock> decodeAll(String? text) {
    if (text == null || text.isEmpty) return const [];
    try {
      return [for (final j in jsonDecode(text) as List) fromJson((j as Map).cast<String, Object?>())];
    } on FormatException {
      return const [];
    }
  }
}

/// A change of the stock in the books on [date]: closing minus opening. Positive when the
/// stock grew, which lowers the cost of goods.
class StockChange {
  final String date;
  final Money amount;
  const StockChange(this.date, this.amount);
}

/// One counted year: the stock in the books before it and after it.
class StockStep {
  final String date;
  final Money opening;
  final Money closing;
  final bool skipped;
  const StockStep(this.date, this.opening, this.closing, {this.skipped = false});

  /// Closing minus opening: what the count changes in the books.
  Money get change => skipped ? Money.zero : closing - opening;
}

/// The counted years, oldest first, with the stock in the books before and after each.
///
/// The stock in the books starts as the Varulager the owner entered as an opening balance
/// ([opening]). Each counted year books the difference to what is in the books, and its
/// value is the opening stock of the next. A year with no count, or one left out
/// ([ClosingStock.skipped]), books nothing, and the stock in the books stays as it was.
List<StockStep> stockSteps(OpeningBalances opening, List<ClosingStock> counts) {
  var inBooks = Money.sum(opening.entries.where((e) => e.kind == BalanceKind.stock).map((e) => e.amount));
  final out = <StockStep>[];
  final sorted = [...counts]..sort((a, b) => a.date.compareTo(b.date));
  for (final c in sorted) {
    if (c.date.compareTo(opening.date) < 0) continue;
    if (c.skipped) {
      out.add(StockStep(c.date, inBooks, inBooks, skipped: true));
      continue;
    }
    out.add(StockStep(c.date, inBooks, c.value));
    inBooks = c.value;
  }
  return out;
}

/// The stock changes the closing counts give, oldest first.
List<StockChange> stockChanges(OpeningBalances opening, List<ClosingStock> counts) =>
    [for (final s in stockSteps(opening, counts)) if (!s.change.isZero) StockChange(s.date, s.change)];

/// The last day of each financial year from the one [openingDate] starts, up to the one
/// [today] is in. A year is a year from [openingDate]: its last day is the day before the next start.
List<String> yearEnds(String openingDate, DateTime today) {
  final start = DateTime.tryParse(openingDate);
  if (start == null) return const [];
  String two(int n) => n.toString().padLeft(2, '0');
  final out = <String>[];
  for (var k = 0; k < 40; k++) {
    final from = DateTime.utc(start.year + k, start.month, start.day);
    if (from.isAfter(today)) break;
    final end = DateTime.utc(start.year + k + 1, start.month, start.day).subtract(const Duration(days: 1));
    out.add('${end.year}-${two(end.month)}-${two(end.day)}');
  }
  return out;
}

/// The last day of the financial year when it is time to count the stock: [today] is in the
/// last week of the year (the last day and the six before it) and that year has no count yet,
/// not even one left out. Null otherwise.
String? stockCountDue(DateTime today, String openingDate, List<ClosingStock> counts) {
  final ends = yearEnds(openingDate, today);
  if (ends.isEmpty) return null;
  final end = DateTime.parse(ends.last);
  final days = DateTime.utc(end.year, end.month, end.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (days < 0 || days > 6) return null;
  return counts.any((c) => c.date == ends.last) ? null : ends.last;
}

/// Half a prisbasbelopp: a stock worth no more can be left out of a förenklat årsbokslut.
const smallStockLimits = {2025: 29400, 2026: 29600};
