import 'credit_text.dart' as credit_text;
import 'dates.dart';
import 'document_parser.dart';
import 'payment_detector.dart';
import 'models.dart';
import 'money.dart';
import 'ocr_models.dart';
import 'slip_code_line.dart';
import 'supplier_hints.dart';
import 'text_patterns.dart';
import 'validation.dart';
import 'vat.dart';

part 'invoice/sum_check.dart';
part 'invoice/total.dart';
part 'invoice/vat.dart';
part 'invoice/payment.dart';
part 'invoice/supplier.dart';

/// A ranked candidate for the invoice total, kept so the review screen can
/// offer alternatives.
class TotalCandidate {
  final Money value;
  final double score;
  final String row;
  final List<String> reasons;
  const TotalCandidate(this.value, this.score, this.row, this.reasons);
}

/// A name on the paper that may be the owner's own company.
class OwnNameQuestion {
  final String name;

  /// The supplier if [name] is the owner's company; null when the paper shows
  /// no other company.
  final String? otherSupplier;

  /// Start with "Mitt företag" selected: another company is the seller.
  final bool assumeMine;
  const OwnNameQuestion(this.name, this.otherSupplier, {required this.assumeMine});
}

class InvoiceDraft {
  final Extracted<String> date;
  final Extracted<String> dueDate;
  final Extracted<String> supplier;
  final Extracted<String> invoiceNumber;
  final Extracted<String> ocrReference;
  final Extracted<Money> total;
  final Extracted<Money> vatTotal;
  final bool vatCalculated;
  final List<InvoiceVatLine> vatLines;
  final Money? net;
  final List<TotalCandidate> totalCandidates;
  final List<String> notes;

  /// True for a kreditnota: amounts are negative and are subtracted.
  final bool isCredit;

  /// Every labelled date found, so the user can pick another one.
  final List<({String label, String date})> dateOptions;

  final Extracted<String> bankgiro;
  final Extracted<String> plusgiro;

  /// Kvitto (paid) or faktura (to pay), from the printed signals.
  final PaymentDetection? payment;

  /// Printed payment date or the date beside a BETALD stamp.
  final String? paidDate;

  /// Asked on the review screen when a name may be the owner's own.
  final OwnNameQuestion? ownNameQuestion;

  const InvoiceDraft({
    this.ownNameQuestion,
    this.paidDate,
    this.bankgiro = const Extracted.none(),
    this.plusgiro = const Extracted.none(),
    this.payment,
    this.isCredit = false,
    this.dateOptions = const [],
    required this.date,
    required this.dueDate,
    required this.supplier,
    required this.invoiceNumber,
    required this.ocrReference,
    required this.total,
    required this.vatTotal,
    required this.vatCalculated,
    required this.vatLines,
    required this.net,
    required this.totalCandidates,
    required this.notes,
  });

  /// A copy with some values replaced; everything else is kept.
  InvoiceDraft copyWith({
    Extracted<String>? date,
    Extracted<String>? dueDate,
    Extracted<String>? invoiceNumber,
    Extracted<String>? ocrReference,
    Extracted<Money>? total,
    Extracted<Money>? vatTotal,
    List<String>? notes,
  }) =>
      InvoiceDraft(
        ownNameQuestion: ownNameQuestion,
        paidDate: paidDate,
        bankgiro: bankgiro,
        plusgiro: plusgiro,
        payment: payment,
        isCredit: isCredit,
        dateOptions: dateOptions,
        date: date ?? this.date,
        dueDate: dueDate ?? this.dueDate,
        supplier: supplier,
        invoiceNumber: invoiceNumber ?? this.invoiceNumber,
        ocrReference: ocrReference ?? this.ocrReference,
        total: total ?? this.total,
        vatTotal: vatTotal ?? this.vatTotal,
        vatCalculated: vatCalculated,
        vatLines: vatLines,
        net: net,
        totalCandidates: totalCandidates,
        notes: notes ?? this.notes,
      );

  /// Uses what the user taught for this supplier: each field is read after
  /// the label where it was found when the user corrected it. A value found
  /// that way is marked "Kontrollera", never "Säker".
  InvoiceDraft withHints(List<String> rows, List<SupplierHint> hints) {
    var d = this;
    var changed = false;
    const note = 'Enligt det du rättade senast för den här leverantören';
    String? current(HintField f) => switch (f) {
          HintField.total => d.total.value?.abs().toInput(),
          HintField.vat => d.vatTotal.value?.abs().toInput(),
          HintField.number => d.invoiceNumber.value,
          HintField.ocr => d.ocrReference.value,
          HintField.date => d.date.value,
          HintField.due => d.dueDate.value,
        };
    for (final h in hints) {
      final v = SupplierHints.read(rows, h.field, h.label);
      if (v == null || v == current(h.field)) continue;
      final source = 'Efter "${h.label}"';
      switch (h.field) {
        case HintField.total || HintField.vat:
          final m = Money.parse(v);
          if (m == null) continue;
          final signed = isCredit ? -m.abs() : m;
          final e = Extracted(signed, Confidence.medium, source: source, note: note);
          d = h.field == HintField.total ? d.copyWith(total: e) : d.copyWith(vatTotal: e);
        case HintField.number:
          d = d.copyWith(invoiceNumber: Extracted(v, Confidence.medium, source: source, note: note));
        case HintField.ocr:
          d = d.copyWith(ocrReference: Extracted(v, Confidence.medium, source: source, note: note));
        case HintField.date:
          d = d.copyWith(date: Extracted(v, Confidence.medium, source: source, note: note));
        case HintField.due:
          d = d.copyWith(dueDate: Extracted(v, Confidence.medium, source: source, note: note));
      }
      changed = true;
    }
    if (!changed) return this;
    return d.copyWith(notes: [
      ...d.notes,
      'Några fält lästes där du rättade dem förra gången för den här leverantören. Kontrollera dem.',
    ]);
  }
}

