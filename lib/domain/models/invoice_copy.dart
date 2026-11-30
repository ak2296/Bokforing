part of '../models.dart';

extension InvoiceCopy on Invoice {
  /// A copy with other payment details or a new scan link; everything else
  /// is kept as it is.
  Invoice copyWith(
          {bool? paid,
          String? paidDate,
          bool clearPaidDate = false,
          RecordMeta? meta,
          int? id,
          PayMethod? payMethod,
          List<PaymentPart>? paymentSplit}) =>
      Invoice(
        id: id ?? this.id,
        invoiceDate: invoiceDate,
        supplier: supplier,
        invoiceNumber: invoiceNumber,
        total: total,
        vatTotal: vatTotal,
        vatCalculated: vatCalculated,
        dueDate: dueDate,
        ocrReference: ocrReference,
        vatLines: vatLines,
        meta: meta ?? this.meta,
        paid: paid ?? this.paid,
        paidDate: clearPaidDate ? null : (paidDate ?? this.paidDate),
        bankgiro: bankgiro,
        plusgiro: plusgiro,
        costType: costType,
        payMethod: payMethod ?? this.payMethod,
        paymentSplit: paymentSplit ?? this.paymentSplit,
      );

  /// A copy with summa and moms in whole kronor, for reports and lists when
  /// "Avrunda utgifter" is on. Never saved, and never used for payment,
  /// SIE, matching with the bank or checks of what is missing.
  Invoice roundedToKr() => Invoice(
        id: id,
        invoiceDate: invoiceDate,
        supplier: supplier,
        invoiceNumber: invoiceNumber,
        total: total.roundedToKr(),
        vatTotal: vatTotal.roundedToKr(),
        vatCalculated: vatCalculated,
        dueDate: dueDate,
        ocrReference: ocrReference,
        vatLines: vatLines,
        meta: meta,
        paid: paid,
        paidDate: paidDate,
        bankgiro: bankgiro,
        plusgiro: plusgiro,
        costType: costType,
        payMethod: payMethod,
        paymentSplit: paymentSplit,
      );

  /// What the reports need but the invoice lacks, in Swedish, e.g.
  /// `['kostnadstyp', 'moms']`. Empty when the invoice is complete.
  List<String> get missingFields => [
        if (costType.isEmpty) 'kostnadstyp',
        if (supplier.trim().isEmpty) 'leverantör',
        if (invoiceDate.trim().isEmpty) 'datum',
        if (total.isZero) 'belopp',
        // A 0 % row under "Moms per momssats" is the user's word that the paper has no moms.
        if (vatTotal.isZero && !vatLines.any((l) => l.rate.basisPoints == 0)) 'moms',
      ];

  bool get isIncomplete => missingFields.isNotEmpty;
}
