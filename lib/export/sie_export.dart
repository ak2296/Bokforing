import 'dart:typed_data';

import '../domain/balances.dart';
import '../domain/cost_types.dart';
import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/sie_import.dart';
import '../domain/stock_count.dart';
import '../domain/vat.dart';
import '../domain/voucher.dart';

// The verification types live in domain; exported here so existing imports keep working.
export '../domain/voucher.dart' show SieRow, SieVoucher;

/// SIE 4 file (Swedish standard) with one verification per Z-report, online
/// sale, invoice and invoice payment, on BAS accounts. Fortnox, Visma, Bokio
/// and accountants read it. Only what is registered in the app is exported.
class SieExport {
  static const cash = 1910;
  static const bank = 1930;
  static const partnerReceivable = 1510;
  static const supplierDebt = 2440;
  static const inputVat = 2641;
  static const unspecifiedSales = 3000;
  static const rounding = 3740;
  static const personalTax = 2710;
  static const socialFeesDebt = 2731;
  static const vatSettlement = 2650;
  static const taxCost = 8910;
  static const taxDebt = 2512;
  static const stockAccount = 1460;
  static const stockChangeAccount = 4960;

  static const _accountNames = {
    1510: 'Kundfordringar',
    1460: 'Lager av handelsvaror',
    4960: 'Förändring av lager av handelsvaror',
    1910: 'Kassa',
    3740: 'Öres- och kronutjämning',
    1930: 'Företagskonto',
    2710: 'Personalskatt',
    2731: 'Avräkning lagstadgade sociala avgifter',
    2650: 'Redovisningskonto för moms',
    8910: 'Skatt som belastar årets resultat',
    2512: 'Beräknad skatt på årets resultat',
    7010: 'Löner',
    7510: 'Lagstadgade sociala avgifter',
    2018: 'Egen insättning',
    2440: 'Leverantörsskulder',
    2893: 'Skulder till närstående personer',
    2611: 'Utgående moms på försäljning inom Sverige, 25 %',
    2621: 'Utgående moms på försäljning inom Sverige, 12 %',
    2631: 'Utgående moms på försäljning inom Sverige, 6 %',
    2641: 'Debiterad ingående moms',
    2614: 'Utgående moms, omvänd skattskyldighet, 25 %',
    2624: 'Utgående moms, omvänd skattskyldighet, 12 %',
    2634: 'Utgående moms, omvänd skattskyldighet, 6 %',
    2645: 'Beräknad ingående moms på förvärv från utlandet',
    4599: 'Justering, omvänd moms',
    4515: 'Inköp av varor från annat EU-land, 25 %',
    4516: 'Inköp av varor från annat EU-land, 12 %',
    4517: 'Inköp av varor från annat EU-land, 6 %',
    4535: 'Inköp av tjänster från annat EU-land, 25 %',
    4536: 'Inköp av tjänster från annat EU-land, 12 %',
    4537: 'Inköp av tjänster från annat EU-land, 6 %',
    3000: 'Försäljning',
    3001: 'Försäljning inom Sverige, 25 % moms',
    3002: 'Försäljning inom Sverige, 12 % moms',
    3003: 'Försäljning inom Sverige, 6 % moms',
    3004: 'Försäljning inom Sverige, momsfri',
  };

  static int salesAccount(VatRate r) => switch (r.basisPoints) {
        2500 => 3001,
        1200 => 3002,
        600 => 3003,
        0 => 3004,
        _ => unspecifiedSales,
      };

  static int? outputVatAccount(VatRate r) => switch (r.basisPoints) {
        2500 => 2611,
        1200 => 2621,
        600 => 2631,
        _ => null,
      };