/// Generic invoice/receipt reader. It ranks every labelled amount instead of
/// taking the largest number, and separates totals from cash tendered,
/// change, net amounts, subtotals and discounts.
class InvoiceParser implements DocumentParser<InvoiceDraft> {
  /// Supplier names already saved; matched ignoring spaces.
  final List<String> knownSuppliers;

  /// The owner's company, which is never the supplier.
  final String ownName;

  /// Other names of the owner's company, as confirmed on earlier papers.
  final List<String> ownNames;
  final String ownOrgNumber;
  final String ownAddress;
  const InvoiceParser({
    this.knownSuppliers = const [],
    this.ownName = '',
    this.ownNames = const [],
    this.ownOrgNumber = '',
    this.ownAddress = '',
  });

  /// Printed labels for the amount paid, Swedish and English, with a score.
  static const _totalLabels = <String, double>{
    'summa att betala': 100,
    'belopp att betala': 100,
    'totalt att betala': 100,
    'att betala': 95,
    'amount due': 95,
    'total due': 95,
    'balance due': 90,
    'amount payable': 95,
    'fakturabelopp': 90,
    'belopp (sek)': 90,
    'invoice total': 90,
    'invoice amount': 90,
    'betalt belopp': 85,
    'belopp betalt': 85,
    'amount paid': 85,
    'total paid': 85,
    'totalbelopp': 85,
    'total amount': 85,
    'totalt inkl': 90,
    'total incl': 90,
    'total including': 90,
    // A card company's monthly statement: the fees, printed with a minus.
    'grand total fees': 95,
    'grand total': 85,
    'totalt': 80,
    'total': 70,
    'bruttobelopp': 80,
    'brutto': 75,
    'gross amount': 80,
    'summa inkl': 90,
    'summa': 60,
    'att erhålla': 40,
  };

  /// What shops and suppliers call a document that gives money and VAT back:
  /// a kreditnota, but also a return invoice or return receipt. Matched as whole
  /// words, so "Rabatter & Krediteringar" or "Returadress" is no return.
  static const creditWords = credit_text.creditWords;

  /// True when the normalised rows of a paper say it is a return or credit.
  static bool isCreditText(Iterable<String> norm) => credit_text.isCreditText(norm);

  /// Rows with these words are never the invoice total.
  static const _neverTotal = [
    'kvar att betala', 'tidigare betalt', 'redan betalt', 'delsumma', 'subtotal', 'sub total', 'mellansumma',
    'rabatt', 'discount', 'öresavrundning', 'öresutj', 'avrundning', 'rounding', 'växel', 'tillbaka', 'change',
    'tendered', 'saldo', 'previous balance', 'bonus', 'poäng', 'points', 'antal', 'quantity', 'qty',
    'varor', 'vara ', 'artiklar', 'artikel', 'items', 'pcs', 'st varor',
  ];

  /// Net amounts and VAT rows, unless the row also says the amount includes
  /// VAT or is the amount to pay.
  static const _notTotalUnlessInclusive = [
    'exkl', 'exklusive', 'netto', 'momspl', 'varav moms', 'momsbelopp', 'moms', 'mervärdesskatt',
    'excl', 'excluding', 'net ', 'before tax', 'taxable', 'vat', 'tax',
  ];

  static bool _excludedFromTotal(String n) {
    if (_neverTotal.any((w) => n.contains(w))) return true;
    final inclusive = n.contains('att betala') || n.contains('inkl') || n.contains('incl') ||
        n.contains('including') || n.contains('amount due') || n.contains('total due');
    return !inclusive && _notTotalUnlessInclusive.any((w) => n.contains(w));
  }

  static const _cashReceived = [
    'kontant', 'mottaget', 'erhållet', 'erhållit', 'betalt kontant', 'lämnat', 'cash', 'tendered', 'received',
  ];
  static const _change = ['växel', 'tillbaka', 'åter', 'change'];
  static const _cardPaid = [
    'kontokort', 'kort', 'betalt med', 'swish', 'kortbetalning', 'bankkort', 'card', 'visa', 'mastercard', 'paid by',
  ];

  /// VAT words in Swedish and English.
  static const _vatWords = ['moms', 'mervärdesskatt', 'vat', 'tax', 'mva'];
  static bool _hasVatWord(String n) => _vatWords.any((w) => RegExp(r'\b' + w).hasMatch(n));

