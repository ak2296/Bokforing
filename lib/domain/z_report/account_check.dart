part of '../z_report_parser.dart';

extension _AccountCheck on ZReportParser {
  /// The "Bokföringsunderlag" lists each category again: "150007 Försäljning vin -142,40"
  /// and "170007 Moms vin -35,60". Net and moms that fit a VAT rate to the öre prove each
  /// other, and give the row's amount. That names rows whose name could not be read and,
  /// only when the rows then add up to [total], puts right one misread digit. The owner
  /// is told on each changed row.
  List<ZLine> _checkAgainstAccounts(List<ZLine> lines, List<TextRow> rows, Money? total) {
    if (lines.isEmpty) return lines;
    final sales = <String, (String, Money)>{};
    final vats = <String, Money>{};
    for (final r in rows) {
      final m = RegExp(r'^\W{0,2}(1[57]\d{4})\.?\s+(.*)$').firstMatch(r.text);
      if (m == null) continue;
      final amounts = TextPatterns.amounts(m[2]!).where((a) => a.hasDecimals).toList();
      if (amounts.isEmpty) continue;
      // The last two digits pair a sales account with its moms account.
      final key = m[1]!.substring(4);
      final value = amounts.last.value.abs();
      if (m[1]!.startsWith('15')) {
        sales[key] = (ZReportParser._accountName(m[2]!.substring(0, amounts.last.start)), value);
      } else {
        vats[key] = value;
      }
    }
    if (sales.isEmpty) return lines;

    const rates = [VatRate.twentyFive, VatRate.twelve, VatRate.six];
    final proven = <(String, Money)>[];
    final netOnly = <(String, Money)>[];
    for (final e in sales.entries) {
      final (name, net) = e.value;
      final vat = vats[e.key];
      if (vat != null && rates.any((r) => (VatCalculator.vatFromNet(net, r).ore - vat.ore).abs() <= 3)) {
        proven.add((name, net + vat));
      } else {
        netOnly.add((name, net));
      }
    }

    final out = [...lines];
    final done = <int>{};
    bool needsName(ZLine l) => l.label == ZLine.unnamed || l.categoryId == null;
    ZLine renamed(ZLine l, String name, Money amount, String warning) {
      final label = l.label == ZLine.unnamed && name.isNotEmpty ? name : l.label;
      final byName = _match(name, null);
      final own = _match(label, null);
      final m = own.categoryId != null ? own : byName;
      return ZLine(
        label: label,
        amount: amount,
        printedRate: l.printedRate,
        categoryId: m.categoryId,
        suggestedCategoryId: m.categoryId == null ? (m.suggested ?? own.suggested) : null,
        match: m.categoryId != null ? m.match : (m.suggested ?? own.suggested) != null ? MatchKind.possible : MatchKind.none,
        warning: warning,
      );
    }

    // Rows whose amount the account list confirms: take the name from there.
    final unused = <(String, Money)>[];
    for (final (name, gross) in proven) {
      final i = [for (var k = 0; k < out.length; k++) if (!done.contains(k) && out[k].amount == gross) k].firstOrNull;
      if (i == null) {
        unused.add((name, gross));
        continue;
      }
      done.add(i);
      if (needsName(out[i])) out[i] = renamed(out[i], name, gross, 'Namn och belopp stämmer med bokföringsunderlaget. Kontrollera.');
    }
    // A net with no readable moms confirms a nameless row when net plus one rate is it.
    for (final (name, net) in netOnly) {
      final fits = [
        for (var k = 0; k < out.length; k++)
          if (!done.contains(k) &&
              out[k].label == ZLine.unnamed &&
              rates.any((r) => (net + VatCalculator.vatFromNet(net, r)) == out[k].amount))
            k
      ];
      if (fits.length != 1) continue;
      done.add(fits.single);
      out[fits.single] = renamed(out[fits.single], name, out[fits.single].amount, 'Namnet kommer från bokföringsunderlaget. Kontrollera.');
    }
    // One misread digit: only accepted when the rows then make up the day's sales.
    final corrected = [...out];
    var changes = 0;
    for (final (name, gross) in unused) {
      final near = [for (var k = 0; k < corrected.length; k++) if (!done.contains(k) && ZReportParser._oneDigitOff(corrected[k].amount, gross)) k];
      if (near.length != 1) continue;
      final k = near.single;
      done.add(k);
      changes++;
      corrected[k] = renamed(corrected[k], name, gross,
          'Rättat från ${corrected[k].amount.format()} till ${gross.format()} enligt bokföringsunderlaget. Kontrollera mot pappret.');
    }
    bool makesTotal(List<ZLine> list) =>
        total != null && (Money.sum(list.map((l) => l.amount)) - total).abs() < Money.ignoredDifference;
    if (changes > 0 && makesTotal(corrected)) return corrected;
    // Rows the photos did not take in: added only when they then make up the day's sales.
    final stillUnused = [
      for (final (name, gross) in unused)
        if (!corrected.any((l) => l.amount == gross)) (name, gross)
    ];
    final withMissing = [
      ...corrected,
      for (final (name, gross) in stillUnused)
        () {
          final m = _match(name, null);
          return ZLine(
            label: name.isEmpty ? ZLine.unnamed : name,
            amount: gross,
            categoryId: m.categoryId,
            suggestedCategoryId: m.suggested,
            match: m.categoryId != null ? m.match : (m.suggested != null ? MatchKind.possible : MatchKind.none),
            warning: '${ZReportParser.missingRow} Kontrollera mot pappret.',
          );
        }(),
    ];
    if (stillUnused.isNotEmpty && makesTotal(withMissing)) return withMissing;
    return out;
  }
}