  /// The verifications the file holds, in file order and with the numbers they
  /// get there. The preview in the app shows exactly these.
  static List<SieVoucher> vouchers({
    required String fromIso,
    required String toIso,
    required List<DailySales> sales,
    required List<Invoice> invoices,
    List<OnlineSale> online = const [],
    List<SalesInvoice> billed = const [],
    List<Payslip> payslips = const [],
    List<TaxPayment> taxPayments = const [],
    List<CashDeposit> deposits = const [],
    List<StockChange> stock = const [],
    CompanyForm? form,
  }) {
    bool inPeriod(String? d) => d != null && d.compareTo(fromIso) >= 0 && d.compareTo(toIso) <= 0;
    final vers = <_Ver>[];

    for (final day in sales.where((s) => inPeriod(s.businessDate))) {
      final gross = <int, Money>{}, vat = <int, Money>{};
      for (final item in day.items) {
        final bp = item.vat.basisPoints;
        gross[bp] = (gross[bp] ?? Money.zero) + item.amount;
        vat[bp] = (vat[bp] ?? Money.zero) + item.vatAmount;
      }
      final v = _Ver('A', day.businessDate, 'Dagskassa${day.zNumber == null ? '' : ' Z ${day.zNumber}'}');
      // Card and Swish reach the bank, the rest of the day is cash in the till. Without a
      // saved split everything goes to Kassa, as before.
      final cardPart = day.card;
      if (cardPart != null && cardPart.ore > 0 && cardPart.ore <= day.detailedTotal.ore) {
        v.add(bank, cardPart);
        if (day.detailedTotal != cardPart) v.add(cash, day.detailedTotal - cardPart);
      } else {
        v.add(cash, day.detailedTotal);
      }
      for (final bp in gross.keys) {
        final rate = VatRate(bp);
        final vatAcc = outputVatAccount(rate);
        final vatPart = vatAcc == null ? Money.zero : vat[bp]!;
        v.add(salesAccount(rate), -(gross[bp]! - vatPart));
        if (vatAcc != null) v.add(vatAcc, -vatPart);
      }
      vers.add(v);
    }

    for (final o in online.where((o) => inPeriod(o.paymentDate))) {
      if (o.isGame) {
        // Svenska Spel: the machine's cash stays in the till, the rest moves in the bank;
        // together they are the commission, give or take Svenska Spel's rounding.
        final v = _Ver('B', o.paymentDate, 'Svenska Spel ${o.documentNumber}'.trim());
        v.add(cash, o.cash!);
        if (!(o.settlement ?? Money.zero).isZero) v.add(bank, o.settlement!);
        v.add(salesAccount(VatRate.zero), -o.amount);
        if (!o.rounding.isZero) v.add(rounding, -o.rounding);
        vers.add(v);
        continue;
      }
      final v = _Ver('B', o.paymentDate, 'Onlineförsäljning ${o.partner} ${o.documentNumber}'.trim());
      v.add(partnerReceivable, o.amount);
      final rate = o.vatRate;
      final vatAcc = rate == null ? null : outputVatAccount(rate);
      if (vatAcc != null && !o.vat.isZero) {
        v.add(salesAccount(rate!), -(o.amount - o.vat));
        v.add(vatAcc, -o.vat);
      } else {
        v.add(rate == VatRate.zero ? salesAccount(VatRate.zero) : unspecifiedSales, -o.amount);
      }
      vers.add(v);
    }

    // The owner's own invoices to customers: income and a receivable on the invoice date,
    // the money in the bank on the day it was paid (also for an invoice from before).
    for (final b in billed) {
      final text = [b.customer, if (b.invoiceNumber.isNotEmpty) 'nr ${b.invoiceNumber}'].join(' ').trim();
      if (inPeriod(b.invoiceDate)) {
        final v = _Ver('G', b.invoiceDate, text.isEmpty ? 'Försäljningsfaktura' : text)..add(partnerReceivable, b.total);
        var rest = b.total;
        for (final l in b.vatLines) {
          final vatAcc = outputVatAccount(l.rate);
          if (vatAcc == null || l.vat.isZero) continue;
          final net = l.net ?? Money((l.vat.ore * 10000 / l.rate.basisPoints).round());
          v.add(salesAccount(l.rate), -net);
          v.add(vatAcc, -l.vat);
          rest -= net + l.vat;
        }
        // Without moms, or what the rates do not explain (rounding): sales without moms.
        if (rest.ore.abs() > 100 || b.vatTotal.isZero) {
          v.add(salesAccount(VatRate.zero), -rest);
        } else if (!rest.isZero) {
          v.add(rounding, -rest);
        }
        vers.add(v);
      }
      if (inPeriod(b.paidDate)) {
        final v = _Ver('G', b.paidDate!, 'Betalning ${text.isEmpty ? 'försäljningsfaktura' : text}');
        for (final part in b.parts) {
          v.add(part.method.account(form), part.amount);
        }
        vers.add(v..add(partnerReceivable, -b.total));
      }
    }

    for (final i in invoices) {
      final cost = CostType.byKey(i.costType) ?? CostType.other;
      final text = [i.supplier, if (i.invoiceNumber.isNotEmpty) 'nr ${i.invoiceNumber}'].join(' ').trim();
      // Paid on the day (kvitto): straight from where the money came: the bank,
      // the till or the owner's own money. Otherwise a debt until it is paid.
      final paidAtOnce = i.paid && (i.paidDate == null || i.paidDate == i.bookingDate);
      final parts = i.parts;
      if (inPeriod(i.bookingDate)) {
        final v = _Ver('C', i.bookingDate, text.isEmpty ? 'Leverantörsfaktura' : text);
        final eu = i.reverseCharge;
        if (eu == null) {
          v.add(cost.account, i.total - i.vatTotal, name: cost.label);
          if (!i.vatTotal.isZero) v.add(inputVat, i.vatTotal);
        } else {
          // Reverse charge: the buyer reports the moms and deducts the same amount.
          final step = switch (eu.rate.basisPoints) { 1200 => 1, 600 => 2, _ => 0 };
          final vat = VatCalculator.vatFromNet(i.total, eu.rate);
          // The cost stays in its own type. The base for the moms boxes is shown
          // on 45xx and taken out again on 4599.
          v.add(cost.account, i.total, name: cost.label);
          v.add((eu.goods ? 4515 : 4535) + step, i.total);
          v.add(4599, -i.total);
          v.add(2645, vat);
          v.add(2614 + step * 10, -vat);
        }
        if (paidAtOnce) {
          for (final p in parts) {
            v.add(p.method.account(form), -p.amount);
          }
        } else {
          v.add(supplierDebt, -i.total);
        }
        vers.add(v);
      }
      // A payment in the period, also for an invoice from before it.
      if (!paidAtOnce && i.paid && inPeriod(i.paidDate)) {
        final pay = _Ver('C', i.paidDate!, 'Betalning ${text.isEmpty ? 'leverantörsfaktura' : text}')..add(supplierDebt, i.total);
        for (final p in parts) {
          pay.add(p.method.account(form), -p.amount);
        }
        vers.add(pay);
      }
    }

    // One balanced verification per lönebesked: the cost (lön and arbetsgivar-
    // avgift) against the tax withheld, the fee owed and what is paid out. The
    // personnummer is not in the file. The accounts are for the accountant to
    // confirm.
    for (final p in payslips.where((p) => inPeriod(p.payoutDate))) {
      final who = p.employeeName.trim();
      final v = _Ver('D', p.payoutDate, who.isEmpty ? 'Lönebesked' : 'Lönebesked $who')
        ..add(CostType.salaries.account, p.gross)
        ..add(CostType.socialFees.account, p.employerFee)
        ..add(personalTax, -p.tax)
        ..add(socialFeesDebt, -p.employerFee);
      for (final x in p.parts) {
        v.add(x.method.account(form), -x.amount);
      }
      vers.add(v);
    }

    // The stock counted at the end of the year against the stock in the books: a larger stock is
    // an asset and lowers the cost of goods (4960).
    for (final s in stock.where((s) => inPeriod(s.date))) {
      vers.add(_Ver('I', s.date, 'Förändring av varulager')
        ..add(stockAccount, s.amount)
        ..add(stockChangeAccount, -s.amount));
    }

    for (final d in deposits.where((d) => inPeriod(d.date))) {
      vers.add(_Ver('H', d.date, 'Insättning på banken')
        ..add(bank, d.amount)
        ..add(cash, -d.amount));
    }

    // What was paid to skattekontot, from the bank, on the day it was paid. The
    // moms stays on its own accounts; the payment goes against 2650, so the
    // debt shrinks by what was paid. For AGI the withheld tax and the fee are
    // paid off. A refund (negative amount) runs the other way.
    for (final t in taxPayments.where((t) => inPeriod(t.paidDate))) {
      if (t.kind == TaxPayment.yearTax) {
        // Not a payment: the estimated tax of the year, booked as a cost and a debt.
        vers.add(_Ver('F', t.paidDate, 'Beräknad skatt på årets resultat ${t.tag}')
          ..add(taxCost, t.amount)
          ..add(taxDebt, -t.amount));
        continue;
      }
      final v = _Ver('E', t.paidDate, t.kind == TaxPayment.agi ? 'Betalning arbetsgivardeklaration ${t.tag}' : 'Betalning moms ${t.tag}');
      if (t.kind == TaxPayment.agi) {
        v.add(personalTax, t.tax);
        v.add(socialFeesDebt, t.amount - t.tax);
      } else {
        v.add(vatSettlement, t.amount);
      }
      v.add(bank, -t.amount);
      vers.add(v);
    }

    vers.sort((a, b) => a.date.compareTo(b.date));
    final numbers = <String, int>{};
    return [
      for (final v in vers)
        SieVoucher(v.series, numbers[v.series] = (numbers[v.series] ?? 0) + 1, v.date, v.text, [
          for (final t in v.trans) SieRow(t.account, _nameOf(t), t.amount),
        ]),
    ];
  }