  /// Net/taxable-base rows ("Momspliktigt belopp", "Netto", "Excl. VAT") and
  /// VAT registration numbers. Never a VAT amount, never recorded.
  static bool _isNetOrRegistration(String n) =>
      n.contains('momspl') ||
      n.contains('exkl') ||
      n.contains('netto') ||
      n.contains('summa före moms') ||
      n.contains('underlag') ||
      n.contains('momsreg') ||
      n.contains('moms nr') ||
      n.contains('momsnr') ||
      n.contains('moms-nr') ||
      n.contains('moms no') ||
      n.contains('excl') ||
      n.contains('excluding') ||
      n.contains('net amount') ||
      n.contains('net total') ||
      n.contains('before tax') ||
      n.contains('taxable') ||
      n.contains('vat no') ||
      n.contains('vat reg') ||
      n.contains('vat number');

  /// [paperAspect] is height / width of the paper in the photo, when known.
  @override
  InvoiceDraft parse(OcrResult ocr, {double? paperAspect}) {
    final rows = ocr.rows();
    final norm = [for (final r in rows) TextPatterns.normalize(r.text)];
    final notes = <String>[];
    // Whole words only: "Rabatter & Krediteringar" on a specification page
    // lists credits, it is no kreditnota.
    final isCredit = isCreditText(norm);

    var vat = _vat(rows, norm);
    final payment = _payment(rows, norm);
    var candidates = _totalCandidates(rows, norm, vat, payment, allowNegative: isCredit);
    // Rows can shift, but the sums on the paper still hold. When the labels
    // give numbers that don't fit, the numbers that add up win.
    final fit = _readingFits(vat, candidates) ? null : _sumCheck(rows, norm, candidates, vat);
    if (fit != null) {
      vat = fit;
      candidates = _totalCandidates(rows, norm, vat, payment, allowNegative: isCredit);
    }
    // Two VAT rates with both their sums printed are stronger proof than one rate that
    // happens to fit a single line (the 25 % row of a receipt that also has 6 % goods).
    Money? tableGross;
    final both = vat.lines.length < 2 ? _twoRates(_decimalAmounts(rows), candidates, needBothSums: true) : null;
    if (both != null) {
      vat = both;
      tableGross = both.grossSum;
      candidates = [
        for (final c in _totalCandidates(rows, norm, vat, payment, allowNegative: isCredit))
          if ((c.value.abs() - tableGross!).abs() < Money.ignoredDifference) c,
      ];
    }
    // A table with a heading per column and one row of amounts under it ("Netto  Momspl.
    // belopp  Moms 6%  ...  Summa"): each amount belongs to the heading in the same place.
    final columns = _columnTable(rows);
    if (columns != null) {
      if (columns.vat.isNotEmpty) {
        final nets = [for (final l in columns.vat) l.net].whereType<Money>().toList();
        vat = _VatInfo(columns.vat, (Money.sum(columns.vat.map((l) => l.vat)), 'Momskolumnerna i tabellen'),
            nets.length == columns.vat.length ? Money.sum(nets) : vat.net, null, true);
      }
      final sum = columns.sum;
      if (sum != null && sum > Money.zero) {
        tableGross = null;
        candidates = [
          TotalCandidate(sum, 95, columns.row, ['kolumnen "Summa" i tabellen']),
          for (final c in candidates) if (c.value.abs() != sum) c,
        ];
      }
    }
    Extracted<Money> total = const Extracted.none();
    if (candidates.isEmpty && tableGross != null) {
      // The total itself could not be read (smudged or struck over): net plus VAT is it.
      total = Extracted(tableGross, Confidence.medium,
          note: 'Beräknad: netto plus moms enligt momstabellen. Summan på pappret gick inte att läsa, kontrollera.');
    } else if (candidates.isNotEmpty) {
      final best = candidates.first;
      final second = candidates.length > 1 ? candidates[1] : null;
      final clearWinner = second == null || second.value == best.value || best.score - second.score >= 25;
      final supported = best.reasons.any((r) => r.startsWith('stämmer'));
      final conf = best.score >= 90 && (clearWinner || supported)
          ? Confidence.high
          : best.score >= 60
              ? Confidence.medium
              : Confidence.low;
      total = Extracted(best.value, conf, source: best.row, note: best.reasons.join(', '));
    } else {
      notes.add('Ingen summa hittades på dokumentet. Fyll i summan själv.');
    }

    // VAT total: explicit total, otherwise sum of the rate lines, otherwise
    // reconstructed from an explicitly printed net amount.
    var vatCalculated = false;
    Extracted<Money> vatTotal = const Extracted.none();
    if (vat.explicitTotal != null) {
      vatTotal = Extracted(vat.explicitTotal!.$1, Confidence.high, source: vat.explicitTotal!.$2);
    } else if (vat.lines.isNotEmpty) {
      vatTotal = Extracted(Money.sum(vat.lines.map((l) => l.vat)), vat.fromTable ? Confidence.high : Confidence.medium,
          source: 'Summa av moms per momssats');
    } else if (vat.net != null && total.value != null && total.value! > vat.net!) {
      final v = total.value! - vat.net!;
      if (const AccountingValidationEngine().checkVatPlausible(v, total.value!) == null) {
        vatTotal = Extracted(v, Confidence.medium, note: 'Beräknad: summa minus netto');
        vatCalculated = true;
      }
    }
    // No VAT amount read, but the paper prints one rate ("Moms 25%") and a
    // net amount that with that rate gives the total: the VAT is the rest.
    if (!vatTotal.hasValue && total.value != null) {
      final fromRate = _vatFromPrintedRate(rows, norm, total.value!.abs());
      if (fromRate != null) {
        vatTotal = Extracted(fromRate.vat, Confidence.medium, note: fromRate.note);
        vatCalculated = true;
        vat = _VatInfo([
          InvoiceVatLine(
              rate: fromRate.rate, vat: fromRate.vat, net: fromRate.net, gross: total.value!.abs(), calculated: true),
        ], null, fromRate.net, null, false, note: fromRate.note);
      }
    }
    // "Summa momspliktigt  Moms 25%" over "Fakturering  67101 kr  167,75 kr": a printed amount
    // that is exactly the VAT of the total at one rate, on a paper that speaks of moms.
    if (!vatTotal.hasValue && total.value != null && norm.any((n) => n.contains('moms'))) {
      final t = total.value!.abs();
      final printedAmounts = {
        for (final r in rows)
          for (final a in TextPatterns.amounts(r.text))
            if (a.hasDecimals && a.value > Money.zero && a.value < t) a.value
      };
      final hits = [
        for (final rate in const [VatRate.twentyFive, VatRate.twelve, VatRate.six])
          if (printedAmounts.contains(VatCalculator.vatFromGross(t, rate))) rate
      ];
      if (hits.length == 1) {
        final v = VatCalculator.vatFromGross(t, hits.single);
        const note = 'Momsen står på papperet och är exakt momsen i summan. Kontrollera.';
        vatTotal = Extracted(v, Confidence.medium, note: note);
        vat = _VatInfo([InvoiceVatLine(rate: hits.single, vat: v, net: t - v, gross: t)], null, t - v, null, false, note: note);
      }
    }
    // A giro slip on its own shows no VAT, and that is no fault in the reading.
    final giroSlip = norm.any((n) => RegExp(r'girering\s*av').hasMatch(n));
    // A paper that says it carries no moms turns "Ingen moms" on, like Kreditnota.
    final saysNoVat = norm.any((n) => RegExp(
            r'momsfri|exempt(?:ed)? from vat|ej momspliktig|inte momspliktig|momsbefriad|undantag(?:en)? från (?:skatteplikt|moms)|ingen moms')
        .hasMatch(n));
    if (!vatTotal.hasValue && (giroSlip || saysNoVat)) {
      vatTotal = Extracted(Money.zero, Confidence.medium,
          note: giroSlip ? 'Inbetalningskort utan moms. Kontrollera.' : 'Dokumentet anger att det saknar moms. Kontrollera.');
      // A 0 % row is saved with the paper, so it is not later listed as missing moms.
      vat = _VatInfo([
        InvoiceVatLine(rate: VatRate.zero, vat: Money.zero, gross: total.value?.abs(), calculated: true),
      ], null, null, null, false, note: vat.note);
    }
    if (!vatTotal.hasValue) notes.add('Ingen moms hittades på dokumentet. Kontrollera om momsen saknas eller fyll i den.');
    if (vatTotal.value != null && total.value != null && vatTotal.value!.abs() > total.value!.abs()) {
      vatTotal = Extracted(vatTotal.value!, Confidence.low, source: vatTotal.source, note: 'Momsen är större än summan.');
    }

    // A kreditnota reduces expenses: total, VAT and VAT lines become negative
    // whether or not the minus sign was printed.
    var vatLines = vat.lines;
    if (isCredit) {
      Money neg(Money m) => -m.abs();
      if (total.value != null) {
        total = Extracted(neg(total.value!), total.confidence, source: total.source, note: total.note);
      }
      if (vatTotal.value != null) {
        vatTotal = Extracted(neg(vatTotal.value!), vatTotal.confidence, source: vatTotal.source, note: vatTotal.note);
      }
      vatLines = [
        for (final l in vat.lines)
          InvoiceVatLine(
            rate: l.rate,
            vat: neg(l.vat),
            net: l.net == null ? null : neg(l.net!),
            gross: l.gross == null ? null : neg(l.gross!),
            calculated: l.calculated,
          ),
      ];
      notes.insert(0, 'Retur/kredit: beloppen registreras som minus och dras av från utgifterna.');
    }

    // VAT that fits net + VAT = total is certain.
    if (vatTotal.value != null && total.value != null && vat.net != null) {
      final diff = (vat.net!.abs() + vatTotal.value!.abs() - total.value!.abs()).abs();
      if (diff < AccountingValidationEngine.ignoredDifference) {
        vatTotal = Extracted(vatTotal.value!, Confidence.high, source: vatTotal.source);
      }
    }

    // A reinterpreted amount is never "sure", however well the sums fit.
    if (vat.note != null && vatTotal.value != null) {
      vatTotal = Extracted(vatTotal.value!, Confidence.medium, source: vatTotal.source, note: vat.note);
      notes.add(vat.note!);
    }

    final dates = _dates(rows, norm);
    var supplier = _resolveSupplier(rows, norm);
    final logo = _logoName(ocr);
    if (logo != null) supplier = (_checkWithLogo(supplier.$1, logo, rows), supplier.$2);
    var ocrReference = _ocrNumber(rows, norm);
    var invoiceNumber = _invoiceNumber(rows, norm);
    // "Faktura/OCR-nummer 265 896 994 17" is both numbers.
    if (!invoiceNumber.hasValue &&
        RegExp(r'faktura(nummer|nr)?\s*/\s*ocr').hasMatch((ocrReference.source ?? '').toLowerCase())) {
      invoiceNumber = ocrReference;
    }
    var bankgiro = _giro(rows, _bankgiro);
    var plusgiro = _giro(rows, _plusgiro);

    // The slip's machine line at the bottom (OCR-B font) has a check digit in
    // every part: what passes the check is printed right, and wins over the
    // rest of the page. Checked in order: OCR, amount, bankgiro/plusgiro.
    final code = isCredit ? null : SlipCodeLine.find([for (final r in rows) r.text]);
    if (code != null) {
      if (code.ocr != null) {
        if (ocrReference.value != null && ocrReference.value != code.ocr) {
          notes.add('OCR-numret ändrades från ${ocrReference.value} till ${code.ocr} enligt inbetalningskortets kodrad.');
        }
        ocrReference = Extracted(code.ocr, Confidence.high, source: code.source, note: 'Kontrollerat mot kodraden');
      }
      final amount = code.amount;
      if (amount != null && !amount.isZero && (code.amountChecked || amount == total.value)) {
        if (total.value != null && total.value != amount) {
          notes.add('Summan ändrades från ${total.value!.format()} till ${amount.format()} enligt inbetalningskortets kodrad.');
        }
        total = Extracted(amount, Confidence.high, source: code.source, note: 'Kontrollerat mot kodraden');
      }
      final account = code.account;
      if (account != null) {
        String digits(String? s) => (s ?? '').replaceAll(RegExp(r'\D'), '');
        final isPlusgiro = digits(plusgiro.value) == account ||
            (digits(bankgiro.value) != account && code.accountCode != '41' && plusgiro.hasValue && !bankgiro.hasValue);
        if (isPlusgiro) {
          plusgiro = Extracted(SlipCodeLine.plusgiroFormat(account), Confidence.high, source: code.source);
        } else if (account.length >= 7) {
          bankgiro = Extracted(SlipCodeLine.bankgiroFormat(account), Confidence.high, source: code.source);
        }
      }
    }
    return InvoiceDraft(
      paidDate: dates.payment.value ?? _stampDate(rows),
      bankgiro: bankgiro,
      plusgiro: plusgiro,
      payment: const PaymentDetector().detect([for (final r in rows) r.text], paperAspect: paperAspect),
      isCredit: isCredit,
      dateOptions: dates.options,
      date: dates.invoice,
      dueDate: dates.due,
      supplier: supplier.$1,
      ownNameQuestion: supplier.$2,
      invoiceNumber: invoiceNumber,
      ocrReference: ocrReference,
      total: total,
      vatTotal: vatTotal,
      vatCalculated: vatCalculated,
      vatLines: vatLines,
      net: vat.net == null ? null : (isCredit ? -vat.net!.abs() : vat.net),
      totalCandidates: candidates,
      notes: notes,
    );
  }

