import 'bank_statement.dart';
import 'money.dart';

/// A period whose AGI or moms has not been marked as paid.
class TaxDue {
  /// `TaxPayment.agi` or `TaxPayment.moms`.
  final String kind;
  final String tag;
  final String label;

  /// To pay; negative when the moms is to be got back.
  final Money amount;

  /// For AGI: the withheld-tax part.
  final Money tax;

  /// Last day of the period (ISO). A payment is made after it.
  final String periodEnd;

  /// The last day to file and pay (ISO), when known.
  final String? dueDate;
  const TaxDue({required this.kind, required this.tag, required this.label, required this.amount, required this.periodEnd, this.tax = Money.zero, this.dueDate});
}

class TaxMatch {
  final BankRow row;
  final TaxDue due;

  /// The bank text names Skatteverket or the skattekonto.
  final bool sure;
  const TaxMatch(this.row, this.due, {required this.sure});
}

class TaxMatcher {
  const TaxMatcher._();

  static final _name = RegExp(r'skatteverket|skattekonto|\bskv\b', caseSensitive: false);

  /// Pairs bank rows with what is owed to skattekontot. The amount must be the
  /// same to the krona (the öre are ignored), the payment must come after the
  /// period, and each row and each period is used once, the oldest period first.
  static List<TaxMatch> match(List<BankRow> rows, List<TaxDue> dues) {
    final used = <BankRow>{};
    final out = <TaxMatch>[];
    final sorted = [...dues]..sort((a, b) => a.periodEnd.compareTo(b.periodEnd));
    for (final d in sorted) {
      if (d.amount.roundedToKr().isZero) continue;
      final candidates = [
        for (final r in rows)
          if (!used.contains(r) && r.date.compareTo(d.periodEnd) > 0 && r.amount.roundedToKr() == -d.amount.roundedToKr()) r,
      ]..sort((a, b) {
          final na = _name.hasMatch(a.text), nb = _name.hasMatch(b.text);
          if (na != nb) return na ? -1 : 1;
          return a.date.compareTo(b.date);
        });
      if (candidates.isEmpty) continue;
      final r = candidates.first;
      used.add(r);
      out.add(TaxMatch(r, d, sure: _name.hasMatch(r.text)));
    }
    out.sort((a, b) => b.row.date.compareTo(a.row.date));
    return out;
  }
}
