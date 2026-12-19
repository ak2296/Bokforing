import '../data/balances_store.dart';
import '../domain/balances.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/reports.dart';
import 'app_controller.dart';
import 'settings_keys.dart';

/// Year + month, with navigation helpers.
class YearMonth {
  final int year;
  final int month;
  const YearMonth(this.year, this.month);

  factory YearMonth.now() {
    final n = DateTime.now();
    return YearMonth(n.year, n.month);
  }

  YearMonth get previous => month == 1 ? YearMonth(year - 1, 12) : YearMonth(year, month - 1);
  YearMonth get next => month == 12 ? YearMonth(year + 1, 1) : YearMonth(year, month + 1);
  String get firstDay => '${SwedishDates.monthKey(year, month)}-01';
  String get lastDay => '${SwedishDates.monthKey(year, month)}-31';
  String get title => SwedishDates.monthTitle(year, month);

  @override
  bool operator ==(Object other) => other is YearMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);
}

class MonthData {
  final BusinessProfile profile;
  final List<Category> categories;
  final List<DailySales> sales;
  final List<Invoice> invoices;
  final List<OnlineSale> online;
  final MonthlyReport report;

  /// "Avrunda utgifter" is on: [report] adds up whole kronor. [invoices] stay
  /// exact, so what is missing on an invoice is judged on the real amounts.
  final bool rounded;

  /// The month's lönebesked (by payout date). They are in [report] as
  /// expenses, but not in [invoices].
  final List<Payslip> payslips;

  /// The month's invoices to customers (by invoice date).
  final List<SalesInvoice> billed;

  /// Cash carried to the bank in the month.
  final List<CashDeposit> deposits;
  const MonthData(this.profile, this.categories, this.sales, this.invoices, this.online, this.report,
      {this.rounded = false, this.payslips = const [], this.billed = const [], this.deposits = const []});

  /// [upToDay]: only the days 1 to that day of the month, for a like-for-like
  /// comparison with a month that is not over yet.
  static Future<MonthData> load(AppController c, YearMonth ym, {int? upToDay}) async {
    final to = upToDay == null ? ym.lastDay : '${SwedishDates.monthKey(ym.year, ym.month)}-${upToDay.toString().padLeft(2, '0')}';
    final repo = c.repo;
    final profile = await repo.profile();
    final cats = await repo.categories(includeInactive: true);
    final sales = await repo.dailySalesBetween(ym.firstDay, to);
    final invoices = await repo.invoicesBetween(ym.firstDay, to);
    final online = await repo.onlineSalesBetween(ym.firstDay, to);
    final billed = await repo.salesInvoicesBetween(ym.firstDay, to);
    final rounded = await repo.boolSetting(SettingsKeys.roundExpenses);
    final payslips = await repo.payslipsBetween(ym.firstDay, to);
    final deposits = [
      for (final d in await loadDeposits(repo))
        if (d.date.compareTo(ym.firstDay) >= 0 && d.date.compareTo(to) <= 0) d,
    ];
    final expenses = [
      ...invoices,
      for (final p in payslips) ...p.asExpenses(),
    ];
    final report = const ReportGenerator().monthly(
        year: ym.year,
        month: ym.month,
        categories: cats,
        sales: sales,
        invoices: [for (final i in expenses) i.forShow(rounded)],
        online: online,
        billed: billed);
    return MonthData(profile, cats, sales, invoices, online, report, rounded: rounded, payslips: payslips, billed: billed, deposits: deposits);
  }
}
