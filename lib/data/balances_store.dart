import '../app/settings_keys.dart';
import '../domain/balances.dart';
import '../domain/stock_count.dart';
import '../export/sie_export.dart';
import 'repository.dart';
import 'year_ledger.dart';

/// The first day of the financial year that [now] falls in, as an ISO date.
String fiscalYearStartIso(DateTime now, int startMonth) {
  final year = now.month >= startMonth ? now.year : now.year - 1;
  return '$year-${startMonth.toString().padLeft(2, '0')}-01';
}

/// The opening balances the owner entered (none yet gives an empty set dated
/// at the start of the current financial year).
///
/// Cash that was counted later is worked back here, so it follows the records.
Future<OpeningBalances> loadBalances(Repository repo) async {
  final start = await repo.fiscalStartMonth();
  var b = OpeningBalances.decode(await repo.setting(SettingsKeys.openingBalances),
      fallbackDate: fiscalYearStartIso(DateTime.now(), start));
  for (final e in b.entries) {
    final day = e.countDate;
    if (e.counted == null || day == null || day.compareTo(b.date) < 0) continue;
    final moved = (await loadLedgerBetween(repo, b.date, day)).balanceOf(SieExport.cash);
    b = b.withEntry(e.withAmount(e.counted! - moved));
  }
  return b;
}

// shortcut: kept in settings (part of the backup); a table if a business makes thousands.
Future<List<CashDeposit>> loadDeposits(Repository repo) async => CashDeposit.decodeAll(await repo.setting(SettingsKeys.cashDeposits));

Future<List<ClosingStock>> loadClosingStocks(Repository repo) async => ClosingStock.decodeAll(await repo.setting(SettingsKeys.closingStocks));

Future<void> saveClosingStocks(Repository repo, List<ClosingStock> all) => repo.setSetting(SettingsKeys.closingStocks, ClosingStock.encodeAll(all));

/// What the year-end stock counts change in the books. Read straight from the saved opening
/// balances: [loadBalances] works out the cash through the ledger, which needs this.
Future<List<StockChange>> loadStockChanges(Repository repo) async {
  final start = await repo.fiscalStartMonth();
  final opening = OpeningBalances.decode(await repo.setting(SettingsKeys.openingBalances),
      fallbackDate: fiscalYearStartIso(DateTime.now(), start));
  return stockChanges(opening, await loadClosingStocks(repo));
}

Future<void> saveDeposits(Repository repo, List<CashDeposit> all) => repo.setSetting(SettingsKeys.cashDeposits, CashDeposit.encodeAll(all));

Future<void> saveBalances(Repository repo, OpeningBalances b) => repo.setSetting(SettingsKeys.openingBalances, b.encode());
