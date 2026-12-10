part of '../z_report_parser.dart';

extension _NameSet on ZReportParser {
  /// Names read badly ("Mul", "Ioak") are compared together with the names the owner's
  /// categories and rules ("Fält på Z-rapport") know: each known name is used once, so two
  /// paper names may count as one category through two rules. The choice that fits all the names best is taken. A
  /// name counts by itself when one of these shows it, in this order, and else it is
  /// suggested and the owner confirms:
  /// 1. the moms table (per rate, on almost every report) fits the choice to the öre;
  /// 2. the name is the category's, letter by letter, once look-alike letters count as one;
  /// 3. the account list, which not every till prints, gives the row's moms.
  /// A rate the account list proves for a row always rules out other rates.
  ZReportDraft _byCategories(ZReportDraft d, List<TextRow> rows, List<ZLine> read) {
    final taken = {for (final l in d.lines) ?l.categoryId};
    // The names a paper row can have: a free category's own name, and each rule's name
    // that no row on this report already has.
    final have = {for (final l in d.lines) if (l.categoryId != null) ZReportParser.normalizeLabel(l.label)};
    final slots = <({String name, Category cat})>[
      for (final c in categories)
        if (c.active && c.id != null && !taken.contains(c.id)) (name: c.name, cat: c),
      for (final e in aliases.entries)
        for (final c in categories)
          if (c.active && c.id == e.value && !have.contains(ZReportParser.normalizeLabel(e.key)) &&
              ZReportParser.normalizeLabel(e.key) != ZReportParser.normalizeLabel(c.name))
            (name: e.key, cat: c),
    ];
    final free = [for (final s in slots) s.cat];
    bool open(ZLine l) =>
        l.categoryId == null && l.match != MatchKind.ignored && l.amount > Money.zero && (l.warning == null || !l.warning!.startsWith('Rapporten visar'));
    final todo = [for (var i = 0; i < d.lines.length; i++) if (open(d.lines[i])) i];
    if (todo.isEmpty || free.isEmpty || todo.length > 10 || free.length > 24) return d;

    final entries = _accountEntries(rows);
    const all = [VatRate.twentyFive, VatRate.twelve, VatRate.six];
    final names = <int, List<String>>{};
    final rates = <int, VatRate>{};
    for (final i in todo) {
      final l = d.lines[i];
      names[i] = [if (l.label != ZLine.unnamed) l.label];
      // The same amount under "per varugrupp" names the row once more.
      names[i]!.addAll([for (final r in read) if (r.amount == l.amount && r.label != l.label && r.label != ZLine.unnamed) r.label]);
      bool near(Money? x, Money y) => x != null && (x - y).abs().ore <= 5;
      final fit = [
        for (final e in entries)
          for (final r in all)
            if (near(e.net, l.amount - VatCalculator.vatFromGross(l.amount, r)) || near(e.vat, VatCalculator.vatFromGross(l.amount, r))) (e, r)
      ];
      if (fit.length == 1) {
        final (e, r) = fit.single;
        rates[i] = r;
        names[i]!.addAll([if (e.name.isNotEmpty) e.name, if (e.vatName.isNotEmpty) e.vatName]);
      }
      if (l.printedRate != null) rates[i] ??= l.printedRate!;
    }

    double score(int i, ({String name, Category cat}) slot) {
      final c = slot.cat;
      if (rates[i] != null && rates[i] != c.vat) return -1;
      var best = 0.0;
      for (final n in names[i]!) {
        // Two letters fit too much, unless the moms says which rate.
        if (rates[i] == null && _letters(n).length < 3) continue;
        final s = 0.5 * TextPatterns.similarity(_letters(n), _letters(slot.name)) + 0.5 * TextPatterns.similarity(_shape(n), _shape(slot.name));
        if (s > best) best = s;
      }
      return best;
    }

    // Every choice, best first by the sum of scores: for the best total with [ban] (a row
    // and its category) not allowed.
    final table = [for (final i in todo) [for (final s in slots) score(i, s)]];
    ({double sum, List<int> pick}) solve([(int, int)? ban]) {
      final memo = <(int, int), ({double sum, List<int> pick})>{};
      ({double sum, List<int> pick}) go(int k, int used) {
        if (k == todo.length) return (sum: 0.0, pick: const []);
        final key = (k, used);
        final known = memo[key];
        if (known != null) return known;
        final skip = go(k + 1, used);
        var best = (sum: skip.sum, pick: [-1, ...skip.pick]);
        for (var c = 0; c < free.length; c++) {
          final s = table[k][c];
          // Without the moms the name alone must be near.
          if (s < (rates[todo[k]] == null ? 0.5 : 0.4) || used & (1 << c) != 0 || ban == (k, c)) continue;
          final rest = go(k + 1, used | (1 << c));
          if (rest.sum + s > best.sum + 1e-9) best = (sum: rest.sum + s, pick: [c, ...rest.pick]);
        }
        return memo[key] = best;
      }

      return go(0, 0);
    }

    // 1. The moms table: the sums per rate of a whole choice are printed, as moms or as net.
    final byTable = _momsChoices(d, rows, todo, free, table);
    final fromTable = byTable.isNotEmpty;
    final best = fromTable ? byTable.first : solve();
    final lines = [...d.lines];
    for (var k = 0; k < todo.length; k++) {
      final c = best.pick[k];
      final i = todo[k];
      final l = lines[i];
      if (c < 0) {
        // Another row fits that category better, or its moms is another.
        final s = l.suggestedCategoryId;
        final other = s != null && best.pick.any((p) => p >= 0 && free[p].id == s);
        final wrongRate = s != null && rates[i] != null && categories.any((x) => x.id == s && x.vat != rates[i]);
        if (other || wrongRate) {
          lines[i] = ZLine(label: l.label, amount: l.amount, printedRate: l.printedRate, match: MatchKind.none, warning: l.warning);
        }
        continue;
      }
      final cat = free[c];
      final rival = fromTable ? byTable.where((x) => x.pick[k] != c).firstOrNull?.sum : solve((k, c)).sum;
      final gap = best.sum - (rival ?? 0);
      // Two choices equally good: a coin toss is no suggestion.
      if (gap < 0.05) continue;
      final adds = ZReportParser._adds(d, d);
      final tableProves = fromTable && table[k][c] >= 0.5 && gap >= 0.2;
      // 2. "Tubuk": the same letters as Tobak, and as no other category.
      final shape = [for (final n in names[i]!) _shape(n)];
      final sameShape = {for (final s in slots) if (shape.contains(_shape(s.name))) s.cat.id};
      final nameProves = _shape(slots[c].name).length >= 3 && sameShape.length == 1 && sameShape.single == cat.id;
      // 3. The account list.
      final listProves = rates[i] != null && entries.isNotEmpty && table[k][c] >= 0.6 && gap >= 0.2;
      final sure = adds && (tableProves || nameProves || listProves);
      lines[i] = ZLine(
        // Proven: shown by the name it has on the report, not by how badly it was read.
        label: sure ? slots[c].name : l.label,
        amount: l.amount,
        printedRate: l.printedRate,
        categoryId: sure ? cat.id : null,
        suggestedCategoryId: sure ? null : cat.id,
        match: MatchKind.possible,
        warning: (l.warning?.startsWith(ZReportParser.missingRow) ?? false)
            ? l.warning
            : sure
            ? 'Namnet lästes otydligt. Av dina kategorier passar ${cat.name} bäst${tableProves || listProves ? ', och momsen på rapporten stämmer' : ''}. Kontrollera.'
            : slots[c].name == cat.name
                ? 'Liknar "${cat.name}". Kontrollera mot pappret.'
                : 'Liknar "${slots[c].name}", som räknas som ${cat.name}. Kontrollera mot pappret.',
      );
    }
    // One row and one category left over: that one is suggested.
    final left = [for (var c = 0; c < free.length; c++) if (!best.pick.contains(c)) free[c]];
    final alone = [for (var k = 0; k < todo.length; k++) if (best.pick[k] < 0) todo[k]];
    if (left.length == 1 && alone.length == 1 && (rates[alone.single] ?? left.single.vat) == left.single.vat) {
      final l = lines[alone.single];
      lines[alone.single] = ZLine(
          label: l.label,
          amount: l.amount,
          printedRate: l.printedRate,
          suggestedCategoryId: left.single.id,
          match: MatchKind.possible,
          warning: '${left.single.name} är den enda kategorin som är kvar. Kontrollera mot pappret.');
    }
    return ZReportDraft(
      date: d.date,
      otherDates: d.otherDates,
      zNumber: d.zNumber,
      total: d.total,
      lines: lines,
      sectionFound: d.sectionFound,
      notes: d.notes,
      cash: d.cash,
      unlabelled: d.unlabelled,
    );
  }

