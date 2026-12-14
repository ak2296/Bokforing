part of '../invoice_parser.dart';

extension _Total on InvoiceParser {
  List<TotalCandidate> _totalCandidates(List<TextRow> rows, List<String> norm, _VatInfo vat, _Payment pay,
      {bool allowNegative = false}) {
    final out = <TotalCandidate>[];
    final pageBottom = rows.isEmpty ? 1.0 : rows.last.box.bottom;
    final vatSum = vat.explicitTotal?.$1 ?? (vat.lines.isEmpty ? null : Money.sum(vat.lines.map((l) => l.vat)));
    final expected = vat.net != null && vatSum != null ? vat.net! + vatSum : null;
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      // Positions are taken in the row as printed: collapsing its spaces
      // would join "3   125,00" into one number.
      final lower = rows[i].text.toLowerCase();
      String? label;
      double base = 0;
      var labelAt = -1, labelEnd = -1;
      for (final e in InvoiceParser._totalLabels.entries) {
        if (e.value <= base || !n.contains(e.key)) continue;
        // The last place the label is printed: "SUBTOTAL 1891,76 ATT BETALA 1892,00".
        final at = RegExp(e.key.split(' ').map(RegExp.escape).join(r'\s+')).allMatches(lower).lastOrNull;
        if (at == null) continue;
        label = e.key;
        base = e.value;
        labelAt = at.start;
        labelEnd = at.end;
      }
      // A photo can cut or misread the first letter: "lotalt", "fotalt",
      // "otaler".
      if (label == null && n.isNotEmpty) {
        final first = RegExp(r'\S+').firstMatch(lower);
        final word = first?[0] ?? '';
        if (TextPatterns.similarity(word, 'totalt') >= 0.8 || TextPatterns.similarity(word, 'totaler') >= 0.8) {
          label = 'totalt';
          base = 75;
          labelAt = first!.start;
          labelEnd = first.end;
        }
      }
      if (label == null) continue;

      // Only the amounts printed after the label belong to it, up to the next
      // word. Amounts before it belong to other labels on the same row.
      final run = InvoiceParser._amountsAfter(lower, labelEnd);
      // Words that rule a total out count only next to its label and amount.
      final windowEnd = run.isNotEmpty ? run.last.end : lower.length;
      if (InvoiceParser._excludedFromTotal(TextPatterns.normalize(lower.substring((labelAt - 15).clamp(0, labelAt), windowEnd)))) continue;
      // "Brutto" is also a VAT-table column header; only a row with one
      // amount counts as a total.
      if (label == 'brutto' && run.length > 1) continue;

      var amounts = run;
      var joinSource = rows[i].text.substring(labelEnd);
      // Label alone on its row: the amount may be on the next row, when that
      // row is nothing but amounts.
      if (amounts.isEmpty && i + 1 < rows.length && InvoiceParser._onlyAmounts(norm[i + 1])) {
        amounts = TextPatterns.amounts(rows[i + 1].text);
        joinSource = rows[i + 1].text;
      }
      // On a curved page the amount can be on the row above: only a row that
      // is nothing but an amount counts.
      if (amounts.isEmpty && i > 0 && RegExp(r'^[\d\s.,:\-]+(kr|sek)?$').hasMatch(norm[i - 1])) {
        amounts = TextPatterns.amounts(rows[i - 1].text);
        joinSource = rows[i - 1].text;
      }
      if (amounts.isEmpty) continue;
      var raw = amounts.last;
      // Digits split by OCR ("4 31 1,30"): joined they must equal net + VAT.
      if (expected != null && amounts.length > 1 && raw.value != expected) {
        final joined = Money.parse(joinSource.replaceAll(RegExp(r'(?<=\d)\s+(?=\d)'), '').replaceAll(RegExp(r'[^\d,.\-]'), ''));
        if (joined == expected) raw = AmountToken(expected, raw.start, raw.end, true);
      }
      if (raw.value.isZero || (raw.value.isNegative && !allowNegative && label != 'grand total fees')) continue;
      // A total can never be smaller than the VAT in it.
      if (vatSum != null && raw.value.abs() < vatSum.abs()) continue;
      // Compare magnitudes; a kreditnota gets its sign afterwards.
      final a = AmountToken(raw.value.abs(), raw.start, raw.end, raw.hasDecimals);

      var score = base;
      final reasons = <String>['etikett "$label"'];
      if (!a.hasDecimals) score -= 10;
      // Nor smaller than the printed net amount.
      if (vat.net != null && a.value < vat.net!.abs() - Money.ignoredDifference) {
        score -= 40;
        reasons.add('mindre än nettobeloppet');
      }
      if (rows[i].box.centerY > pageBottom * 0.4) score += 5;
      if (vat.net != null && vatSum != null) {
        final d = (vat.net! + vatSum - a.value).abs();
        if (d <= AccountingValidationEngine.totalTolerance(vat.lines.length)) {
          score += 30;
          reasons.add('stämmer med netto + moms');
        }
      }
      if (vat.grossSum != null && (vat.grossSum! - a.value).abs() <= const Money(100)) {
        score += 25;
        reasons.add('stämmer med momstabellen');
      }
      if (pay.cash != null && pay.change != null && pay.change!.ore > 0) {
        if (a.value == pay.cash! - pay.change!) {
          score += 30;
          reasons.add('stämmer med mottaget minus växel');
        } else if (a.value == pay.cash) {
          score -= 70;
          reasons.add('samma som mottaget kontant belopp');
        }
      }
      if (pay.card != null && pay.card == a.value) {
        score += 10;
        reasons.add('stämmer med kortbetalningen');
      }
      out.add(TotalCandidate(a.value, score, rows[i].text, reasons));
    }
    // A giro slip prints kronor and öre apart and no label: "159 00   4 >",
    // read as "4 >   159 00" when the slip was upside down.
    if (out.isEmpty) {
      for (var i = 0; i < rows.length; i++) {
        final m = RegExp(r'(?<!\d)(\d[\d ]{0,8}?) (\d{2})\s+\d\s*>').firstMatch(rows[i].text) ??
            RegExp(r'(?<!\d)\d\s*>\s+(\d[\d ]{0,8}?) (\d{2})(?!\d)').firstMatch(rows[i].text);
        final slip = m == null ? null : Money.parse('${m[1]!.replaceAll(' ', '')},${m[2]}');
        if (slip != null && !slip.isZero) {
          out.add(TotalCandidate(slip, 75, rows[i].text, const ['beloppet på inbetalningskortet']));
          break;
        }
      }
    }
    // "159 00" alone on its row, beside the slip's "#" or ">" code line.
    if (out.isEmpty) {
      bool nearCodeLine(int i) {
        for (var j = i - 2; j <= i + 2; j++) {
          if (j != i && j >= 0 && j < rows.length && RegExp(r'[#>]').hasMatch(rows[j].text)) return true;
        }
        return false;
      }

      for (var i = 0; i < rows.length; i++) {
        final m = RegExp(r'^\s*(\d{1,3}(?: \d{3})*) (\d{2})\s*$').firstMatch(rows[i].text);
        final slip = m == null ? null : Money.parse('${m[1]!.replaceAll(' ', '')},${m[2]}');
        if (slip != null && !slip.isZero && nearCodeLine(i)) {
          out.add(TotalCandidate(slip, 65, rows[i].text, const ['beloppet på inbetalningskortet']));
          break;
        }
      }
    }
    // No labelled row gave net + VAT, but an amount within rounding of it is
    // printed somewhere: a good candidate, to be checked since no label says so.
    bool near(Money v) => (v - expected!).abs() < Money.ignoredDifference;
    if (expected != null && !out.any((c) => near(c.value))) {
      for (var i = 0; i < rows.length; i++) {
        final hit = TextPatterns.amounts(rows[i].text).where((t) => near(t.value.abs())).firstOrNull;
        if (hit != null) {
          out.add(TotalCandidate(hit.value.abs(), 70, rows[i].text, const ['nära netto + moms']));
          break;
        }
      }
    }
    out.sort((x, y) => y.score.compareTo(x.score));
    return out;
  }

  _Payment _payment(List<TextRow> rows, List<String> norm) {
    Money? cash, change, card;
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      final a = TextPatterns.amounts(rows[i].text);
      if (a.isEmpty) continue;
      final v = a.last.value.abs();
      if (InvoiceParser._change.any((w) => n.contains(w)) || n.startsWith('ater ')) {
        change ??= v;
      } else if (InvoiceParser._cashReceived.any((w) => n.contains(w)) && !InvoiceParser._cardPaid.any((w) => n.contains(w))) {
        cash ??= v;
      } else if (InvoiceParser._cardPaid.any((w) => n.contains(w)) && !n.contains('kortnr')) {
        card ??= v;
      }
    }
    return _Payment(cash, change, card);
  }
}
