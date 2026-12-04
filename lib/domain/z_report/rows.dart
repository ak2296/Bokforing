part of '../z_report_parser.dart';

extension _Rows on ZReportParser {
  /// The day a report ends when it started the evening before, right after the last
  /// closing ("Från 2026-12-02 22:09, Till 2026-12-03 22:06"): that day's sales. Null for a
  /// report started in the day, also one that ends after midnight, and for one that ends
  /// in the same night. The words "Från" and "Till" are often not read, so the two first
  /// times after the title are taken. The spaces and lost dashes of a misread date are
  /// accepted.
  String? _evening(List<TextRow> rows, int titleRow, bool Function(String) plausible) {
    if (titleRow < 0) return null;
    final re = RegExp(r'(?<!\d)(20\d\d)\s?[-./ ]\s?(\d\d)\s?[-./ ]\s?(\d\d)\s+(\d\d)\s?[:.]?\s?\(?([\dOoCcG]\d)');
    final stamps = <(DateTime, String)>[];
    for (final r in rows.skip(titleRow).take(6)) {
      // "Utskriven" and "Tid" are when it was printed.
      if (RegExp(r'utskri|skriven|printed|\btid\b', caseSensitive: false).hasMatch(r.text)) continue;
      for (final m in re.allMatches(r.text)) {
        final iso = '${m[1]}-${m[2]}-${m[3]}';
        final day = SwedishDates.parseIso(iso);
        final h = int.parse(m[4]!), min = int.parse(m[5]!.replaceAll(RegExp('[OoCcG]'), '0'));
        if (day != null && plausible(iso) && h < 24 && min < 60) stamps.add((DateTime.utc(day.year, day.month, day.day, h, min), iso));
      }
    }
    if (stamps.length < 2) return null;
    final (start, _) = stamps[0];
    final (end, iso) = stamps[1];
    final hours = end.difference(start).inHours;
    return start.hour >= 17 && hours >= 14 && hours <= 30 ? iso : null;
  }

