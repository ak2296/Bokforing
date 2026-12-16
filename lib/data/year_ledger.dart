import '../domain/ledger.dart';
import 'balances_store.dart';
import '../export/sie_export.dart';
import 'repository.dart';

/// The ledger for [from] to [to], built the way the SIE file is (no opening balances).
Future<Ledger> loadLedgerBetween(Repository repo, String from, String to) async => Ledger.of(SieExport.vouchers(
      fromIso: from,
      toIso: to,
      sales: await repo.dailySalesBetween(from, to),
      invoices: await repo.invoicesBetween('2000-01-01', to),
      online: await repo.onlineSalesBetween(from, to),
      billed: await repo.salesInvoicesBetween('2000-01-01', to),
      payslips: await repo.payslipsBetween(from, to),
      taxPayments: await repo.taxPaymentsBetween(from, to),
      deposits: await loadDeposits(repo),
      stock: await loadStockChanges(repo),
      form: await repo.companyForm(),
    ));
