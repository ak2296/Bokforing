part of '../models.dart';

/// A row in the history and "Senaste registreringar" lists.
class RegistrationSummary {
  final String kind; // 'invoice' or 'z'
  final int id;
  final String date;
  final Money amount;
  final Money vat;
  final String title;
  final bool confirmed;
  final DateTime createdAt;
  final bool paid;
  final String? dueDate;

  const RegistrationSummary({
    this.paid = false,
    this.dueDate,
    required this.kind,
    required this.id,
    required this.date,
    required this.amount,
    required this.vat,
    required this.title,
    required this.confirmed,
    required this.createdAt,
  });

  String get typeLabel => switch (kind) {
        'invoice' => paid && dueDate == null ? 'Kvitto' : 'Faktura',
        'online' => 'Onlineförsäljning',
        'payslip' => 'Lönebesked',
        'sale' => 'Försäljningsfaktura',
        _ => 'Z-rapport',
      };
}