  // ---------- Sum check ----------

  /// True when the VAT and total read from the labels are possible together.
  /// The highest Swedish rate, 25 %, is 20 % of the total.
  static bool _readingFits(_VatInfo vat, List<TotalCandidate> candidates) {
    if (candidates.isEmpty) return false;
    final total = candidates.first.value.abs();
    final vatSum = vat.explicitTotal?.$1 ?? (vat.lines.isEmpty ? null : Money.sum(vat.lines.map((l) => l.vat)));
    if (vatSum == null) return false;
    if (vat.net != null) {
      return (vat.net!.abs() + vatSum.abs() - total).abs() < AccountingValidationEngine.ignoredDifference;
    }
    // Nor can it be a crumb of the total ("Moms 0,02" on an 18 261 kr bill).
    return vatSum.abs().ore * 5 <= total.ore + 100 && vatSum.abs().ore * 100 >= total.ore;
  }

  /// The amounts printed with decimals, largest first, in öre.
  static List<int> _decimalAmounts(List<TextRow> rows) => <int>{
        for (final r in rows)
          for (final t in TextPatterns.amounts(r.text))
            if (!t.value.isZero && !t.value.isNegative && t.hasDecimals) t.value.ore,
      }.toList()
        ..sort((a, b) => b.compareTo(a));

