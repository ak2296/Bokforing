import '../domain/agi.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import 'table_export.dart';

String _kr(Money m) => m.format(unit: false);

/// Arbetsgivarunderlag: each person's lön, withheld tax and arbetsgivaravgift per
/// month, for the redovisare. No personnummer.
ReportTable agiUnderlag(String period, List<AgiReturn> months) {
  final rows = <List<String>>[];
  var gross = Money.zero, tax = Money.zero, fee = Money.zero;
  for (final m in months) {
    for (final p in m.persons) {
      rows.add([SwedishDates.capitalize(SwedishDates.months[m.month - 1]), p.name, _kr(p.gross), _kr(p.tax), _kr(p.fee)]);
      gross += p.gross;
      tax += p.tax;
      fee += p.fee;
    }
  }
  return ReportTable(
    title: 'Arbetsgivarunderlag $period',
    fileName: 'arbetsgivarunderlag',
    headers: const ['Månad', 'Anställd', 'Bruttolön (kr)', 'Avdragen skatt (kr)', 'Arbetsgivaravgift (kr)'],
    rows: rows,
    totals: ['Summa', '', _kr(gross), _kr(tax), _kr(fee)],
  );
}

/// What was paid to (or got back from) skattekontot in the period.
ReportTable taxPaymentsTable(String period, List<TaxPayment> payments, String Function(TaxPayment) label) {
  var sum = Money.zero;
  for (final p in payments) {
    sum += p.amount;
  }
  return ReportTable(
    title: 'Betalningar till Skatteverket $period',
    fileName: 'betalningar_skatteverket',
    headers: const ['Betaldatum', 'Avser', 'Belopp (kr)', 'Hittad i'],
    rows: [
      for (final p in payments) [p.paidDate, label(p), _kr(p.amount), p.source == 'bank' ? 'Bankfil' : 'Inskriven'],
    ],
    totals: ['Summa', '', _kr(sum), ''],
  );
}

/// "Arbetsgivardeklaration november 2026", "Moms kvartal 3 2026".
String taxPaymentLabel(TaxPayment p) {
  final y = p.tag.substring(0, 4);
  String month() => '${SwedishDates.months[int.parse(p.tag.substring(5, 7)) - 1]} $y';
  if (p.kind == TaxPayment.agi) return 'Arbetsgivardeklaration ${month()}';
  if (p.tag.contains('-K')) return 'Moms kvartal ${p.tag.substring(6)} $y';
  return p.tag.length == 7 ? 'Moms ${month()}' : 'Moms $y';
}
