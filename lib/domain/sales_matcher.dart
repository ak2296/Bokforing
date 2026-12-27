import 'pay_method.dart';
import 'bank_statement.dart';
import 'dates.dart';
import 'models.dart';
import 'money.dart';
import 'text_patterns.dart';

/// Money in that pays one of the unpaid customer invoices.
class SalesMatch {
  final BankRow row;
  final SalesInvoice invoice;

  /// Only these are ticked at first: the OCR or invoice number is in the bank text,
  /// or the customer's name is and no other invoice or payment could be the one.
  final bool sure;
  final String? note;
  const SalesMatch(this.row, this.invoice, {required this.sure, this.note});
}

class SalesMatcher {
  const SalesMatcher._();

  static const _stopWords = {'aktiebolag', 'handelsbolag', 'kommanditbolag', 'sverige', 'svenska', 'nordic', 'group', 'scandinavia'};

  /// The amount must be the invoice total to the öre and the money may not come before
  /// the invoice date. A payment that an already paid invoice accounts for (same amount,
  /// same day) is left alone, so reading a file again does not pay the next invoice.
  static List<SalesMatch> match(List<BankRow> rows, List<SalesInvoice> sales) {
    final used = <BankRow>{};
    // Only what did not come in cash is in the bank file.
    Money banked(SalesInvoice s) => Money.sum(s.parts.where((p) => p.method == PayMethod.bank).map((p) => p.amount));
    for (final s in sales.where((s) => s.paid)) {
      final hit = rows.where((r) => !used.contains(r) && r.date == s.paidDate && r.amount == banked(s)).firstOrNull;
      if (hit != null) used.add(hit);
    }
    final open = [for (final s in sales) if (!s.paid && s.total > Money.zero) s]..sort((a, b) => a.invoiceDate.compareTo(b.invoiceDate));
    final pairs = <({BankRow row, SalesInvoice sale, int how})>[];
    for (final r in rows) {
      if (used.contains(r)) continue;
      for (final s in open) {
        final date = SwedishDates.parseIso(r.date), from = SwedishDates.parseIso(s.invoiceDate);
        if (r.amount != s.total || (date != null && from != null && date.isBefore(from))) continue;
        pairs.add((row: r, sale: s, how: _numbered(r, s) ? 2 : _named(r, s) ? 1 : 0));
      }
    }
    // Numbers first, then names; within each the oldest invoice, then the earliest payment.
    final order = [...pairs]..sort((a, b) {
        if (a.how != b.how) return b.how - a.how;
        final i = a.sale.invoiceDate.compareTo(b.sale.invoiceDate);
        return i != 0 ? i : a.row.date.compareTo(b.row.date);
      });
    final taken = <SalesInvoice>{};
    final matches = <SalesMatch>[];
    for (final p in order) {
      if (used.contains(p.row) || taken.contains(p.sale)) continue;
      used.add(p.row);
      taken.add(p.sale);
      final alone = pairs.where((x) => identical(x.row, p.row)).length == 1 && pairs.where((x) => identical(x.sale, p.sale)).length == 1;
      matches.add(SalesMatch(p.row, p.sale,
          sure: p.how == 2 || (p.how == 1 && alone),
          note: p.how < 2 && !alone ? 'Flera fakturor eller betalningar har samma belopp. Kontrollera.' : null));
    }
    matches.sort((a, b) => b.row.date.compareTo(a.row.date));
    return matches;
  }

  /// The OCR or invoice number as written, not inside a longer number.
  static bool _numbered(BankRow row, SalesInvoice s) {
    final text = row.text.toUpperCase();
    return [s.ocr, s.invoiceNumber].any((n) {
      final number = n.trim().toUpperCase();
      // Fewer than four digits could be anything.
      if (number.replaceAll(RegExp(r'\D'), '').length < 4) return false;
      return RegExp('(?<![0-9A-Z])${RegExp.escape(number)}(?![0-9A-Z])').hasMatch(text);
    });
  }

  static bool _named(BankRow row, SalesInvoice s) {
    final text = TextPatterns.normalize(row.text);
    return TextPatterns.normalize(s.customer)
        .split(RegExp(r'[^a-zåäöé0-9]+'))
        .any((w) => w.length >= 4 && !_stopWords.contains(w) && text.contains(w));
  }
}
