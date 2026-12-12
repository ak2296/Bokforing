part of '../models.dart';

/// What was paid to (or got back from) skattekontot for one period: the AGI of a
/// month or the moms of a month, quarter or year. It is the bank payment the
/// owner confirms, so the bank balance and the debts follow it.
class TaxPayment {
  static const agi = 'agi';
  static const moms = 'moms';

  /// The estimated tax on the year's result of an aktiebolag, booked at the year end
  /// (not a payment): [tag] is the year, [paidDate] the last day of the financial year.
  static const yearTax = 'abskatt';

  final int? id;

  /// [agi] or [moms].
  final String kind;

  /// The period: `2026-11` for a month, `2026-K4` for a quarter, `2026` for a year.
  final String tag;
  final String paidDate;

  /// Paid out of the bank; negative when the money came back (moms refund).
  final Money amount;

  /// For [agi]: the part that is withheld tax. The rest is arbetsgivaravgift.
  final Money tax;
  final String source;

  const TaxPayment({this.id, required this.kind, required this.tag, required this.paidDate, required this.amount, this.tax = Money.zero, this.source = 'manual'});
}
