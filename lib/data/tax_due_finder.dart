import '../domain/agi.dart';
import '../domain/dates.dart';
import '../domain/ledger.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/report_period.dart';
import '../domain/tax_matcher.dart';
import '../export/moms_xml.dart';
import '../export/sie_export.dart';
import '../domain/tax_dates.dart';
import 'accounting_settings.dart';
import 'repository.dart';
import 'vat_manual_store.dart';

/// The AGI months and moms periods that ended before [toIso] (and not long
/// before [fromIso]) and are not marked as paid, with what the app calculates
/// for each. For matching them against a bank file.
Future<List<TaxDue>> openTaxDues(Repository repo, String fromIso, String toIso) async {
  final from = SwedishDates.parseIso(fromIso), to = SwedishDates.parseIso(toIso);
  if (from == null || to == null) return const [];
  final dues = <TaxDue>[];
  final earliest = DateTime(from.year, from.month - 4, 1);

  final paidAgi = await repo.taxPaymentsOf(TaxPayment.agi);
  for (var d = DateTime(earliest.year, earliest.month, 1); d.isBefore(to); d = DateTime(d.year, d.month + 1, 1)) {
    final end = DateTime(d.year, d.month + 1, 0);
    if (!end.isBefore(to)) break;
    final tag = '${d.year}-${d.month.toString().padLeft(2, '0')}';
    if (paidAgi.containsKey(tag)) continue;
    final slips = await repo.payslipsBetween(SwedishDates.iso(d), SwedishDates.iso(end));
    if (slips.isEmpty) continue;
    final r = AgiReturn.fromPayslips(d.year, d.month, slips);
    if (r.toPay == 0) continue;
    dues.add(TaxDue(
        kind: TaxPayment.agi,
        tag: tag,
        label: 'Arbetsgivardeklaration ${SwedishDates.capitalize(SwedishDates.months[d.month - 1])} ${d.year}',
        amount: Money.kr(r.toPay),
        tax: Money.kr(r.totalTax),
        periodEnd: SwedishDates.iso(end),
        dueDate: SwedishDates.iso(r.dueDate)));
  }

  final profile = await repo.profile();
  final org = VatReturn.normaliseOrgNr(profile.orgNumber);
  if (org != null) {
    var kind = (await loadAccounting(repo)).kind;
    if (!VatReturn.supports(kind)) kind = PeriodKind.quarter;
    final startMonth = await repo.fiscalStartMonth();
    final form = await repo.companyForm();
    final paidVat = await repo.taxPaymentsOf(TaxPayment.moms);
    var p = ReportPeriod.containing(kind, earliest, startMonth);
    while (p.toDate.isBefore(to)) {
      if (!paidVat.containsKey(p.fileTag)) {
        final ledger = Ledger.of(SieExport.vouchers(
          fromIso: p.from,
          toIso: p.to,
          sales: await repo.dailySalesBetween(p.from, p.to),
          invoices: await repo.invoicesBetween('2000-01-01', p.to),
          online: await repo.onlineSalesBetween(p.from, p.to),
          billed: await repo.salesInvoicesBetween('2000-01-01', p.to),
          payslips: await repo.payslipsBetween(p.from, p.to),
          form: form,
        ));
        final r = VatReturn.fromLedger(ledger, p, org, manual: await loadVatManual(repo, p.fileTag));
        if (r.toPay != 0) {
          final due = vatDueDate(p.kind, p.toDate, form: form);
          dues.add(TaxDue(
              kind: TaxPayment.moms,
              tag: p.fileTag,
              label: 'Moms ${p.title}',
              amount: Money.kr(r.toPay),
              periodEnd: p.to,
              dueDate: due == null ? null : SwedishDates.iso(due)));
        }
      }
      p = p.step(1);
    }
  }
  return dues;
}