  static String _nameOf(_Trans t) =>
      t.name ??
      _accountNames[t.account] ??
      CostType.every.firstWhere((c) => c.account == t.account, orElse: () => CostType.other).label;

  /// The file as text; [encode] turns it into the bytes to save.
  static String build({
    required BusinessProfile profile,
    required String fromIso,
    required String toIso,
    required String yearStartIso,
    required String yearEndIso,
    required List<DailySales> sales,
    required List<Invoice> invoices,
    List<OnlineSale> online = const [],
    List<SalesInvoice> billed = const [],
    List<Payslip> payslips = const [],
    List<TaxPayment> taxPayments = const [],
    List<CashDeposit> deposits = const [],
    List<StockChange> stock = const [],
    DateTime? generated,
    CompanyForm? form,
  }) {
    final vouchers = SieExport.vouchers(
        fromIso: fromIso, toIso: toIso, sales: sales, invoices: invoices, online: online, billed: billed, payslips: payslips, taxPayments: taxPayments, deposits: deposits, stock: stock, form: form);
    final names = <int, String>{};
    for (final v in vouchers) {
      for (final r in v.rows) {
        names[r.account] ??= r.name;
      }
    }
    final out = StringBuffer();
    void line(String s) => out.write('$s\r\n');
    String d(String iso) => iso.replaceAll('-', '');
    line('#FLAGGA 0');
    line('#FORMAT PC8');
    line('#SIETYP 4');
    line('#PROGRAM ${_q('Quee')} ${_q('1')}');
    line('#GEN ${d(SwedishDates.iso(generated ?? DateTime.now()))}');
    line('#FNAMN ${_q(profile.name)}');
    if (profile.orgNumber.trim().isNotEmpty) line('#ORGNR ${profile.orgNumber.trim()}');
    line('#RAR 0 ${d(yearStartIso)} ${d(yearEndIso)}');
    line('#KPTYP BAS2014');
    for (final a in names.keys.toList()..sort()) {
      line('#KONTO $a ${_q(names[a]!)}');
    }
    for (final v in vouchers) {
      line('#VER ${v.series} ${v.number} ${d(v.date)} ${_q(v.text)}');
      line('{');
      for (final r in v.rows) {
        if (r.amount.isZero) continue;
        line('   #TRANS ${r.account} {} ${_amount(r.amount)}');
      }
      line('}');
    }
    return out.toString();
  }

  static String _amount(Money m) {
    final sign = m.isNegative ? '-' : '';
    final ore = m.ore.abs();
    return '$sign${ore ~/ 100}.${(ore % 100).toString().padLeft(2, '0')}';
  }

  static String _q(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll(RegExp(r'[\r\n]'), ' ')}"';

  /// PC8 (code page 437), as the SIE standard asks.
  static Uint8List encode(String text) {
    final bytes = <int>[];
    for (final r in text.runes) {
      final c = String.fromCharCode(r);
      bytes.add(r < 0x80 ? r : pc8Letters[c] ?? 0x3F);
    }
    return Uint8List.fromList(bytes);
  }
}

class _Trans {
  final int account;
  final Money amount;
  final String? name;
  const _Trans(this.account, this.amount, this.name);
}

class _Ver {
  final String series;
  final String date;
  final String text;
  final trans = <_Trans>[];
  _Ver(this.series, this.date, this.text);

  void add(int account, Money amount, {String? name}) => trans.add(_Trans(account, amount, name));
}