  /// A row of column headings (five or more, each with a word) and, below it, maybe after
  /// a row of VAT rates only ("25%  6%"), one row with exactly one amount per heading.
  /// Gives the amount under "Summa" (or "Att betala", "Totalt") and the VAT columns
  /// ("Moms 6%"), with the net from a "Momspl. belopp" or "Underlag" column just before.
  static ({Money? sum, List<InvoiceVatLine> vat, String row})? _columnTable(List<TextRow> rows) {
    final word = RegExp(r'[A-Za-zÅÄÖåäö]{2,}');
    for (var i = 0; i < rows.length; i++) {
      final heads = rows[i].text.trim().split(RegExp(r'\s{3,}'));
      if (heads.length < 5 || !heads.every(word.hasMatch)) continue;
      var j = i + 1;
      while (j < rows.length && j <= i + 2 && RegExp(r'^[\d\s,.%]+$').hasMatch(rows[j].text) && rows[j].text.contains('%')) {
        j++;
      }
      if (j >= rows.length || word.hasMatch(rows[j].text.replaceAll(RegExp(r'\b(kr|sek)\b', caseSensitive: false), ''))) continue;
      final values = TextPatterns.amounts(rows[j].text);
      bool isSum(String h) => RegExp(r'^(summa|att betala|totalt|total)\b').hasMatch(h) && !h.contains('exkl');
      // Headings that the phone read close together end up in one cell ("Vikt (KG) Volym
      // (L)"), so with more amounts than headings the table is read from the right, where
      // the sum stands last.
      final fromRight = values.length > heads.length && isSum(TextPatterns.normalize(heads.last));
      if (values.length != heads.length && !fromRight) continue;
      final offset = values.length - heads.length;
      Money? sum;
      final vat = <InvoiceVatLine>[];
      for (var k = 0; k < heads.length; k++) {
        final h = TextPatterns.normalize(heads[k]);
        final v = values[k + offset].value;
        if (isSum(h)) sum = v;
        final m = RegExp(r'^moms\s*(25|12|6)\s*%?$').firstMatch(h);
        if (m == null || v.isZero) continue;
        final rate = switch (m.group(1)) { '25' => VatRate.twentyFive, '12' => VatRate.twelve, _ => VatRate.six };
        final before = k > 0 ? TextPatterns.normalize(heads[k - 1]) : '';
        final net = before.contains('momspl') || before.contains('underlag') || before.contains('belopp') ? values[k - 1 + offset].value : null;
        vat.add(InvoiceVatLine(rate: rate, vat: v, net: net, gross: net == null ? null : net + v));
      }
      if (sum == null && vat.isEmpty) continue;
      return (sum: sum, vat: vat, row: rows[j].text);
    }
    return null;
  }