  /// The choices (a category for every row, best names first) whose sums per rate are all
  /// printed in the moms table. Empty when the rows do not make the day, when only one rate
  /// is possible (the table then says nothing about the names) or when nothing fits.
  List<({double sum, List<int> pick})> _momsChoices(ZReportDraft d, List<TextRow> rows, List<int> todo, List<Category> free, List<List<double>> table) {
    if (!ZReportParser._adds(d, d) || {for (final c in free) c.vat}.length < 2) return const [];
    // The account list is not the moms table: it has its own check.
    final printed = {
      for (final r in rows)
        if (!RegExp(r'^\W{0,2}[0-9OoCcDGeEIlJ|]{6}\.?\s').hasMatch(r.text))
          for (final a in TextPatterns.amounts(r.text))
            if (a.hasDecimals) a.value.ore
    };
    bool onPaper(int ore) => [for (var x = -2; x <= 2; x++) ore + x].any(printed.contains);
    final base = <VatRate, Money>{};
    for (final l in d.lines) {
      if (l.categoryId == null) continue;
      final vat = categories.where((c) => c.id == l.categoryId).firstOrNull?.vat;
      if (vat != null) base[vat] = (base[vat] ?? Money.zero) + l.amount;
    }
    final out = <({double sum, List<int> pick})>[];
    var steps = 0;
    void go(int k, int used, double score, List<int> pick, Map<VatRate, Money> sums) {
      if (++steps > 200000) return;
      if (k == todo.length) {
        for (final e in sums.entries) {
          if (e.value.isZero || e.key.basisPoints == 0) continue;
          final vat = VatCalculator.vatFromGross(e.value, e.key);
          if (!onPaper(vat.ore) && !onPaper((e.value - vat).ore)) return;
        }
        out.add((sum: score, pick: pick));
        return;
      }
      final l = d.lines[todo[k]];
      for (var c = 0; c < free.length; c++) {
        // A name far from the category is never put there because the sums happen to fit.
        final min = l.label == ZLine.unnamed ? 0.0 : 0.35;
        if (used & (1 << c) != 0 || table[k][c] < min) continue;
        final v = free[c].vat;
        go(k + 1, used | (1 << c), score + table[k][c], [...pick, c], {...sums, v: (sums[v] ?? Money.zero) + l.amount});
      }
    }

    go(0, 0, 0, const [], base);
    // Cut short, the best choice may be missing.
    if (steps > 200000) return const [];
    return out..sort((a, b) => b.sum.compareTo(a.sum));
  }

  static String _letters(String s) => ZReportParser._fold(s.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '');

  /// Letters that look alike on faded print count as one: "Mul" and "Mat", "Drychu" and
  /// "Drycka".
  static String _shape(String s) => ZReportParser._fold(s.toLowerCase().replaceAll(RegExp('[!|]'), 'l'))
      .replaceAll(RegExp('[^a-z]'), '')
      .replaceAll(RegExp('[uo]'), 'a')
      .replaceAll(RegExp('[itjf]'), 'l')
      .replaceAll('h', 'k');
}
