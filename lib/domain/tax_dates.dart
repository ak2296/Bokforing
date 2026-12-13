import 'models.dart';
import 'report_period.dart';

/// The last day to file and pay moms for a period that ended on [periodEnd], by
/// Skatteverket's rules for a turnover up to 40 million kronor (page "När ska jag
/// deklarera moms"). The money must be on the skattekonto that day.
///
/// - Month or quarter: the 12th of the second month after the period, the 17th in
///   January and August.
/// - A whole year: for an enskild firma without EU trade 12 May the year after; for an
///   aktiebolag by the year's end (digital filing): Jan–Apr 12 Dec, May–Jun 17 Jan,
///   Jul–Aug 12 Apr, Sep–Dec 17 Aug.
///
/// Moved past a weekend; holidays are not counted. Null for a period kind with no rule here
/// (half-year). Firms with EU trade or a broken year for an enskild firma have other dates:
/// the owner sees them in Skatteverket's service.
DateTime? vatDueDate(PeriodKind kind, DateTime periodEnd, {CompanyForm? form}) {
  DateTime past(DateTime d) {
    while (d.weekday > DateTime.friday) {
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return d;
  }

  switch (kind) {
    case PeriodKind.month:
    case PeriodKind.quarter:
      final m = DateTime(periodEnd.year, periodEnd.month + 2);
      return past(DateTime(m.year, m.month, m.month == 1 || m.month == 8 ? 17 : 12));
    case PeriodKind.year:
      if (form == CompanyForm.aktiebolag) {
        final e = periodEnd.month;
        if (e <= 4) return past(DateTime(periodEnd.year, 12, 12));
        if (e <= 6) return past(DateTime(periodEnd.year + 1, 1, 17));
        if (e <= 8) return past(DateTime(periodEnd.year + 1, 4, 12));
        return past(DateTime(periodEnd.year + 1, 8, 17));
      }
      return past(DateTime(periodEnd.year + 1, 5, 12));
    case PeriodKind.half:
      return null;
  }
}
