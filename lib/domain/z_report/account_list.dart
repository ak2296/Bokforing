part of '../z_report_parser.dart';

extension _AccountList on ZReportParser {
  /// When the rows as read do not make up the day, the "Bokföringsunderlag" can: it lists
  /// net and moms per category ("150007 Försäljning vin -213,60", "170007 Moms vin -53,40").
  /// Each category's amount is worked out from them, a misread figure put right from its
  /// partner or from an amount printed elsewhere on the paper, and the result is used only
  /// when the rows then add up to a total printed on the paper. A thermal paper read badly
  /// in its sales section is then still right. Card and cash are checked against the same
  /// total.
  ZReportDraft _fromAccounts(ZReportDraft d, List<TextRow> rows) {
    // Amounts with öre on the paper, and how many rows print each. "11 524 00" (the comma
    // lost) counts too.
    final printed = <int, int>{};
    final money = RegExp(r'(?<![\d,.])(\d{1,3}(?:[ .]\d{3})*)\s?[,. ]\s?(\d{2})(?![\d,.])');
    for (final r in rows) {
      final seen = <int>{};
      for (final a in TextPatterns.amounts(r.text)) {
        if (a.hasDecimals && a.value > Money.zero) seen.add(a.value.ore);
      }
      for (final m in money.allMatches(r.text)) {
        seen.add(int.parse(m[1]!.replaceAll(RegExp(r'[ .]'), '')) * 100 + int.parse(m[2]!));
      }
      for (final v in seen) {
        if (v > 0) printed[v] = (printed[v] ?? 0) + 1;
      }
    }
    final total = d.total.value;
    final good = total != null && ZReportParser._adds(d, d) && d.lines.isNotEmpty;
    var out = d;
    if (!good) {
      // A total printed at least twice (Periodens försäljning, Varor, Försäljningskvitton).
      final targets = <Money>[
        ?total,
        for (final e in (printed.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.key.compareTo(a.key))))
          if (Money(e.key) != total) Money(e.key),
      ];
      final entries = _accountEntries(rows);
      if (entries.length >= 2) {
        for (final t in targets) {
          final amounts = _solveAccounts(entries, t, {for (final k in printed.keys) k});
          if (amounts == null) continue;
          out = ZReportDraft(
            date: d.date,
            otherDates: d.otherDates,
            zNumber: d.zNumber,
            total: total == t ? d.total : Extracted(t, Confidence.medium, note: 'Summan av raderna i bokföringsunderlaget, som också står på rapporten.'),
            lines: [for (var i = 0; i < entries.length; i++) _accountLine(entries[i], amounts[i], d.lines)],
            sectionFound: true,
            notes: [
              ...d.notes.where((n) => !n.startsWith('Ingen avdelning')),
              'Raderna är räknade från bokföringsunderlaget (netto och moms per kategori) och stämmer med dagens försäljning. Kontrollera mot pappret.',
            ],
            cash: d.cash,
            unlabelled: 0,
          );
          break;
        }
      }
    }
    return ZReportParser._cashAgainstTotal(out, printed, rows);
  }

  /// The account rows as (name, net, moms): sales accounts 15xxxx paired with moms accounts
  /// 17xxxx by their last two digits, or by name when the digits were misread.
  List<({String name, String vatName, Money? net, Money? vat, VatRate? rate})> _accountEntries(List<TextRow> rows) {
    const digit = {'O': '0', 'o': '0', 'C': '0', 'c': '0', 'D': '0', 'e': '0', 'E': '0', 'I': '1', 'l': '1', 'J': '1', '|': '1'};
    final sales = <({String key, String name, Money value})>[];
    final vats = <({String key, String name, Money value})>[];
    for (final r in rows) {
      final m = RegExp(r'^\W{0,2}([0-9IlJ|][0-9OoCcDeEIlJ|]{5})\.?\s+(.*)$').firstMatch(r.text.trim());
      if (m == null) continue;
      final number = m[1]!.split('').map((c) => digit[c] ?? c).join();
      final kind = number.substring(0, 2);
      if (kind != '15' && kind != '17') continue;
      final rest = m[2]!;
      final amounts = TextPatterns.amounts(rest).where((a) => a.hasDecimals).toList();
      if (amounts.isEmpty) continue;
      final name = ZReportParser._accountName(rest.substring(0, amounts.last.start).replaceFirst(RegExp(r'[!|]\s*$'), ''));
      final e = (key: number.substring(4), name: kind == '17' ? ZReportParser._vatAccountName(name) : name, value: amounts.last.value.abs());
      (kind == '15' ? sales : vats).add(e);
    }
    // A sales row read beside the amount of the row above ("150002 Mat 107,16" where 107,16
    // is Drycka's, because Drycka's own row lost its amount): the amount belongs to the moms
    // row it fits at a rate. Moved there when its own moms row does not fit, exactly one
    // other does, and no other sales row already fits that one.
    bool fitsRate(Money net, Money vat) =>
        const [VatRate.twentyFive, VatRate.twelve, VatRate.six].any((r) => (VatCalculator.vatFromNet(net, r).ore - vat.ore).abs() <= 5);
    bool fitsOwn(({String key, String name, Money value}) s) => vats.any((v) => v.key == s.key && fitsRate(s.value, v.value));
    for (var j = 0; j < sales.length; j++) {
      final s = sales[j];
      if (fitsOwn(s)) continue;
      final other = vats.where((v) => v.key != s.key && fitsRate(s.value, v.value)).toList();
      if (other.length != 1) continue;
      final v = other.single;
      if (sales.any((x) => x.key == v.key && fitsOwn(x))) continue;
      sales[j] = (key: v.key, name: v.name, value: s.value);
    }
    final usedVat = <int>{};
    final out =<({String name, String vatName, Money? net, Money? vat, VatRate? rate})>[];
    for (final sl in sales) {
      var i = [for (var k = 0; k < vats.length; k++) if (!usedVat.contains(k) && vats[k].key == sl.key) k].firstOrNull;
      if (i == null) {
        // "150000 Försäljning Ciuu" with "170006 Moms Ciue": the digits were misread.
        double sim(String a, String b) => TextPatterns.similarity(ZReportParser._fold(a.toLowerCase()), ZReportParser._fold(b.toLowerCase()));
        final open = [for (var k = 0; k < vats.length; k++) if (!usedVat.contains(k) && !sales.any((x) => x.key == vats[k].key)) k];
        open.sort((a, b) => sim(vats[b].name, sl.name).compareTo(sim(vats[a].name, sl.name)));
        if (open.isNotEmpty && sim(vats[open.first].name, sl.name) >= 0.5) i = open.first;
      }
      if (i != null) usedVat.add(i);
      final vatName = i == null ? '' : vats[i].name;
      final m = _accountMatch(sl.name, vatName);
      final rate = m.categoryId == null ? null : categories.firstWhere((c) => c.id == m.categoryId).vat;
      out.add((name: sl.name, vatName: vatName, net: sl.value, vat: i == null ? null : vats[i].value, rate: rate));
    }
    return out;
  }

  /// A category for a garbled account name ("forbljin0g Ol"): the whole name, then its last
  /// words, then the moms row's name the same way.
  ({int? categoryId, int? suggested, MatchKind match, String? warning}) _accountMatch(String name, String vatName) {
    ({int? categoryId, int? suggested, MatchKind match, String? warning})? firstSuggestion;
    for (final source in [name, vatName]) {
      final words = source.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      for (final t in [source.replaceAll(' ', ''), for (var k = words.length - 1; k >= 0 && k >= words.length - 2; k--) words.sublist(k).join(' ')]) {
        if (t.isEmpty) continue;
        // "Ol" for "Öl": the same letters without the dots.
        final plain = ZReportParser._fold(t.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '');
        final same = categories.where((c) => c.active && c.id != null && ZReportParser._fold(c.name.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '') == plain).toList();
        if (plain.length >= 2 && same.length == 1) return (categoryId: same.single.id, suggested: null, match: MatchKind.exact, warning: null);
        // "Tobuk" for "Tobak": one letter off, and no other category as close.
        final close = categories
            .where((c) => c.active && c.id != null && plain.length >= 4 && TextPatterns.similarity(ZReportParser._fold(c.name.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), ''), plain) >= 0.8)
            .toList();
        if (close.length == 1) return (categoryId: close.single.id, suggested: null, match: MatchKind.possible, warning: null);
        final m = _match(t, null);
        if (m.categoryId != null) return m;
        if (m.suggested != null) firstSuggestion ??= m;
      }
    }
    return firstSuggestion ?? _match(name.replaceAll(' ', ''), null);
  }

  /// One amount per account entry so that they make up [total], or null when no such
  /// choice exists or more than one does. Each entry offers net plus moms when they fit a
  /// rate, else what its net or its moms gives at its rate, and an amount printed on the
  /// paper near that. One entry may take what is left, when that is printed on the paper or
  /// near what its figures give.
  List<Money>? _solveAccounts(List<({String name, String vatName, Money? net, Money? vat, VatRate? rate})> entries, Money total, Set<int> printed) {
    const all = [VatRate.twentyFive, VatRate.twelve, VatRate.six];
    Money snap(Money m) {
      final kr = (m.ore / 100).round() * 100;
      return (m.ore - kr).abs() <= 10 ? Money(kr) : m;
    }

    final approx = <List<Money>>[];
    final options = <List<Money>>[];
    for (final e in entries) {
      // The rate from the name first; a misread name can give the wrong category.
      final rates = [?e.rate, for (final r in all) if (r != e.rate) r];
      final net = e.net, vat = e.vat;
      final guesses = <Money>[];
      if (net != null && vat != null && all.any((r) => (VatCalculator.vatFromNet(net, r).ore - vat.ore).abs() <= 5)) {
        guesses.add(net + vat);
      } else {
        for (final r in rates) {
          if (net != null) guesses.add(net + VatCalculator.vatFromNet(net, r));
          if (vat != null) guesses.add(vat + Money((vat.ore * 10000 / r.basisPoints).round()));
        }
      }
      final near = [
        for (final p in printed)
          if (guesses.any((g) => (g.ore - p).abs() <= 150)) Money(p)
      ];
      approx.add(guesses);
      options.add({...guesses.map(snap), ...near}.toList());
    }

    List<List<Money>> combos(List<List<Money>> lists, int limit) {
      var out = <List<Money>>[[]];
      for (final l in lists) {
        out = [for (final c in out) for (final x in l) [...c, x]];
        if (out.length > limit) return const [];
      }
      return out;
    }

    bool fits(Money sum) => (sum - total).abs() <= const Money(2);
    final found = <String, List<Money>>{};
    for (final c in combos(options, 20000)) {
      if (fits(Money.sum(c))) found[c.map((m) => m.ore).join(',')] = c;
    }
    if (found.length == 1) return found.values.single;
    if (found.length > 1) return null;
    // One entry takes what is left.
    for (var i = 0; i < entries.length; i++) {
      final others = [for (var k = 0; k < options.length; k++) if (k != i) options[k]];
      for (final c in combos(others, 20000)) {
        final rest = total - Money.sum(c);
        if (rest <= Money.zero) continue;
        final believable = printed.contains(rest.ore) || approx[i].any((g) => (g - rest).abs() <= const Money(150));
        if (!believable) continue;
        final full = [...c]..insert(i, rest);
        found[full.map((m) => m.ore).join(',')] = full;
      }
    }
    return found.length == 1 ? found.values.single : null;
  }

  /// A row from the account list, named by the account's name, or else by a row read in
  /// the sales section with the same amount.
  ZLine _accountLine(({String name, String vatName, Money? net, Money? vat, VatRate? rate}) e, Money amount, List<ZLine> read) {
    const warning = 'Beloppet kommer från bokföringsunderlaget. Kontrollera mot pappret.';
    final m = _accountMatch(e.name, e.vatName);
    // The account's own name first: a sales section read a line off pairs names wrongly.
    final same = read.where((l) => l.amount == amount && l.categoryId != null).firstOrNull;
    if (m.categoryId == null && same != null) {
      return ZLine(label: same.label, amount: amount, printedRate: same.printedRate, categoryId: same.categoryId, match: same.match, warning: warning);
    }
    return ZLine(
      label: e.name.isEmpty ? ZLine.unnamed : e.name,
      amount: amount,
      categoryId: m.categoryId,
      suggestedCategoryId: m.categoryId == null ? m.suggested : null,
      match: m.categoryId != null ? m.match : (m.suggested != null ? MatchKind.possible : MatchKind.none),
      warning: warning,
    );
  }
}