  ZReportDraft _parseRows(List<TextRow> ocrRows, {bool amountFirst = false}) {
    final rows = [
      for (final r in ZReportParser._pairLabelsWithAmounts(ocrRows, amountFirst: amountFirst)) TextRow(ZReportParser._letterDigits(ZReportParser._stripFooter(r.text)), r.box, r.index)
    ];
    final norm = [for (final r in rows) TextPatterns.normalize(r.text).replaceAll(RegExp(r'\bz\s*[-–]\s*rapport'), 'z-rapport')];
    final notes = <String>[];

    // Category section.
    var start = -1;
    for (var i = 0; i < rows.length; i++) {
      if (ZReportParser._sectionStart.any((s) => norm[i].contains(s)) && TextPatterns.amounts(rows[i].text).isEmpty) {
        start = i + 1;
        break;
      }
    }
    if (start < 0) {
      final i = norm.indexWhere((n) => ZReportParser._looksLikeSalesHeading(n));
      if (i >= 0 && !TextPatterns.amounts(rows[i].text).any((a) => a.hasDecimals)) start = i + 1;
    }
    var end = rows.length;
    if (start >= 0) {
      for (var i = start; i < rows.length; i++) {
        final isHeading = TextPatterns.amounts(rows[i].text).isEmpty && ZReportParser._sectionEnd.any((s) => norm[i].contains(s));
        final isSectionTotal = ZReportParser._totalLabels.entries.any((e) => e.value >= 80 && norm[i].contains(e.key));
        if (isHeading || isSectionTotal || ZReportParser._isVatTable(norm[i]) || (ZReportParser._sectionEnd.any((s) => norm[i].startsWith(s)))) {
          end = i;
          break;
        }
      }
    }

    final lines = <ZLine>[];
    // Without a sales section, the sums for all time ("Grand total") and the
    // account list ("Bokföringsunderlag") below are never sales; nor is
    // anything after them.
    var stop = rows.length;
    if (start < 0) {
      final i = norm.indexWhere((n) =>
          RegExp(r'^gr[ao]n?d\s*total|momsgrupp').hasMatch(n) || (n.contains('underla') && !n.startsWith('underlag')));
      if (i >= 0) stop = i;
    }
    final range = start >= 0 ? [for (var i = start; i < end; i++) i] : [for (var i = 0; i < stop; i++) i];
    // When the sales amounts have öre, a whole number is not one of them: it
    // comes from other text, like "360" in the footer's onslip360.com.
    final found = [for (final i in range) ...TextPatterns.amounts(rows[i].text).reversed.take(1)];
    final decimalsOnly = found.where((a) => a.hasDecimals).length * 2 >= found.length;
    final hasLetters = RegExp(r'[A-Za-zÅÄÖåäö]{2,}');
    var unlabelled = 0;
    final nameless = <Money>[];
    for (final i in range) {
      final amounts = TextPatterns.amounts(rows[i].text);
      if (amounts.isEmpty) {
        if (start >= 0 && hasLetters.hasMatch(rows[i].text) && !ZReportParser._isFooter(norm[i])) unlabelled++;
        continue;
      }
      final amount = amounts.last;
      final label = ZReportParser._label(rows[i].text, amount.start);
      final nameLike = label.isNotEmpty && (hasLetters.hasMatch(label) || _looksLikeShortName(label));
      // In a sales section a misread "1 347." (grouped thousands) or "Drycka 40"
      // (a category's own name) is still an amount.
      final wholeIsSale = start >= 0 &&
          (!amount.plainDigits ||
              (nameLike && const {MatchKind.exact, MatchKind.remembered}.contains(_match(label, null).match)));
      if (decimalsOnly && !amount.hasDecimals && !wholeIsSale) continue;
      // Without a section: account rows ("150001 Försäljning Mat") and
      // negative amounts are not the day's sales.
      if (start < 0 && (amount.value.isNegative || RegExp(r'^\W?\w?\d{5,}\s').hasMatch(norm[i]))) continue;
      if (!nameLike) {
        // A row with a rate ("12%  714,29  85,71") is VAT, not a sale.
        if (start >= 0 && (amount.hasDecimals || wholeIsSale) && !amount.value.isZero && !rows[i].text.contains('%')) {
          nameless.add(amount.value);
        }
        continue;
      }
      if (ZReportParser._notSales.any((w) => norm[i].contains(w))) continue;
      final m = _match(label, TextPatterns.rate(rows[i].text));
      // Outside a category section only keep rows that look like a category.
      if (start < 0 && (m.match == MatchKind.none || m.match == MatchKind.ignored)) continue;
      if (start < 0 && ZReportParser._notTotal.any((w) => norm[i].contains(w))) continue;
      lines.add(ZLine(
        label: label,
        amount: amount.value,
        printedRate: TextPatterns.rate(rows[i].text),
        categoryId: m.categoryId,
        suggestedCategoryId: m.suggested,
        match: m.match,
        warning: m.warning,
      ));
    }
    // A name one letter off a category that is not on the report yet ("Vir" for
    // "Vin"): only suggested, the owner confirms. Skipped when more than one
    // category fits.
    final taken = {for (final l in lines) if (l.categoryId != null) l.categoryId};
    for (var k = 0; k < lines.length; k++) {
      final l = lines[k];
      if (l.match != MatchKind.none) continue;
      final near = _oneLetterOff(l.label, taken);
      if (near == null) continue;
      taken.add(near.id);
      lines[k] = ZLine(
        label: l.label,
        amount: l.amount,
        printedRate: l.printedRate,
        suggestedCategoryId: near.id,
        match: MatchKind.possible,
        warning: 'Liknar "${near.name}". Kontrollera mot pappret.',
      );
    }
    // With several nameless amounts a guess is more often wrong than right, so none is made.
    for (final a in nameless) {
      lines.add(_unnamedLine(a, lines, guess: nameless.length == 1));
    }
    if (start < 0) {
      notes.add('Ingen avdelning med försäljning per varugrupp hittades. Raderna matchades mot dina kategorier.');
    }

    // Total.
    Extracted<Money> total = const Extracted.none();
    var bestScore = 0;
    final candidates = <(int, Money, String)>[];
    for (var i = 0; i < rows.length; i++) {
      if (i >= start && i < end && start >= 0) continue;
      final n = norm[i];
      var score = 0;
      String? label;
      for (final e in ZReportParser._totalLabels.entries) {
        if (n.contains(e.key) && e.value > score) {
          score = e.value;
          label = e.key;
        }
      }
      // Misread: "Perioderns försåljning".
      // Also "Periodens försäljining".
      if (score < 100 && RegExp(r'^period\w* f\S*j\S*ng').hasMatch(n)) {
        score = 100;
        label = 'periodens försäljning';
      }
      // "Försäljningskvitton (49)": the sum of the day's sales receipts, also
      // misread ("Füradljningskvillon").
      final first = ZReportParser._fold(n.split(' ').first.replaceAll(RegExp(r'[^a-zåäöü]'), ''));
      if (score < 85 && TextPatterns.similarity(first, 'forsaljningskvitton') >= 0.7) {
        score = 85;
        label = 'försäljningskvitton';
      }
      if (label == null) continue;
      if (ZReportParser._notTotal.any((w) => n.contains(w)) && score < 90) continue;
      if (n.contains('grand total') || n.contains('ackumulerad') || n.contains('exkl')) continue;
      var amounts = TextPatterns.amounts(rows[i].text);
      if (amounts.isEmpty && i + 1 < rows.length && TextPatterns.amounts(rows[i + 1].text).length == 1) {
        amounts = TextPatterns.amounts(rows[i + 1].text);
      }
      if (amounts.isEmpty) continue;
      // A garbled "8 169,G6" must not give "6": a total has its öre, and it is not
      // smaller than one of the rows it adds up (a row with a category).
      if (decimalsOnly && !amounts.last.hasDecimals) continue;
      if (lines.any((l) => l.categoryId != null && l.amount > amounts.last.value)) continue;
      candidates.add((score, amounts.last.value, rows[i].text));
      if (score > bestScore) {
        bestScore = score;
        total = Extracted(amounts.last.value, score >= 90 ? Confidence.high : Confidence.medium,
            source: rows[i].text);
      }
    }
    // Registers word the total differently and may print it with and without
    // moms. The labelled total the sales rows add up to is the one.
    if (lines.isNotEmpty) {
      final rowSum = Money.sum(lines.map((l) => l.amount));
      final fits = candidates.where((c) => (c.$2 - rowSum).abs() < Money.ignoredDifference).toList()
        ..sort((a, b) => b.$1.compareTo(a.$1));
      if (fits.isNotEmpty) total = Extracted(fits.first.$2, Confidence.high, source: fits.first.$3);
    }
    // Card and cash payments together are also the day's sales.
    if (!total.hasValue) {
      Money? paidBy(RegExp word) {
        for (var i = 0; i < rows.length; i++) {
          final a = TextPatterns.amounts(rows[i].text);
          if (word.hasMatch(norm[i]) && a.isNotEmpty && a.last.hasDecimals) return a.last.value;
        }
        return null;
      }

      final card = paidBy(RegExp(r'^kort\b'));
      final cash = paidBy(RegExp(r'^kontanter?\b'));
      if (card != null && cash != null) {
        total = Extracted(card + cash, Confidence.medium, source: 'Kort + kontanter');
      }
    }
    // Settled card plus settled cash is the day's sales; sure when the same figure is
    // printed somewhere else on the paper too.
    final settled = ZCash.settlement(rows, norm);
    if (settled.card != null && settled.cash != null) {
      final sum = settled.card! + settled.cash!;
      if (!total.hasValue || (total.confidence != Confidence.high && total.value != sum)) {
        final printed = rows.any((r) => TextPatterns.amounts(r.text).any((a) => a.value == sum));
        total = Extracted(sum, printed ? Confidence.high : Confidence.medium,
            source: 'Avräkningskonto kort + kontant', note: 'Räknat: avräknad kort plus avräknad kontant');
      }
    }
    if (!total.hasValue) notes.add('Dagsförsäljningen hittades inte. Fyll i den från rapporten.');

    // Business date: labelled dates first, never the phone's clock.
    // A period "Från … Till …": the business date is the "Från" date.
    // Print timestamps ("Utskriven …") are never the business date.
    final latest = (today ?? DateTime.now()).add(const Duration(days: 31));
    bool plausible(String iso) {
      final dt = SwedishDates.parseIso(iso);
      return dt != null && !dt.isAfter(latest) && dt.year >= 2000;
    }

    final dates = <String>[];
    String? labelled;
    String? labelledSrc;
    // The report belongs to the day it starts: the date after "Från"/"From".
    // "Till" is only when recording ended. A printed period is the fallback.
    String? from;
    String? fromSrc;
    String? periodStart;
    String? periodSrc;
    String? title;
    String? titleSrc;
    final titleRow = norm.indexWhere((n) => TextPatterns.containsAny(n, ZReportParser._titleWords));
    final hasPeriod = rows.any((r) => TextPatterns.dates(r.text).isNotEmpty && RegExp(r'\d\s*[-–]\s*\d{4}-').hasMatch(r.text));
    // "Tid: 2026-11-04 20:31" is when the report was printed.
    final printedAt = RegExp(r'\btid\s*:?\s*\d{4}-\d{2}-\d{2}', caseSensitive: false);
    for (var i = 0; i < rows.length; i++) {
      if (ZReportParser._printStamp.any((w) => norm[i].contains(w))) continue;
      // A bare date above the report title, or beside a printed period, is the
      // browser's print date in the page margin, never the business date.
      final bare = !RegExp(r'[a-zåäö]{2,}').hasMatch(norm[i]);
      if (bare && (i < titleRow || (hasPeriod && i <= titleRow + 2))) continue;
      var text = rows[i].text.replaceAll(printedAt, ' ');
      // The print time can stand before the title on the same line:
      // "2026-11-05 16:56   Z-Rapport (2026-11-04 00:00 - 2026-11-04 23:59)".
      if (i == titleRow) {
        final lower = text.toLowerCase();
        final at = [for (final w in ZReportParser._titleWords) lower.indexOf(w)].where((x) => x > 0).fold<int?>(null, (a, b) => a == null || b < a ? b : a);
        if (at != null) text = text.substring(at);
      }
      // A date far in the future is a misread, never a business date.
      final d = TextPatterns.dates(text).where(plausible).toList();
      // A period "2026-11-04 00:00 - 2026-11-04 23:59" starts on the sales day,
      // also when both ends fall on the same date.
      final period = RegExp(r'(\d{4}-\d{2}-\d{2})\s+\d{1,2}[:.]\d{2}\s*[-–]\s*\d{4}-\d{2}-\d{2}').firstMatch(text);
      if (periodStart == null && period != null && plausible(period[1]!)) {
        periodStart = period[1];
        periodSrc = rows[i].text;
      }
      dates.addAll(d);
      if (i == titleRow && d.isNotEmpty) {
        title = d.first;
        titleSrc = rows[i].text;
      }
      // A period "2026-10-30 06:00 – 2026-10-31 05:59": the first is Från.
      if (periodStart == null &&
          d.length >= 2 &&
          RegExp(r'(period|\s[-–]\s|\btill\b|\bto\b|\btom\b|t\.o\.m)').hasMatch(norm[i])) {
        periodStart = d.first;
        periodSrc = rows[i].text;
      }
      // Also misread: "Fran", "Fràn".
      // Also "Öppnad"/"Opened" for when the day was opened, and Norwegian "Fra".
      final fromIdx =
          // Not \b: it does not see å, ä and ö as letters.
          RegExp(r'(?<![a-zåäö])(fr[aåàáâä]n|fr\.?o\.?m\.?|from|fra|opened|öppnad(es)?)(?![a-zåäö])').firstMatch(norm[i]);
      if (from == null && fromIdx != null) {
        final after = TextPatterns.dates(rows[i].text.substring(fromIdx.start.clamp(0, rows[i].text.length)))
            .where(plausible)
            .toList();
        if (after.isNotEmpty) {
          from = after.first;
          fromSrc = rows[i].text;
        } else if (d.isEmpty && i + 1 < rows.length) {
          final next = TextPatterns.dates(rows[i + 1].text);
          if (next.isNotEmpty) {
            from = next.first;
            fromSrc = '${rows[i].text} / ${rows[i + 1].text}';
          }
        }
      }
      if (d.isNotEmpty &&
          labelled == null &&
          TextPatterns.containsAny(norm[i], ['affärsdag', 'bokföringsdag', 'försäljningsdag', 'datum', 'period', 'rapportdatum'])) {
        labelled = d.first;
        labelledSrc = rows[i].text;
      }
    }
    final unique = dates.toSet().toList();
    // A daily report starts on the day it ends. When "Från" is days away from a date that
    // the paper prints at least twice ("Till" and the print time), "Från" was misread.
    String? agreed;
    // The date that would otherwise be taken: "Från", or the first one found.
    final first = from ?? periodStart ?? (unique.isEmpty ? null : unique.first);
    if (first != null && title == null && labelled == null) {
      final votes = <String, int>{};
      for (final r in rows) {
        for (final d in TextPatterns.dates(r.text).where(plausible)) {
          votes[d] = (votes[d] ?? 0) + 1;
        }
      }
      final start = SwedishDates.parseIso(first)!;
      for (final e in votes.entries) {
        if (e.value >= 2 && votes[first] == 1 && SwedishDates.parseIso(e.key)!.difference(start).inDays.abs() > 2) {
          agreed = e.key;
        }
      }
    }
    Extracted<String> date;
    if (agreed != null) {
      date = Extracted(agreed, Confidence.medium,
          note: 'Första datumet lästes som $first, men rapportens andra datum är $agreed. Kontrollera.');
    } else if (_evening(rows, titleRow, plausible) case final String till) {
      date = Extracted(till, Confidence.medium,
          note: 'Rapporten började kvällen innan, efter förra stängningen, och slutade den här dagen. Kontrollera.');
    } else if (from != null) {
      date = Extracted(from, Confidence.high, source: fromSrc, note: 'Från-datum i rapportens period');
    } else if (periodStart != null) {
      date = Extracted(periodStart, Confidence.high, source: periodSrc, note: 'Första dagen i rapportens period');
    } else if (title != null) {
      date = Extracted(title, unique.length == 1 ? Confidence.high : Confidence.medium, source: titleSrc);
    } else if (labelled != null) {
      date = Extracted(labelled, unique.length == 1 ? Confidence.high : Confidence.medium, source: labelledSrc);
    } else if (unique.length == 1) {
      date = Extracted(unique.single, Confidence.medium);
    } else if (unique.isNotEmpty) {
      date = Extracted(unique.first, Confidence.low, note: 'Flera datum hittades. Kontrollera vilket som är försäljningsdagen.');
    } else {
      date = const Extracted.none();
      notes.add('Inget datum hittades. Fyll i försäljningsdagen.');
    }

    final checked = _checkAgainstAccounts(lines, rows, total.value);
    final added = checked.where((l) => l.warning?.startsWith(ZReportParser.missingRow) ?? false).length;
    if (added > 0) {
      notes.add('$added ${added == 1 ? 'rad' : 'rader'} saknades i läsningen och är hämtade från bokföringsunderlaget. '
          'Har du tagit rapporten i delar: låt bilderna överlappa några rader.');
    }
    if (!identical(checked, lines)) {
      lines
        ..clear()
        ..addAll(checked);
    }
    final cash = ZCash.read(rows, norm, total.value);
    if (cash.difference != null) notes.add(cash.difference!);
    var zNumber = _zNumber(rows, norm);
    final learned = ZReportParser.zFromHistory(zNumber.value, zHistory);
    if (learned != null) {
      notes.add('Z-numret lästes som ${zNumber.value}. Dina tidigare rapporter börjar med ${learned.split('-').first}, '
          'så det föreslås som $learned. Kontrollera.');
      zNumber = Extracted(learned, Confidence.medium, source: zNumber.source);
    } else if (RegExp(r'^2[\dlI]-').hasMatch(zNumber.value ?? '')) {
      notes.add('Z-numret lästes som ${zNumber.value}. Textläsningen kan läsa Z som 2, kontrollera mot pappret.');
    }
    return ZReportDraft(
      date: date,
      otherDates: unique.where((d) => d != date.value).toList(),
      zNumber: zNumber,
      total: total,
      lines: lines,
      sectionFound: start >= 0,
      notes: notes,
      unlabelled: unlabelled,
      cash: cash,
    );
  }
}