  // ---------- Total ----------

  /// The amounts printed right after [from] in [n]: the first one, and the
  /// ones that follow it with no word between them ("Summa 1 124,20 233,55
  /// 1357,75"). A word ends the run: "Totalt 450,00 Moms 90,00".
  static List<AmountToken> _amountsAfter(String n, int from) {
    final after = TextPatterns.amounts(n).where((t) => t.start >= from).toList();
    final run = <AmountToken>[];
    for (final t in after) {
      if (run.isNotEmpty) {
        final gap = n.substring(run.last.end, t.start).toLowerCase().replaceAll(RegExp(r'\b(kr|sek|kronor)\b'), '');
        if (RegExp(r'[a-zåäö]{3,}').hasMatch(gap)) break;
      }
      run.add(t);
    }
    return run;
  }

  /// A row that is nothing but amounts ("kr", "sek", "kronor" allowed).
  static bool _onlyAmounts(String n) =>
      TextPatterns.amounts(n).isNotEmpty &&
      !RegExp(r'[a-zåäö]{2,}').hasMatch(n.replaceAll(RegExp(r'\b(kr|sek|kronor)\b'), ''));

  // ---------- VAT ----------

  // ---------- Dates ----------

  static const _invoiceDateLabels = [
    'fakturadatum', 'faktureringsdag', 'faktureringsdatum', 'köpdatum', 'kvittodatum', 'utfärdad', 'invoice date', 'issued on',
    'date of issue', 'issue date', 'receipt date', 'datum', 'date',
  ];
  static const _dueDateLabels = [
    'förfallodatum', 'forfallodatum', 'förfallodag', 'forfallodag', 'förfaller', 'betalas senast', 'betala senast',
    'sista betalningsdag', 'oss tillhanda', 'tillhanda senast', 'due date', 'payment due', 'due by', 'pay by',
  ];

  /// "Förtallodatum", "Forfallodatun": a misread due-date label.
  static int? _fuzzyDueLabel(String n) {
    for (final m in RegExp(r'[a-zåäö]{9,}').allMatches(n)) {
      if (TextPatterns.similarity(m[0]!, 'förfallodatum') >= 0.8 || TextPatterns.similarity(m[0]!, 'förfallodag') >= 0.8) {
        return m.start;
      }
    }
    return null;
  }
  static const _paymentDateLabels = [
    'betalningsdatum', 'betaldatum', 'betalt den', 'betald den', 'inbetalningsdatum', 'payment date', 'paid on',
    'date paid', 'betald datum', 'betalddatum',
  ];

  static const _notDocumentDate = ['återköp', 'aterköp', 'äterkop', 'aterkop', 'dagen för', 'öppet köp', 'giltig', 'bäst före'];

  /// True when a row names a due or payment date, so a bare "datum"/"date"
  /// in it is not the invoice date.
  static bool _otherDateLabel(String n) =>
      _dueDateLabels.any(n.contains) || _paymentDateLabels.any(n.contains) || n.contains('leverans') ||
      _fuzzyDueLabel(n) != null;

