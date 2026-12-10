import '../domain/models.dart';
import '../domain/money.dart';
import 'table_export.dart';

/// "Kassarapport": income in cash and by card. One row per Z-report day where the
/// report said something, and one per Svenska Spel week (its cash, and Att erhålla
/// or Att inbetala through the bank), as in Kassa denna månad.
ReportTable cashReportTable(List<DailySales> sales, String title, {List<OnlineSale> online = const []}) {
  final rows = <(String, String, Money?, Money?)>[
    for (final d in sales)
      if (d.hasCashData) (d.businessDate, d.zNumber ?? '', d.cash, d.card),
    for (final o in online)
      if (o.isGame) (o.paymentDate, 'Svenska Spel ${o.documentNumber}'.trim(), o.cash, o.settlement),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  String m(Money? v) => v == null ? '' : v.format(unit: false);
  Money sum(Money? Function((String, String, Money?, Money?)) f) => Money.sum(rows.map((r) => f(r) ?? Money.zero));
  return ReportTable(
    marked: true,
    title: 'Kassarapport $title',
    fileName: 'kassarapport',
    headers: const ['Datum', 'Underlag', 'Kontant (kr)', 'Kort och Swish (kr)'],
    rows: [for (final r in rows) [r.$1, r.$2, m(r.$3), m(r.$4)]],
    totals: ['Summa', '', m(sum((r) => r.$3)), m(sum((r) => r.$4))],
  );
}
