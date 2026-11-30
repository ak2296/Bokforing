import 'money.dart';

/// One line of a verification: an account and an amount, plus for debit and minus for credit.
class SieRow {
  final int account;
  final String name;
  final Money amount;
  const SieRow(this.account, this.name, this.amount);

  Money get debit => amount.isNegative ? Money.zero : amount;
  Money get credit => amount.isNegative ? -amount : Money.zero;
}

/// A verification as it will stand in the SIE file: series (A Z-reports, B online
/// sales, C invoices and payments, D payslips), number within the series, date, text.
class SieVoucher {
  final String series;
  final int number;
  final String date;
  final String text;
  final List<SieRow> rows;
  const SieVoucher(this.series, this.number, this.date, this.text, this.rows);

  /// The lines the file carries: lines of 0 kr are left out there.
  List<SieRow> get lines => [for (final r in rows) if (!r.amount.isZero) r];

  Money get debit => Money.sum(lines.map((r) => r.debit));
  Money get credit => Money.sum(lines.map((r) => r.credit));

  /// A verification must balance: debit and credit are equal.
  bool get balances => debit == credit;
}
