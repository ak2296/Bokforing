part of '../models.dart';

/// A payout from a delivery partner (e.g. Foodora), after their commission.
/// It adds to the month's total sales but carries no VAT figure, since the
/// paid amount does not show the VAT on the underlying sales.
class OnlineSale {
  final int? id;
  final String paymentDate;
  final String partner;
  final String documentNumber;
  final Money amount;

  /// Output VAT included in [amount], when the partner's paper shows it
  /// (a självfaktura). Zero for a payout after commission.
  final Money vat;
  final VatRate? vatRate;

  /// Svenska Spel's weekly Redovisning for a gaming machine: [amount] is "Er andel"
  /// (the shop's commission, no moms), [cash] is "Summa kontanter" (the machine's
  /// cash the shop kept, minus when it paid out more than came in) and
  /// [settlement] is "Att erhålla" (plus) or "Att inbetala" (minus), moved in the
  /// bank on [settleDate] ("Tillhanda"). Null for a delivery partner's payout.
  final Money? cash;
  final Money? settlement;
  final String? settleDate;
  final RecordMeta meta;

  const OnlineSale({
    this.id,
    required this.paymentDate,
    required this.partner,
    this.documentNumber = '',
    required this.amount,
    this.vat = Money.zero,
    this.vatRate,
    this.cash,
    this.settlement,
    this.settleDate,
    required this.meta,
  });

  bool get isGame => cash != null;

  /// What cash and bank together leave over the commission: Svenska Spel's rounding.
  Money get rounding => isGame ? cash! + (settlement ?? Money.zero) - amount : Money.zero;
}