  /// The date labels in a row, in the order they are printed.
  static List<(String, int)> _dateGroups(String n) {
    final dueIdx = _firstIndex(n, _dueDateLabels) ?? _fuzzyDueLabel(n);
    final payIdx = _firstIndex(n, _paymentDateLabels);
    // "datum" alone must not match inside "förfallodatum"/"betalningsdatum".
    final invIdx = _firstIndex(n, _invoiceDateLabels.where((l) => (l != 'datum' && l != 'date') || !_otherDateLabel(n)));
    return <(String, int)>[
      if (invIdx != null) ('invoice', invIdx),
      if (dueIdx != null) ('due', dueIdx),
      if (payIdx != null) ('payment', payIdx),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
  }

  ({Extracted<String> invoice, Extracted<String> due, Extracted<String> payment, List<({String label, String date})> options})
      _dates(List<TextRow> rows, List<String> norm) {
    final found = <String, (String, String)>{}; // group -> (date, source)
    final options = <({String label, String date})>[];
    final unlabelled = <(int, String)>[];
    final consumed = <int>{};
    const names = {'invoice': 'Fakturadatum', 'due': 'Förfallodatum', 'payment': 'Betalningsdatum'};
    bool skipped(int j) => _notDocumentDate.any(norm[j].contains);
    // A row with a date and no date label of its own, free to lend its date.
    bool lone(int j) =>
        j >= 0 && j < rows.length && !consumed.contains(j) && !skipped(j) && _dateGroups(norm[j]).isEmpty &&
        TextPatterns.dates(rows[j].text).isNotEmpty;
    bool blank(int j) => j < rows.length && _dateGroups(norm[j]).isEmpty && TextPatterns.dates(rows[j].text).isEmpty;

    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      // "Sista dagen för återköp" and similar are never bookkeeping dates.
      if (skipped(i)) continue;
      final here = TextPatterns.dates(rows[i].text);
      final groups = _dateGroups(n);
      if (groups.isEmpty) {
        if (!consumed.contains(i)) unlabelled.addAll([for (final d in here) (i, d)]);
        continue;
      }

      var values = here;
      var src = rows[i].text;
      // A label alone: its date is on the row below, or one further down past
      // a row with no date, or on the row above when a curved page lifted it.
      if (values.isEmpty) {
        final j = lone(i + 1)
            ? i + 1
            : lone(i - 1)
                ? i - 1
                : blank(i + 1) && lone(i + 2)
                    ? i + 2
                    : null;
        if (j != null) {
          values = TextPatterns.dates(rows[j].text);
          src = '${rows[i].text} / ${rows[j].text}';
          consumed.add(j);
          unlabelled.removeWhere((u) => u.$1 == j);
        }
      }
      if (values.isEmpty) continue;

      // Several labels on one header row: dates follow the label order.
      final count = values.length >= groups.length ? groups.length : 1;
      for (var g = 0; g < count; g++) {
        final key = groups[g].$1;
        if (found.containsKey(key)) continue;
        found[key] = (values[g], src);
        options.add((label: names[key]!, date: values[g]));
      }
    }

    Extracted<String> pick(String key) {
      final f = found[key];
      return f == null ? const Extracted<String>.none() : Extracted(f.$1, Confidence.high, source: f.$2);
    }

    var inv = pick('invoice');
    if (!inv.hasValue) {
      // An unlabelled date counts even when it equals the due date.
      final unique = unlabelled.map((u) => u.$2).toSet().toList();
      if (unique.isNotEmpty) {
        inv = Extracted(unique.first, unique.length == 1 ? Confidence.high : Confidence.low,
            note: unique.length == 1 ? null : 'Flera datum hittades');
      } else if (found.isNotEmpty) {
        inv = Extracted(found.values.first.$1, Confidence.low, note: 'Inget fakturadatum hittades. Kontrollera datumet.');
      }
    }
    for (final d in unlabelled.map((u) => u.$2).toSet()) {
      if (!options.any((o) => o.date == d)) options.add((label: 'Datum', date: d));
    }
    // "25.10.26" can be two recent dates; only a full date elsewhere settles it.
    final chosen = inv.value;
    if (chosen != null && inv.confidence == Confidence.high) {
      final showing = rows.where((r) => TextPatterns.dates(r.text).contains(chosen));
      if (showing.isNotEmpty && showing.every((r) => TextPatterns.hasAmbiguousDate(r.text))) {
        inv = Extracted(chosen, Confidence.medium, source: inv.source, note: 'Datumet kan läsas på två sätt. Kontrollera.');
      }
    }
    // The paper names a due date but no date came out next to its label (the
    // value sits apart from the label): the latest loose date after the invoice
    // date is taken, marked for checking. The due date decides the expense day.
    var due = pick('due');
    final namesDue = norm.any((n) => n.contains('förfall') || n.contains('forfall') || _fuzzyDueLabel(n) != null);
    if (!due.hasValue && namesDue) {
      final base = inv.value;
      final later = {for (final u in unlabelled) u.$2}.where((d) => base == null || d.compareTo(base) > 0).toList()..sort();
      if (later.isNotEmpty) {
        due = Extracted(later.last, Confidence.medium, note: 'Förfallodatumet stod inte vid sin rubrik. Kontrollera.');
      }
    }
    // No due date printed, but payment terms are ("Betalningsvillkor 30 dagar netto",
    // "Betalas inom 10 dagar"): the invoice date plus the days, marked for checking.
    // Days for a complaint ("anmärkningar … 8 dagar efter fakturadatum") are not terms.
    final base = SwedishDates.parseIso(inv.value ?? '');
    if (!due.hasValue && base != null) {
      final terms = [
        RegExp(r'\b(\d{1,3})\s*(?:dagar|dgr|d)\.?\s*netto\b'),
        RegExp(r'\bnetto\s*(\d{1,3})\s*(?:dagar|dgr|d)\b'),
        RegExp(r'betalningsvillkor\D{0,12}(\d{1,3})\s*(?:dagar|dgr|d)\b'),
        RegExp(r'\bbetala[sr]?\s+(?:inom|senast inom)\s+(\d{1,3})\s*(?:dagar|dgr)\b'),
      ];
      for (final n in norm) {
        if (RegExp(r'anmärk|anmark|reklam|dröjsmål|drojsmal|ränta|ranta').hasMatch(n)) continue;
        final days = [for (final t in terms) int.tryParse(t.firstMatch(n)?[1] ?? '')].nonNulls.where((d) => d > 0 && d <= 120).firstOrNull;
        if (days == null) continue;
        due = Extracted(SwedishDates.iso(base.add(Duration(days: days))), Confidence.medium,
            source: n, note: 'Beräknat: fakturadatum plus $days dagar enligt betalningsvillkoren. Kontrollera.');
        break;
      }
    }
    return (invoice: inv, due: due, payment: pick('payment'), options: options);
  }

