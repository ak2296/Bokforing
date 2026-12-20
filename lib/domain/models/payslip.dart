part of '../models.dart';

/// A lönebesked (payslip) for one employee and one month. It is a cost of the
/// company: bruttolön plus arbetsgivaravgift. The preliminary tax is withheld
/// from the bruttolön, so it is kept (it is reported to Skatteverket) but is
/// not a cost on top.
class Payslip {
  final int? id;
  final String employeeName;
  final String personnummer;

  /// The pay period, kept for later use. Dates as `2026-10-01`, or null.
  final String? periodFrom;
  final String? periodTo;

  /// The day the pay was paid out. This is the date the cost belongs to, also
  /// when it falls before the period.
  final String payoutDate;
  final Money gross;
  final Money employerFee;

  /// Preliminär skatt, withheld from the bruttolön.
  final Money tax;
  final RecordMeta meta;

  /// How the net pay was paid out; cash is paid in whole kronor.
  final PayMethod payMethod;

  /// When the pay was split (part cash, part bank): the parts, adding up to [net]. Empty when not split.
  final List<PaymentPart> paymentSplit;

  /// Extra lines on the lönebesked: keys from [detailLabels]. Only [savedDetails] are stored.
  final Map<String, String> details;

  /// Kept from one month to the next; hours and semester days are for the paper only.
  static const savedDetails = ['anstnr', 'adress', 'skattesats'];

  static const detailLabels = {
    'anstnr': 'Anställningsnummer',
    'adress': 'Den anställdes adress',
    'skattesats': 'Skattesats (%)',
    'arbetad': 'Arbetad tid (tim)',
    'overtid': 'Övertid (tim)',
    'franvaro': 'Frånvaro (tim)',
    'flextid': 'Flextid (tim)',
    'sembetalda': 'Betalda semesterdagar',
    'semobetalda': 'Obetalda semesterdagar',
    'semsparade': 'Sparade semesterdagar',
  };

  const Payslip({
    this.id,
    required this.payoutDate,
    required this.gross,
    required this.employerFee,
    required this.tax,
    required this.meta,
    this.employeeName = '',
    this.personnummer = '',
    this.periodFrom,
    this.periodTo,
    this.payMethod = PayMethod.bank,
    this.paymentSplit = const [],
    this.details = const {},
  });

  /// What the payslip costs the company.
  Money get cost => gross + employerFee;

  /// What the employee gets: bruttolön minus preliminär skatt.
  Money get net => gross - tax;

  /// What was paid out in which way: the split, or all of [net] with [payMethod].
  List<PaymentPart> get parts => paymentSplit.length > 1 ? paymentSplit : [PaymentPart(payMethod, net)];

  /// What cash payment adds to the pay: the cash part is paid in whole kronor.
  Money get cashRounding => Money.sum(parts.where((p) => p.method == PayMethod.cash).map((p) => p.amount.roundedToKr() - p.amount));

  /// The bruttolön as the reports count it, with the cash part in whole kronor.
  Money get shownGross => gross + cashRounding;

  /// The cost as shown; with [all] ("Avrunda utgifter") in whole kronor.
  Money shownCost(bool all) => all ? shownGross.roundedToKr() + employerFee : shownGross + employerFee;

  /// The cost as two paid expenses without moms (Löner and Sociala avgifter),
  /// so reports and the resultatrapport add them up like any expense. They
  /// are for reports only, never saved and never shown as invoices.
  List<Invoice> asExpenses() => [
        Invoice(
          invoiceDate: payoutDate,
          supplier: employeeName,
          total: shownGross,
          vatTotal: Money.zero,
          costType: 'loner',
          paid: true,
          paidDate: payoutDate,
          meta: meta,
        ),
        Invoice(
          invoiceDate: payoutDate,
          supplier: employeeName,
          total: employerFee,
          vatTotal: Money.zero,
          costType: 'sociala',
          paid: true,
          paidDate: payoutDate,
          meta: meta,
        ),
      ];
}
