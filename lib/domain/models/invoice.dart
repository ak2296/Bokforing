part of '../models.dart';

class InvoiceVatLine {
  final VatRate rate;
  final Money vat;
  final Money? net;
  final Money? gross;

  /// True when the VAT was calculated by the app rather than printed.
  final bool calculated;

  const InvoiceVatLine({
    required this.rate,
    required this.vat,
    this.net,
    this.gross,
    this.calculated = false,
  });
}

class Invoice {
  final int? id;
  final String invoiceDate;
  final String supplier;
  final String invoiceNumber;
  final Money total;
  final Money vatTotal;
  final bool vatCalculated;
  final String? dueDate;
  final String ocrReference;
  final List<InvoiceVatLine> vatLines;
  final RecordMeta meta;

  /// A receipt (kvitto) or an invoice stamped BETALD is paid; an invoice to
  /// pay is unpaid until the user marks it as paid.
  final bool paid;
  final String? paidDate;
  final String bankgiro;
  final String plusgiro;

  /// [CostType.key], or '' when not chosen.
  final String costType;

  /// How it was paid (matters for the books when [paid]); [PayMethod.bank] until chosen.
  /// With a split payment this is the method of the biggest part.
  final PayMethod payMethod;

  /// When the payment was split (part cash, part card): the parts, adding up to [total].
  /// Empty when the whole amount was paid one way.
  final List<PaymentPart> paymentSplit;

  /// What was paid in which way: the split, or the whole amount with [payMethod].
  List<PaymentPart> get parts => paymentSplit.length > 1 ? paymentSplit : [PaymentPart(payMethod, total)];

  /// The part paid from the company's bank or card; zero when none was.
  Money get bankPart => Money.sum(parts.where((p) => p.method == PayMethod.bank).map((p) => p.amount));

  /// "Kontant 500 + Bank / kort 750" for a split, the method's name otherwise.
  String get payLabel => paymentSplit.length > 1
      ? [for (final p in paymentSplit) '${p.method.label} ${p.amount.format(unit: false, compact: true)}'].join(' + ')
      : payMethod.label;

  /// The day the expense counts on in reports, moms and SIE: the due date
  /// (förfallodatum) when there is one, otherwise the document date. A
  /// receipt has no due date, so it counts on its own date.
  String get bookingDate => (dueDate != null && dueDate!.isNotEmpty) ? dueDate! : invoiceDate;

  const Invoice({
    this.costType = '',
    this.payMethod = PayMethod.bank,
    this.paymentSplit = const [],
    this.paid = false,
    this.paidDate,
    this.bankgiro = '',
    this.plusgiro = '',
    this.id,
    required this.invoiceDate,
    this.supplier = '',
    this.invoiceNumber = '',
    required this.total,
    required this.vatTotal,
    this.vatCalculated = false,
    this.dueDate,
    this.ocrReference = '',
    this.vatLines = const [],
    required this.meta,
  });
}
