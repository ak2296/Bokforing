part of '../z_report_parser.dart';

extension _Readings on ZReportParser {
  ZReportDraft _bestReading(OcrResult ocr) {
    final base = _parseRows(ocr.rows());
    final amountsFirst = ZReportParser._amountsComeFirst(ocr.rows());
    if (!amountsFirst && ZReportParser._adds(base, base) && base.unlabelled == 0) return base;

    // On a curved page the amount column can be a line off, so try shifting
    // it. A shift is accepted only if the rows then add up to the total
    // exactly; being closer proves nothing and has given wrong amounts. The
    // total as read on its own row comes first.
    // A photo where the amount column sits higher than the names gives each
    // amount on the line above its name. That reading comes before the
    // shifts, so it wins a tie: a shift that moves every amount one name
    // down "adds up" just as well.
    // Both pairings use the same amounts and so add up alike; when the sales section
    // starts with an amount, the amount-first pairing is tried first and wins the tie.
    final before = _parseRows(ocr.rows(), amountFirst: true);
    final tries = [
      if (amountsFirst) before,
      base,
      if (!amountsFirst) before,
      for (final s in ocr.rowShifts()) _parseRows(ocr.rows(rightShift: s)),
    ];
    for (final t in tries) {
      ZReportDraft? best;
      for (final l in tries) {
        if (!ZReportParser._adds(l, t) || l.lines.length < 2) continue;
        if (best == null || ZReportParser._doubts(l) < ZReportParser._doubts(best)) best = l;
      }
      if (best != null) {
        return ZReportDraft(
          date: base.date,
          otherDates: base.otherDates,
          zNumber: base.zNumber,
          total: t.total,
          lines: best.lines,
          sectionFound: best.sectionFound,
          notes: best == base
              ? base.notes
              : [...base.notes, 'Beloppen stod inte på samma rad som namnen och har parats ihop. Kontrollera mot pappret.'],
          // Card and cash from the reading where both were read and add up.
          cash: tries.map((r) => r.cash).firstWhere(
              (c) => c.card.confidence == Confidence.high && c.cash.confidence == Confidence.high,
              orElse: () => base.cash),
        );
      }
    }
    // Nothing adds up. When the sales section starts with an amount and then a name, the
    // amounts stand on the line before their names (an A4 print read from a photo): pair
    // them that way, so only the misread rows are wrong and not every row.
    if (amountsFirst) {
      final first = before;
      return ZReportDraft(
        date: base.date,
        otherDates: base.otherDates,
        zNumber: base.zNumber,
        total: base.total,
        lines: first.lines,
        sectionFound: first.sectionFound,
        notes: [...base.notes, 'Beloppen stod inte på samma rad som namnen och har parats ihop. Kontrollera mot pappret.'],
        cash: base.cash,
      );
    }
    // Show the rows as read, and the difference to the user.
    return base;
  }

  /// An amount with no readable name: very short names are what OCR misses, so
  /// the category most often on earlier reports and not yet on this one is
  /// suggested (the shortest name when there is no history). The owner
  /// confirms it.
  ZLine _unnamedLine(Money amount, List<ZLine> lines, {bool guess = true}) {
    final used = {for (final l in lines) l.categoryId ?? l.suggestedCategoryId};
    final free = categories.where((c) => c.active && c.id != null && !used.contains(c.id)).toList()
      ..sort((a, b) {
        // The category most often on earlier reports first; without history, the shortest name.
        final byUse = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
        return byUse != 0 ? byUse : a.name.length.compareTo(b.name.length);
      });
    return ZLine(
      label: ZLine.unnamed,
      amount: amount,
      suggestedCategoryId: !guess || free.isEmpty ? null : free.first.id,
      match: MatchKind.possible,
      warning: 'Beloppet står på rapporten men namnet gick inte att läsa. Kontrollera mot pappret.',
    );
  }
}
