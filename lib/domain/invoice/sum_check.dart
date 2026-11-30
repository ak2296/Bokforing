part of '../invoice_parser.dart';

extension _SumCheck on InvoiceParser {
  /// Looks for three printed numbers that fit together: net × rate = VAT and
  /// net + VAT = total within rounding. Totals with a label are tried first.
  /// Only one VAT rate; a paper with several keeps what the labels gave.
  _VatInfo? _sumCheck(List<TextRow> rows, List<String> norm, List<TotalCandidate> candidates, _VatInfo vat) {
    final printed = <int>{};
    final vats = <int>{};
    // A separator can be lost: "58,50" read as "5850". Only digits with no
    // separator on a VAT row may be read that way, and only if the sums below
    // then hold, which never happens when 5850 as written already fits.
    final withoutSeparator = <int, Money>{};
    for (var i = 0; i < rows.length; i++) {
      for (final t in TextPatterns.amounts(rows[i].text)) {
        if (t.value.isZero || t.value.isNegative) continue;
        if (t.hasDecimals) {
          printed.add(t.value.ore);
          vats.add(t.value.ore);
        } else if (t.plainDigits && t.value >= Money.kr(100) && InvoiceParser._hasVatWord(norm[i])) {
          vats.add(t.value.ore ~/ 100);
          withoutSeparator[t.value.ore ~/ 100] = t.value;
        }
      }
    }
    final sorted = printed.toList()..sort((a, b) => b.compareTo(a));
    for (final total in [for (final c in candidates) c.value.abs().ore, ...sorted]) {
      for (final net in sorted) {
        if (net >= total || net < 100) continue;
        for (final rate in const [VatRate.twentyFive, VatRate.twelve, VatRate.six]) {
          final expected = VatCalculator.vatFromNet(Money(net), rate).ore;
          for (final v in vats) {
            if (v == net) continue;
            // A few öre off the rate, or up to 1 % when net + VAT is the total
            // to the öre (VAT summed from rounded item lines).
            final slack = net + v == total ? (v ~/ 100).clamp(3, 1 << 30) : 3;
            if ((v - expected).abs() > slack) continue;
            if ((net + v - total).abs() >= Money.ignoredDifference.ore) continue;
            final gross = Money(net + v);
            final asRead = printed.contains(v) ? null : withoutSeparator[v];
            return _VatInfo([InvoiceVatLine(rate: rate, vat: Money(v), net: Money(net), gross: gross)], null, Money(net), gross, true,
                note: asRead == null
                    ? null
                    : 'Momsen lästes som ${asRead.ore ~/ 100} utan komma. Den tolkades som ${Money(v).format()} '
                        'eftersom ${rate.label} av ${Money(net).format()} ger det och summan då stämmer. Kontrollera mot pappret.');
          }
        }
      }
    }
    return _twoRates(sorted, candidates) ?? _vatFromNetAndTotal(vat, candidates);
  }

  /// Two VAT rates: pairs (net, VAT) at different rates whose four amounts
  /// add up to a total within rounding. The paper must also print the sum of
  /// the nets or of the VATs, so four unrelated numbers can't fit by chance. With
  /// [needBothSums] it must print both sums, and then a total that cannot be read is
  /// taken as net plus VAT.
  _VatInfo? _twoRates(List<int> printed, List<TotalCandidate> candidates, {bool needBothSums = false}) {
    final set = printed.toSet();
    final pairs = <(int, int, VatRate)>[];
    for (final net in printed) {
      if (net < 100) continue;
      for (final rate in const [VatRate.twentyFive, VatRate.twelve, VatRate.six]) {
        final expected = VatCalculator.vatFromNet(Money(net), rate).ore;
        for (final v in printed) {
          if (v != net && v > 0 && (v - expected).abs() <= 3) pairs.add((net, v, rate));
        }
      }
    }
    final totals = [for (final c in candidates) c.value.abs().ore, ...printed];
    for (var a = 0; a < pairs.length; a++) {
      for (var b = a + 1; b < pairs.length; b++) {
        final p = pairs[a], q = pairs[b];
        if (p.$3 == q.$3) continue;
        final values = {p.$1, p.$2, q.$1, q.$2};
        if (values.length < 4) continue;
        final sumNet = p.$1 + q.$1, sumVat = p.$2 + q.$2;
        if (needBothSums
            ? !(set.contains(sumNet) && set.contains(sumVat))
            : !set.contains(sumNet) && !set.contains(sumVat)) {
          continue;
        }
        final total = totals.where((t) => (sumNet + sumVat - t).abs() < Money.ignoredDifference.ore).firstOrNull;
        if (total == null && !needBothSums) continue;
        return _VatInfo([
          for (final x in [p, q]) InvoiceVatLine(rate: x.$3, vat: Money(x.$2), net: Money(x.$1), gross: Money(x.$1 + x.$2)),
        ], (Money(sumVat), 'Summa av moms per momssats'), Money(sumNet), Money(sumNet + sumVat), true);
      }
    }
    return null;
  }

  /// The VAT amount could not be read, but a printed net and a printed total
  /// fit one rate: the VAT is the difference, to be checked.
  _VatInfo? _vatFromNetAndTotal(_VatInfo vat, List<TotalCandidate> candidates) {
    final net = vat.net;
    // Only when a VAT amount was printed and read wrong; with none printed the
    // VAT is reconstructed as summa minus netto further on.
    if (vat.explicitTotal == null && vat.lines.isEmpty) return null;
    if (net == null || net.isZero || candidates.isEmpty) return null;
    final total = candidates.first.value.abs();
    for (final rate in const [VatRate.twentyFive, VatRate.twelve, VatRate.six]) {
      final v = VatCalculator.vatFromNet(net.abs(), rate);
      if ((net.abs() + v - total).abs() >= Money.ignoredDifference) continue;
      final diff = total - net.abs();
      return _VatInfo([InvoiceVatLine(rate: rate, vat: diff, net: net.abs(), gross: total, calculated: true)], null, net.abs(),
          total, false,
          note: 'Momsen kunde inte läsas säkert. Den räknades fram som summan minus nettot '
              '(${rate.label} av ${net.abs().format()}). Kontrollera mot pappret.');
    }
    return null;
  }
}