  static int? _firstIndex(String n, Iterable<String> labels) {
    int? best;
    for (final l in labels) {
      final i = n.indexOf(l);
      if (i >= 0 && (best == null || i < best)) best = i;
    }
    return best;
  }

  // ---------- Payment details ----------

  static final _bankgiro = (
    RegExp(r'\b(bank[gq]iro(?:nr|nummer)?|bg)\b', caseSensitive: false),
    RegExp(r'(?<![\d-])\d{3,4}-\d{4}(?![\d-])'),
  );
  static final _plusgiro = (
    RegExp(r'\b(plus[gq]iro(?:nr|nummer)?|post[gq]iro(?:nr|nummer)?|pg)\b', caseSensitive: false),
    RegExp(r'(?<![\d-])(?:\d ?){1,7}-\d(?![\d-])'),
  );

  // ---------- Supplier, numbers ----------

  static const _skipSupplier = [
    'faktura', 'invoice', 'date of', 'date due', 'kvitto', 'datum', 'org', 'organisation', 'tel', 'telefon', 'www', 'http', '@', 'kund', 'kundnr',
    'kundnummer', 'sida', 'kopia', 'betald', 'ocr', 'bankgiro', 'plusgiro', 'att betala', 'adress', 'box ',
    'kontantnota', 'nota', 'orgnr', 'org.nr', 'momsreg', 'vat',
    'inbetalning', 'girering', 'registration',
  ];

  static String _squeeze(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9åäö]'), '');

  /// Collapses spaces and drops a cut-off label before a colon, as in
  /// "ntor: EVRY" when the photo cut "Leverantör".
  static String _clean(String s) {
    var t = s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    // A logo read as a bracket and a stray letter in front of the name: "(C Clas Ohlson".
    t = t.replaceFirst(RegExp(r'^[(\[{|<>*#]+\s*[A-Za-zÅÄÖåäö]?\s+(?=\S{2,})'), '');
    final m = RegExp(r'^[A-Za-zÅÄÖåäö]{1,12}\s*:\s*(.{2,})$').firstMatch(t);
    if (m != null) t = m.group(1)!.trim();
    return t;
  }

  /// Where [label] is printed in [row], spaces as printed. [fuzzy] also
  /// accepts a misread word close to it ("Fakturanummner").
  static Match? _findLabel(String row, String label, {String? fuzzy}) {
    final lower = row.toLowerCase();
    final exact = RegExp(label.split(' ').map(RegExp.escape).join(r'\s+')).firstMatch(lower);
    if (exact != null || fuzzy == null) return exact;
    return RegExp(r'[a-zåäö]{6,}')
        .allMatches(lower)
        .where((w) => TextPatterns.similarity(w[0]!, fuzzy) >= 0.8)
        .firstOrNull;
  }

  /// The value in the same column on the row below a row of labels:
  /// "Kundnummer.   OCR-nr:" over "612123   20000000000" gives 20000000000
  /// for OCR. Null unless the label row has several columns.
  static String? _sameColumnBelow(List<TextRow> rows, int i, int labelStart, RegExp value) {
    if (i + 1 >= rows.length) return null;
    final split = RegExp(r'\s{3,}');
    final gaps = split.allMatches(rows[i].text).toList();
    if (gaps.isEmpty) return null;
    final col = gaps.where((g) => g.start < labelStart).length;
    final below = rows[i + 1].text.split(split);
    if (col >= below.length) return null;
    return value.firstMatch(below[col].trim())?[0];
  }

}

class _VatInfo {
  final List<InvoiceVatLine> lines;
  final (Money, String)? explicitTotal;
  final Money? net;
  final Money? grossSum;
  final bool fromTable;

  /// Set when an amount was reinterpreted, for the user to check.
  final String? note;
  const _VatInfo(this.lines, this.explicitTotal, this.net, this.grossSum, this.fromTable, {this.note});
}

class _Payment {
  final Money? cash;
  final Money? change;
  final Money? card;
  const _Payment(this.cash, this.change, this.card);
}
