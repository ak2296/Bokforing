part of '../models.dart';

/// One category amount on a day. Name and VAT rate are snapshots taken when
/// the day was saved, so later category edits never change old records.
class SalesItem {
  final int? categoryId;
  final String categoryName;
  final VatRate vat;
  final Money amount;
  final String? sourceLabel;

  const SalesItem({
    this.categoryId,
    required this.categoryName,
    required this.vat,
    required this.amount,
    this.sourceLabel,
  });

  Money get vatAmount => VatCalculator.vatFromGross(amount, vat);
  Money get netAmount => amount - vatAmount;
}

class DailySales {
  final int? id;
  final String businessDate;
  final String? zNumber;
  final Money reportedTotal;
  final List<SalesItem> items;
  final String note;
  final RecordMeta meta;

  /// What the report says about payments; null when not saved. [card] includes Swish.
  final Money? card;
  final Money? cash;

  const DailySales({
    this.card,
    this.cash,
    this.id,
    required this.businessDate,
    this.zNumber,
    required this.reportedTotal,
    required this.items,
    this.note = '',
    required this.meta,
  });

  Money get detailedTotal => Money.sum(items.map((i) => i.amount));

  /// True when a payment figure is saved.
  bool get hasCashData => card != null || cash != null;
  Money get outputVat => Money.sum(items.map((i) => i.vatAmount));
  Money get difference => detailedTotal - reportedTotal;

  /// True when the difference is worth a warning (1 kr or more).
  bool get hasDifference => difference.abs() >= Money.ignoredDifference;
}
