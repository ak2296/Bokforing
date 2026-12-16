import 'cost_types.dart';
import 'models.dart';
import 'money.dart';
import 'stock_count.dart';

/// One cost row of the resultatrapport.
class ResultCost {
  final String costType;
  final String label;
  final Money net;
  final int count;
  const ResultCost(this.costType, this.label, this.net, this.count);
}

/// A simple profit and loss for a period: sales and costs excl. VAT. Based
/// only on what is registered in the app; the accountant's books decide.
class ResultReport {
  final String title;
  final String fromIso;
  final String toIso;

  /// Cash register sales (Z-reports) excl. VAT.
  final Money cashSales;

  /// Online sales excl. the VAT printed on the partner's paper.
  final Money onlineSales;
  /// Invoices to customers excl. moms.
  final Money billedSales;
  final List<ResultCost> costs;

  /// Closing minus opening stock in the period. A larger stock lowers the cost of goods.
  final Money stockChange;

  const ResultReport({
    required this.title,
    required this.fromIso,
    required this.toIso,
    required this.cashSales,
    required this.onlineSales,
    this.billedSales = Money.zero,
    required this.costs,
    this.stockChange = Money.zero,
  });

  Money get sales => cashSales + onlineSales + billedSales;
  Money get totalCosts => Money.sum(costs.map((c) => c.net)) - stockChange;
  Money get result => sales - totalCosts;

  /// Invoices with no cost type, to remind the user to choose one.
  int get unclassified => costs.where((c) => c.costType.isEmpty).fold(0, (n, c) => n + c.count);

  factory ResultReport.build({
    required String title,
    required String fromIso,
    required String toIso,
    required List<DailySales> sales,
    required List<Invoice> invoices,
    List<OnlineSale> online = const [],
    List<SalesInvoice> billed = const [],
    List<StockChange> stock = const [],
  }) {
    bool inPeriod(String d) => d.compareTo(fromIso) >= 0 && d.compareTo(toIso) <= 0;
    final days = sales.where((s) => inPeriod(s.businessDate));
    final paid = online.where((o) => inPeriod(o.paymentDate));
    final bills = invoices.where((i) => inPeriod(i.bookingDate));
    final byType = <String, (Money, int)>{};
    for (final i in bills) {
      final key = CostType.byKey(i.costType) == null ? '' : i.costType;
      final prev = byType[key] ?? (Money.zero, 0);
      byType[key] = (prev.$1 + (i.total - i.vatTotal), prev.$2 + 1);
    }
    int order(String key) {
      final i = CostType.every.indexWhere((c) => c.key == key);
      return i < 0 ? CostType.every.length : i;
    }

    final keys = byType.keys.toList()..sort((a, b) => order(a).compareTo(order(b)));
    return ResultReport(
      title: title,
      fromIso: fromIso,
      toIso: toIso,
      cashSales: Money.sum(days.map((d) => d.detailedTotal - d.outputVat)),
      onlineSales: Money.sum(paid.map((o) => o.amount - o.vat)),
      billedSales: Money.sum(billed.where((b) => inPeriod(b.invoiceDate)).map((b) => b.net)),
      costs: [for (final k in keys) ResultCost(k, CostType.labelFor(k), byType[k]!.$1, byType[k]!.$2)],
      stockChange: Money.sum(stock.where((s) => inPeriod(s.date)).map((s) => s.amount)),
    );
  }
}
