import '../domain/agi.dart';
import '../domain/models.dart';
import '../domain/sru_ink2.dart';
import '../domain/sru_ne.dart';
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

/// The income declaration draft of one financial year: NE for an enskild firma,
/// INK2 for an aktiebolag, neither while the company form is not chosen.
Future<({NeDraft? ne, Ink2Draft? ink2})> loadIncomeDraft(Repository repo, String yearFrom, String yearTo, CompanyForm? form) async {
  if (form == null) return (ne: null, ink2: null);
  final ledger = await loadLedgerBetween(repo, yearFrom, yearTo);
  final profile = await repo.profile();
  final year = DateTime.parse(yearTo).year;
  if (form == CompanyForm.enskildFirma) {
    return (ne: NeDraft.fromLedger(ledger, idNumber: personnummer12(profile.orgNumber, year) ?? '', name: profile.name, from: yearFrom, to: yearTo), ink2: null);
  }
  final opening = await loadBalances(repo);
  final usable = !opening.isEmpty && opening.date.compareTo(yearTo) <= 0;
  final ink2 = Ink2Draft.fromLedger(ledger,
      idNumber: employerId(profile.orgNumber, year) ?? '',
      name: profile.name,
      from: yearFrom,
      to: yearTo,
      opening: usable ? opening : null,
      balanceLedger: usable ? await loadLedgerBetween(repo, opening.date, yearTo) : null);
  return (ne: null, ink2: ink2);
}
