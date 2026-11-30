part of '../models.dart';

/// A user-defined sales category from the Z-report, e.g. "Mat" at 6 %.
class Category {
  final int? id;
  final String name;
  final VatRate vat;
  final int sortOrder;
  final bool active;

  const Category({
    this.id,
    required this.name,
    required this.vat,
    this.sortOrder = 0,
    this.active = true,
  });

  Category copyWith({String? name, VatRate? vat, int? sortOrder, bool? active}) => Category(
        id: id,
        name: name ?? this.name,
        vat: vat ?? this.vat,
        sortOrder: sortOrder ?? this.sortOrder,
        active: active ?? this.active,
      );
}
