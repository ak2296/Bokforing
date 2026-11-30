part of '../invoice_parser.dart';

extension _Vat on InvoiceParser {
  _VatInfo _vat(List<TextRow> rows, List<String> norm) {
    final lines = <InvoiceVatLine>[];
    (Money, String)? explicitTotal;
    Money? net;
    Money? grossSum;
    var fromTable = false;

    // 1. A VAT table: header with "moms" and "netto"/"brutto"/"exkl", rows of
    //    numbers below it. Column order is found from the arithmetic.
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      // A heading has no amounts, but its "%" can be misread: "Moms 8 Varuvärde".
      final inHeading = TextPatterns.amounts(rows[i].text);
      final isHeader = InvoiceParser._hasVatWord(n) &&
          (n.contains('netto') ||
              n.contains('brutto') ||
              n.contains('exkl') ||
              n.contains('underlag') ||
              n.contains('varuvärde') ||
              n.contains('varuvarde') ||
              n.contains('net') ||
              n.contains('gross') ||
              n.contains('excl')) &&
          (inHeading.isEmpty ||
              (inHeading.length == 1 && !inHeading.single.hasDecimals && inHeading.single.value < Money.kr(100)));
      if (!isHeader) continue;
      final tableLines = <InvoiceVatLine>[];
      for (var j = i + 1; j < rows.length && j <= i + 6; j++) {
        var line = _tableRow(rows[j].text);
        // "Momskod Stan..25,00" with its amounts on the row below.
        if (line == null && j + 1 < rows.length && InvoiceParser._onlyAmounts(norm[j + 1])) {
          line = _tableRow('${rows[j].text}   ${rows[j + 1].text}');
          if (line != null) j++;
        }
        if (line == null) {
          // A lone amount is the end of the row above, wrapped by OCR.
          if (tableLines.isNotEmpty && !RegExp(r'^[\d\s.,]+$').hasMatch(rows[j].text.trim())) break;
          continue;
        }
        tableLines.add(line);
      }
      if (tableLines.isNotEmpty) {
        lines.addAll(tableLines.where((l) => !l.vat.isZero || (l.net != null && !l.net!.isZero)));
        fromTable = true;
        if (tableLines.every((l) => l.net != null)) net = Money.sum(tableLines.map((l) => l.net!));
        if (tableLines.every((l) => l.gross != null)) grossSum = Money.sum(tableLines.map((l) => l.gross!));
        break;
      }
    }

    // 2. Rows like "Moms 25% 250,00", "25% moms 250,00", "Moms 6% på 491,87 29,47".
    if (lines.isEmpty) {
      for (var i = 0; i < rows.length; i++) {
        final n = norm[i];
        // "25,00 % av 15.808,60": the amount is what the VAT is calculated on.
        final base = RegExp(r'%\s*(?:av|på|of)\s+(\d[\d .,]*\d)').firstMatch(rows[i].text);
        if (base != null && !InvoiceParser._isNetOrRegistration(n)) {
          final rate = TextPatterns.rate(rows[i].text);
          final baseAmount = Money.parse(base.group(1)!);
          if (rate != null && baseAmount != null) {
            lines.add(_lineFromBase(rate, baseAmount, rows, i));
            net ??= baseAmount;
            continue;
          }
        }
        if (!InvoiceParser._hasVatWord(n) || InvoiceParser._isNetOrRegistration(n)) continue;
        final rate = TextPatterns.rate(rows[i].text);
        if (rate == null) continue;
        final a = TextPatterns.amounts(rows[i].text);
        if (a.isEmpty) continue;
        final line = _lineFromAmounts(rate, a.map((t) => t.value).toList());
        if (line != null && !line.vat.isZero) lines.add(line);
      }
    }

