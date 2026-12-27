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
        paidOnPaper: !clearPaidDate && paidOnPaper,
        bankgiro: bankgiro,
        plusgiro: plusgiro,
        costType: costType, euPurchase: euPurchase, fxNote: fxNote,
        payMethod: payMethod ?? this.payMethod,
        paymentSplit: paymentSplit ?? this.paymentSplit,
      );

  /// A copy with summa in whole kronor (moms and arbetsgivaravgift stay exact), for reports and lists when
  /// "Avrunda utgifter" is on. Never saved, and never used for payment,
  /// SIE, matching with the bank or checks of what is missing.
  Invoice roundedToKr() => Invoice(
        id: id,
        invoiceDate: invoiceDate,
        supplier: supplier,
        invoiceNumber: invoiceNumber,
        // Arbetsgivaravgift (sociala) and moms are never rounded, only the total of other costs.
        total: costType == 'sociala' ? total : total.roundedToKr(),
        vatTotal: vatTotal,
        vatCalculated: vatCalculated,
        dueDate: dueDate,
        ocrReference: ocrReference,
        vatLines: vatLines,
        meta: meta,
        paid: paid,
        paidDate: paidDate,
        paidOnPaper: paidOnPaper,
        bankgiro: bankgiro,
        plusgiro: plusgiro,
        costType: costType, euPurchase: euPurchase, fxNote: fxNote,
        payMethod: payMethod,
        paymentSplit: paymentSplit,
      );

  /// What reports and lists show: whole kronor when [all] ("Avrunda utgifter"),
  /// and always for what was paid in cash, as no öre are paid in cash. A split
  /// payment rounds its cash part only; the total follows it.
  Invoice forShow(bool all) => all ? roundedToKr() : cashRounded();

  /// This invoice with what was paid in cash in whole kronor.
  Invoice cashRounded() {
    if (!paid) return this;
    if (paymentSplit.length <= 1) return payMethod == PayMethod.cash ? roundedToKr() : this;
    final parts = [for (final p in paymentSplit) p.method == PayMethod.cash ? PaymentPart(p.method, p.amount.roundedToKr()) : p];
    final diff = Money.sum(parts.map((p) => p.amount)) - Money.sum(paymentSplit.map((p) => p.amount));
    if (diff.isZero) return this;
    return Invoice(
      id: id, invoiceDate: invoiceDate, supplier: supplier, invoiceNumber: invoiceNumber,
      total: total + diff, vatTotal: vatTotal, vatCalculated: vatCalculated, dueDate: dueDate,
      ocrReference: ocrReference, vatLines: vatLines, meta: meta, paid: paid, paidDate: paidDate, paidOnPaper: paidOnPaper,
      bankgiro: bankgiro, plusgiro: plusgiro, costType: costType, euPurchase: euPurchase, fxNote: fxNote, payMethod: payMethod, paymentSplit: parts,
    );
  }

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
