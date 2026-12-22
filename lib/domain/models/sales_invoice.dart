part of '../models.dart';

/// An invoice the owner sent to a customer. It is income: booked on the invoice date
/// (faktureringsmetoden) as a receivable until it is marked paid.
class SalesInvoice {
  final int? id;
  final String invoiceDate;
  final String? dueDate;
  final String customer;
  final String invoiceNumber;

  /// The OCR reference read from the invoice, when it has one.
  final String ocr;

  /// Including moms. Negative for a kreditfaktura.
  final Money total;

  /// The moms per rate; empty when the invoice has none.
  final List<InvoiceVatLine> vatLines;

  /// The day the money came in; null until then.
  final String? paidDate;
  final RecordMeta meta;

  const SalesInvoice({
    this.id,
    required this.invoiceDate,
    this.dueDate,
    this.customer = '',
    this.invoiceNumber = '',
    this.ocr = '',
    required this.total,
    this.vatLines = const [],
    this.paidDate,
    required this.meta,
  });

  Money get vatTotal => Money.sum(vatLines.map((l) => l.vat));
  Money get net => total - vatTotal;
  bool get paid => paidDate != null;
}