    // 3. Total VAT and net amount rows.
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      var a = TextPatterns.amounts(rows[i].text);
      // "Varav moms" alone, its amount on the row below or above. A bare
      // "Moms" is often a heading, with rounding or another figure below it.
      if (a.isEmpty && RegExp(r'(varav|summa|total|totalt)\s+moms\W*$').hasMatch(n)) {
        if (i + 1 < rows.length && InvoiceParser._onlyAmounts(norm[i + 1])) {
          a = TextPatterns.amounts(rows[i + 1].text);
        } else if (i > 0 && InvoiceParser._onlyAmounts(norm[i - 1])) {
          a = TextPatterns.amounts(rows[i - 1].text);
        }
      }
      if (a.isEmpty) continue;
      // "Momspliktigt belopp"/"Momspl." is the taxable base: used only to
      // check the arithmetic, never recorded as an amount.
      final isRegistration = const ['momsreg', 'moms nr', 'momsnr', 'moms-nr', 'moms no', 'vat no', 'vat reg', 'vat number'].any(n.contains);
      final isNetRow = InvoiceParser._isNetOrRegistration(n) && !isRegistration;
      if (isNetRow && !n.contains('brutto') && !n.contains('gross') && !fromTable) {
        // A net of 0,00 comes from a shifted column, never from a real paper.
        if (!a.last.value.isZero) net ??= a.last.value;
        continue;
      }
      // Total VAT: "Moms", "Momsbelopp", "Varav moms", "Total moms",
      // "Mervärdesskatt", "VAT", "VAT amount", "Total VAT", "Tax".
      final isVatTotal = (n.contains('total moms') ||
              n.contains('moms totalt') ||
              n.contains('summa moms') ||
              n.contains('varav moms') ||
              n.contains('momsbelopp') ||
              n.contains('mervärdesskatt') ||
              n.contains('total vat') ||
              n.contains('vat total') ||
              n.contains('vat amount') ||
              n.contains('total tax') ||
              n.contains('tax amount') ||
              n.contains('of which vat') ||
              RegExp(r'^(moms|vat|tax|mva)\b[^%]*$').hasMatch(n)) &&
          TextPatterns.rate(rows[i].text) == null &&
          !InvoiceParser._isNetOrRegistration(n) &&
          !n.contains('varuvärde') &&
          !n.contains('varuvarde');
      // A small whole number is a misread rate ("Moms 8"), not an amount.
      final looksLikeAmount = a.length == 1 && (a.single.hasDecimals || a.single.value >= Money.kr(30));
      if (isVatTotal && looksLikeAmount) explicitTotal ??= (a.single.value, rows[i].text);
    }
    // A sum row with net, VAT and gross that add up to the öre ("Summa
    // 1 124,20 233,55 1 357,75") is the strongest VAT source on the page.
    final triple = _sumRow(rows, norm);
    if (triple != null && explicitTotal?.$1 != triple.vat) {
      explicitTotal = (triple.vat, triple.row);
      net = triple.net;
      grossSum = triple.gross;
      if (lines.isNotEmpty && Money.sum(lines.map((l) => l.vat)) != triple.vat) {
        lines.clear();
        fromTable = false;
      }
    }
    if (net == null && lines.isNotEmpty && lines.every((l) => l.net != null)) {
      net = Money.sum(lines.map((l) => l.net!));
    }
    return _VatInfo(lines, explicitTotal, net, grossSum, fromTable);
  }

  ({Money net, Money vat, Money gross, String row})? _sumRow(List<TextRow> rows, List<String> norm) {
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      final first = n.split(' ').first;
      final fuzzy = ['totaler', 'totalt', 'summa'].any((w) => TextPatterns.similarity(first, w) >= 0.7);
      if (!fuzzy && !RegExp(r'\b(summa|totalt?|totaler|total amount)\b').hasMatch(n)) continue;
      if (n.contains('delsumma') || n.contains('subtotal') || n.contains('rabatt')) continue;
      final a = [for (final t in TextPatterns.amounts(rows[i].text)) if (t.hasDecimals && !t.value.isNegative) t.value];
      if (a.length < 3) continue;
      for (var k = 0; k + 2 < a.length; k++) {
        final net = a[k], vat = a[k + 1], gross = a[k + 2];
        if (net + vat != gross || vat.isZero) continue;
        // 6 % to 25 % of the net, the Swedish rates and their mixes.
        if (vat.ore * 1000 < net.ore * 56 || vat.ore * 1000 > net.ore * 251) continue;
        return (net: net, vat: vat, gross: gross, row: rows[i].text);
      }
    }
    return null;
  }

  /// The VAT read from a printed rate and a printed net amount, when the
  /// paper's VAT amount itself could not be read. Only with exactly one rate
  /// printed beside a VAT word, and only when net + VAT is the total.
  ({VatRate rate, Money vat, Money net, String note})? _vatFromPrintedRate(
      List<TextRow> rows, List<String> norm, Money total) {
    final rates = <int>{};
    for (var i = 0; i < rows.length; i++) {
      if (!InvoiceParser._hasVatWord(norm[i])) continue;
      final r = TextPatterns.rate(rows[i].text);
      if (r != null && r.basisPoints > 0) rates.add(r.basisPoints);
    }
    if (rates.length != 1) return null;
    final rate = VatRate(rates.single);
    for (final r in rows) {
      for (final t in TextPatterns.amounts(r.text)) {
        if (!t.hasDecimals || t.value >= total || t.value.isZero) continue;
        final v = VatCalculator.vatFromNet(t.value, rate);
        if ((t.value + v - total).abs() >= Money.ignoredDifference) continue;
        final vat = total - t.value;
        return (
          rate: rate,
          vat: vat,
          net: t.value,
          note: 'Momsbeloppet kunde inte läsas. Det räknades fram: ${rate.label} av ${t.value.format()} '
              'ger ${vat.format()}, och tillsammans blir det summan. Kontrollera mot pappret.',
        );
      }
    }
    return null;
  }

  /// The VAT on a printed base, taken from a neighbouring row when one has the
  /// right amount ("MOMS 3.952,15"), otherwise calculated and marked as such.
  InvoiceVatLine _lineFromBase(VatRate rate, Money base, List<TextRow> rows, int i) {
    final expected = VatCalculator.vatFromNet(base, rate);
    for (final j in [i - 1, i + 1, i - 2, i + 2]) {
      if (j < 0 || j >= rows.length) continue;
      for (final t in TextPatterns.amounts(rows[j].text)) {
        if ((t.value - expected).abs() < Money.ignoredDifference) {
          return InvoiceVatLine(rate: rate, vat: t.value, net: base, gross: base + t.value);
        }
      }
    }
    return InvoiceVatLine(rate: rate, vat: expected, net: base, gross: base + expected, calculated: true);
  }

  /// Reads one VAT-table row: a rate followed by two or three amounts in any
  /// column order. Returns null when the numbers do not fit together.
  InvoiceVatLine? _tableRow(String row) {
    var rate = TextPatterns.rate(row);
    final tokens = TextPatterns.amounts(row);
    var amounts = tokens.map((t) => t.value).toList();
    if (rate == null && tokens.isNotEmpty) {
      // A rate printed without "%" ("6,00"), first in the row, possibly glued
      // to dots ("Stan..25,00").
      final m = RegExp(r'(?<![\d,])(6|12|25)[,.]00(?!\d)').firstMatch(row);
      if (m != null && tokens.every((t) => t.end <= m.start || t.start >= m.start)) {
        final others = tokens.where((t) => t.start >= m.end || t.end <= m.start).toList();
        if (others.isNotEmpty && others.first.start >= m.end) {
          rate = VatRate(int.parse(m[1]!) * 100);
          amounts = others.map((t) => t.value).toList();
        }
      }
    }
    if (rate == null || amounts.length < 2) return null;
    return _lineFromAmounts(rate, amounts, requireConsistent: true);
  }

  InvoiceVatLine? _lineFromAmounts(VatRate rate, List<Money> amounts, {bool requireConsistent = false}) {
    if (amounts.length == 1) {
      return requireConsistent ? null : InvoiceVatLine(rate: rate, vat: amounts.single);
    }
    // Try every pair (vat, base) and an optional gross.
    for (var vi = 0; vi < amounts.length; vi++) {
      for (var bi = 0; bi < amounts.length; bi++) {
        if (vi == bi) continue;
        final vat = amounts[vi];
        final base = amounts[bi];
        if (base.isZero) continue;
        final fromNet = VatCalculator.vatFromNet(base, rate);
        final gross = base + vat;
        // Rows summed from rounded item VAT can be a few öre off; up to 1 %
        // of the VAT is accepted when net + VAT = gross is printed exactly.
        final exactGross = amounts.any((x) => x == gross && x != vat && x != base);
        final slack = exactGross ? Money((vat.abs().ore ~/ 100).clamp(3, 1 << 30)) : const Money(3);
        if ((fromNet - vat).abs() <= slack) {
          final printedGross = amounts.where((x) => (x - gross).abs() <= const Money(2)).firstOrNull;
          return InvoiceVatLine(rate: rate, vat: vat, net: base, gross: printedGross ?? gross);
        }
        final fromGross = VatCalculator.vatFromGross(base, rate);
        if ((fromGross - vat).abs() <= const Money(3) && base.abs() > vat.abs()) {
          return InvoiceVatLine(rate: rate, vat: vat, gross: base, net: base - vat);
        }
      }
    }
    if (requireConsistent) return null;
    // Not consistent: keep the last amount as the printed VAT; validation
    // will flag it for the user.
    return InvoiceVatLine(rate: rate, vat: amounts.last);
  }
}
