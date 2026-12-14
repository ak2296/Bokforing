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
    // An amount read in the sales section is on the paper too, even when the phone lost
    // a figure of it elsewhere (799.0).
    for (final l in d.lines) {
      if (l.amount > Money.zero) printed.putIfAbsent(l.amount.ore, () => 1);
    }
    final total = d.total.value;
    // Rows without a name add up too, but the account list can name them.
    final good = total != null && ZReportParser._adds(d, d) && d.lines.isNotEmpty && ZReportParser._doubts(d) < 2;
    var out = d;
    final paid = _paidTargets(d, rows);
    // Sales receipts before returns add up too, but what was paid, after returns, is the
    // day, when the account list makes it up too and the return is printed.
    final returned = good ? _afterReturns(rows, paid, total, {...printed.keys}) : null;
    if (!good || returned != null) {
      // A total printed at least twice (Periodens försäljning, Varor, Försäljningskvitton).
      // Never the sales without moms ("Periodens försäljning exkl moms", the moms table's
      // net sum), even when misread ("txAl Moms").
      final withoutMoms = {
        for (final r in rows)
          if ((RegExp(r'm[ou]ms', caseSensitive: false).hasMatch(r.text) && !RegExp('inkl', caseSensitive: false).hasMatch(r.text)) ||
              RegExp(r'^\W*ne[lt1i]{1,2}[oe0u]', caseSensitive: false).hasMatch(r.text))
            for (final a in TextPatterns.amounts(r.text)) a.value
      };
      final targets = <Money>[
        ...(returned == null ? paid : [returned]).where((p) => total == null || d.total.confidence != Confidence.high || returned != null),
        ?total,
        for (final e in (printed.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.key.compareTo(a.key))))
          if (Money(e.key) != total && returned == null && !withoutMoms.contains(Money(e.key))) Money(e.key),
      ];
      // Moms rows whose sales row was lost come in only when the rows alone do not solve.
      search:
      for (final entries in [_accountEntries(rows), _accountEntries(rows, orphans: true)]) {
        if (entries.length < 2) continue;
        for (final t in targets) {
          final amounts = _solveAccounts(entries, t, {for (final k in printed.keys) k});
          if (amounts == null) continue;
          out = ZReportDraft(
            date: d.date,
            otherDates: d.otherDates,
            zNumber: d.zNumber,
            total: total == t ? d.total : Extracted(t, Confidence.medium, note: 'Summan av raderna i bokföringsunderlaget, som också är kort plus kontant eller står på rapporten.'),
            lines: [for (var i = 0; i < entries.length; i++) _accountLine(entries[i], amounts[i], d.lines)],
            sectionFound: true,
            notes: [
              ...d.notes.where((n) => !n.startsWith('Ingen avdelning') && !n.startsWith('Dagsförsäljningen hittades inte')),
              'Raderna är räknade från bokföringsunderlaget (netto och moms per kategori) och stämmer med dagens försäljning. Kontrollera mot pappret.',
            ],
            cash: d.cash,
            unlabelled: 0,
          );
          break search;
        }
      }
    }
    // No account list: a return row ("Returkvitton (1) -278,00") that is the difference
    // between the receipts and what was paid gives the day. The rows are before returns,
    // and the paper does not say which row the return belongs to.
    final t = out.total.value;
    if (t != null && identical(out, d)) {
      final returns = {
        for (final r in rows)
          // Also "Relurkvilton", "Retkvillon".
          if (TextPatterns.similarity(ZReportParser._fold(r.text.toLowerCase()).split(RegExp('[^a-z]')).first, 'returkvitton') >= 0.6)
            for (final a in TextPatterns.amounts(r.text))
              if (a.hasDecimals) a.value.abs()
      };
      final p = paid.where((p) => p < t && returns.contains(t - p)).toList();
      if (p.length == 1) {
        out = ZReportDraft(
          date: out.date,
          otherDates: out.otherDates,
          zNumber: out.zNumber,
          total: Extracted(p.single, Confidence.medium, note: 'Dagens försäljning efter returen ${(t - p.single).format()}. Kontrollera.'),
          lines: out.lines,
          sectionFound: out.sectionFound,
          notes: [...out.notes, 'Rapporten har en retur på ${(t - p.single).format()}. Dra av den på den rad den gäller.'],
          cash: out.cash,
          unlabelled: out.unlabelled,
        );
      }
    }
    if (!out.total.hasValue && paid.isNotEmpty && printed.containsKey(paid.first.ore)) {
      out = ZReportDraft(
        date: out.date,
        otherDates: out.otherDates,
        zNumber: out.zNumber,
        total: Extracted(paid.first, Confidence.medium, note: 'Kort plus kontant, som också står på rapporten. Kontrollera.'),
        lines: out.lines,
        sectionFound: out.sectionFound,
        notes: out.notes.where((n) => !n.startsWith('Dagsförsäljningen hittades inte')).toList(),
        cash: out.cash,
        unlabelled: out.unlabelled,
      );
    }
    return ZReportParser._cashAgainstTotal(out, printed, rows);
  }

  /// What card and cash make together, from the misread rows of Betalmetoder ("Korl (52)
  /// 4 558.00") and the settlement accounts 129998/129999, and the misread row "Periodens
  /// försäljning". Only tried as totals: the account list must make them up.
  List<Money> _paidTargets(ZReportDraft d, List<TextRow> rows) {
    double like(String word, String target) => TextPatterns.similarity(ZReportParser._fold(word.toLowerCase()).replaceAll(RegExp('[^a-z]'), ''), target);
    final cards = <Money>{?d.cash.card.value}, cash = <Money>{?d.cash.cash.value};
    final out = <Money>[];
    for (final r in rows) {
      // "6   345,00": wide spaces inside the amount.
      final text = r.text.replaceAllMapped(RegExp(r'(?<![\d,.])(\d{1,3})\s+(\d{3}[,.]\d\d)(?!\d)'), (m) => '${m[1]} ${m[2]}');
      final amounts = TextPatterns.amounts(text).where((a) => a.hasDecimals && a.value > Money.zero).toList();
      if (amounts.isEmpty) continue;
      final value = amounts.last.value;
      final name = text.substring(0, amounts.last.start).trim();
      final letters = ZReportParser._fold(name.toLowerCase()).replaceAll(RegExp('[^a-z]'), '');
      // "7 C67.00" is not 67,00.
      final cut = RegExp(r'\d\s*[^\d\s,.]$').hasMatch(name);
      if (!cut && like(name, 'periodensforsaljning') >= 0.6 && letters.length <= 23) out.add(value);
      final method = RegExp(r'^\s*([^\s(\d]{3,})\s*[({]').firstMatch(name)?[1];
      final account = RegExp(r'^\W{0,2}12999\d\.?\s').hasMatch(name) ? name.split(RegExp(r'\s+')) : null;
      final word = method ?? (account != null && account.length >= 3 ? account.skip(2).join() : null);
      if (word == null) continue;
      final k = like(word, 'kort'), c = math.max(like(word, 'kontanter'), like(word, 'kontant'));
      if (math.max(k, c) < 0.5 || (k - c).abs() < 0.1) continue;
      (k > c ? cards : cash).add(value);
    }
    for (final k in cards) {
      for (final c in cash) {
        out.add(k + c);
      }
    }
    // A sum found twice (Betalmetoder and the period's sales) comes first.
    final count = <Money, int>{};
    for (final m in out) {
      count[m] = (count[m] ?? 0) + 1;
    }
    return count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
  }

  /// What was paid when it is below [total] by an amount the paper prints (the return) and
  /// the account list, which is after returns, makes it up. Null otherwise.
  Money? _afterReturns(List<TextRow> rows, List<Money> paid, Money total, Set<int> printed) {
    final entries = _accountEntries(rows);
    if (entries.length < 2) return null;
    final fits = [
      for (final p in paid)
        if (total - p >= Money.ignoredDifference && printed.contains((total - p).ore) && _solveAccounts(entries, p, printed) != null) p
    ];
    return fits.length == 1 ? fits.single : null;
  }

  /// The account rows as (name, net, moms): sales accounts 15xxxx paired with moms accounts
  /// 17xxxx by their last two digits, or by name when the digits were misread.
  List<({String name, String vatName, Money? net, Money? vat, VatRate? rate})> _accountEntries(List<TextRow> rows, {bool orphans = false}) {
    const digit = {'O': '0', 'o': '0', 'C': '0', 'c': '0', 'G': '0', 'D': '0', 'e': '0', 'E': '0', 'I': '1', 'l': '1', 'J': '1', '|': '1'};
    final sales = <({String key, String name, Money value})>[];
    final vats = <({String key, String name, Money value})>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final m = RegExp(r'^\W{0,2}([0-9IlJ|][0-9OoCcDGeEIlJ|]{5})\.?\s+(.*)$').firstMatch(r.text.trim());
      String number, rest, kind;
      if (m != null) {
        number = m[1]!.split('').map((c) => digit[c] ?? c).join();
        rest = m[2]!;
        // "160004 Fösäljning": a 5 read as a 6.
        kind = number.startsWith('16') && ZReportParser._accountName(rest) != rest.trim() ? '15' : number.substring(0, 2);
      } else {
        // The left edge cut off in the photo: "b0005 Forsljning bpr11", "u08 Mu:s Totuk".
        // The word after the number says sales or moms; the last two figures pair them.
        final cut = RegExp(r'^\W{0,2}([0-9A-Za-z]{3,5})\s+(.*)$').firstMatch(r.text.trim());
        if (cut == null || !RegExp(r'\d').hasMatch(cut[1]!)) continue;
        rest = cut[2]!;
        final first = ZReportParser._fold(rest.split(RegExp(r'\s+')).first.toLowerCase()).replaceAll(RegExp('[^a-z]'), '');
        final isVat = first.length >= 3 && TextPatterns.similarity(first, 'moms') >= 0.5;
        final words = rest.trim().split(RegExp(r'\s+')).length;
        if (!isVat && ZReportParser._accountName(rest).split(' ').length >= words) continue;
        final tail = cut[1]!.substring(cut[1]!.length - 2).split('').map((c) => digit[c] ?? c).join();
        number = '0000${RegExp(r'^\d\d$').hasMatch(tail) ? tail : 'x$i'}';
        kind = isVat ? '17' : '15';
      }
      if (kind != '15' && kind != '17') continue;
      // "-i 107,53" (an i for the 1) and "-1   506,26" (wide spaces in the amount, only after
      // the minus: "Vara 2   150,00" is a name and an amount).
      rest = rest
          .replaceFirst(RegExp(r'(?<=[\s-])[il|](?=\s+\d{3}[,.]\d\d(?!\d))'), '1')
          .replaceAllMapped(RegExp(r'(?<=-\s*)(\d{1,3})\s{2,}(\d{3}[,.]\d\d)(?!\d)'), (m) => '${m[1]} ${m[2]}')
          // "345 29": the decimal comma read as a space at the end of the row.
          .replaceAllMapped(RegExp(r'(?<![\d,.])(\d{1,3}(?: \d{3})*) (\d{2})\s*$'), (m) => '${m[1]},${m[2]}');
      // The amount on the line below its account.
      if (!TextPatterns.amounts(rest).any((a) => a.hasDecimals) && i + 1 < rows.length &&
          // Also "J02,40", with a misread first figure: the moms row then gives the amount.
          ZReportParser._amountOnly(rows[i + 1].text.replaceFirst(RegExp(r'^\s*-?\s*[A-Za-z](?=\d)'), ''))) {
        rest = '$rest   ${rows[i + 1].text}';
      }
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
      // Only when the sales row has a moms row of its own is its name taken to be the moms
      // row's. Without one, that moms amount landed a line down and the name read is right.
      final ownRow = vats.any((x) => x.key == s.key);
      sales[j] = (key: v.key, name: ownRow ? v.name : s.name, value: s.value);
    }
    final usedVat = <int>{};
    final out =<({String name, String vatName, Money? net, Money? vat, VatRate? rate})>[];
    for (final sl in sales) {
      var i = [for (var k = 0; k < vats.length; k++) if (!usedVat.contains(k) && vats[k].key == sl.key) k].firstOrNull;
      var net = sl.value;
      if (i == null) {
        // "150000 Försäljning Ciuu" with "170006 Moms Ciue": the digits were misread.
        double sim(String a, String b) => TextPatterns.similarity(ZReportParser._fold(a.toLowerCase()), ZReportParser._fold(b.toLowerCase()));
        final open = [for (var k = 0; k < vats.length; k++) if (!usedVat.contains(k) && !sales.any((x) => x.key == vats[k].key)) k];
        open.sort((a, b) => sim(vats[b].name, sl.name).compareTo(sim(vats[a].name, sl.name)));
        if (open.isNotEmpty && sim(vats[open.first].name, sl.name) >= 0.5) {
          i = open.first;
        } else {
          // "150000 Försäljning Ciuu 141 1.00" with "170006 Moms Cider 35,40": the amount
          // misread too, but the row prints the kronor of the net the moms gives (141,60).
          final printed = {for (final m in RegExp(r'(?<![\d,.])\d{2,}(?![\d,.])').allMatches(sl.name)) m[0]!};
          final fit = [
            for (final k in open)
              for (final r in const [VatRate.twentyFive, VatRate.twelve, VatRate.six])
                if (printed.contains('${(vats[k].value.ore * 10000 / r.basisPoints).round() ~/ 100}')) (k, Money((vats[k].value.ore * 10000 / r.basisPoints).round())),
          ];
          if (fit.length == 1) (i, net) = fit.single;
        }
      }
      if (i != null) usedVat.add(i);
      final vatName = i == null ? '' : vats[i].name;
      final m = _accountMatch(sl.name, vatName);
      final rate = m.categoryId == null ? null : categories.firstWhere((c) => c.id == m.categoryId).vat;
      out.add((name: sl.name, vatName: vatName, net: net, vat: i == null ? null : vats[i].value, rate: rate));
    }
    if (orphans) {
      for (var k = 0; k < vats.length; k++) {
        if (usedVat.contains(k)) continue;
        final m = _accountMatch(vats[k].name, '');
        final rate = m.categoryId == null ? null : categories.firstWhere((c) => c.id == m.categoryId).vat;
        out.add((name: vats[k].name, vatName: vats[k].name, net: null, vat: vats[k].value, rate: rate));
      }
    }
    return out;
  }

  /// A category for a garbled account name ("forbljin0g Ol"): the whole name, then its last
  /// words, then the moms row's name the same way.
  ({int? categoryId, int? suggested, MatchKind match, String? warning}) _accountMatch(String name, String vatName) {
    ({int? categoryId, int? suggested, MatchKind match, String? warning})? firstSuggestion;
    for (final source in [name, vatName]) {
      // A single letter is a stray from the amount ("Tobuk G" from "G39,20"), not a word.
      final words = source.trim().split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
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
    final agrees = <bool>[];
    for (final e in entries) {
      // The rate from the name first; a misread name can give the wrong category.
      final rates = [?e.rate, for (final r in all) if (r != e.rate) r];
      final net = e.net, vat = e.vat;
      final guesses = <Money>[];
      agrees.add(net != null && vat != null && all.any((r) => (VatCalculator.vatFromNet(net, r).ore - vat.ore).abs() <= 5));
      if (agrees.last) {
        guesses.add(net! + vat!);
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
    // One entry takes what is left; never one whose net and moms agree, which is read right.
    for (var i = 0; i < entries.length; i++) {
      if (agrees[i]) continue;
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
    var m = _accountMatch(e.name, e.vatName);
    if (m.categoryId == null) {
      // "Totuk", "sp1l": among the categories at the moms the figures give, the one the
      // name is clearly closest to.
      final vat = e.vat, net = e.net;
      final rates = {
        ?e.rate,
        if (vat != null)
          for (final r in const [VatRate.twentyFive, VatRate.twelve, VatRate.six])
            if ((vat.ore + vat.ore * 10000 / r.basisPoints - amount.ore).abs() <= 200) r,
        // No moms row: the rate at which the net gives the amount.
        if (vat == null && net != null)
          for (final r in const [VatRate.twentyFive, VatRate.twelve, VatRate.six])
            if (((net + VatCalculator.vatFromNet(net, r)).ore - amount.ore).abs() <= 200) r,
      };
      String letters(String s) => ZReportParser._fold(s.toLowerCase().replaceAll('1', 'i')).replaceAll(RegExp('[^a-z]'), '');
      final scored = [
        for (final c in categories)
          if (c.active && c.id != null && rates.contains(c.vat))
            // The whole name or one of its words ("Iorsul jlg Mut").
            (c, [e.name, e.vatName, ...'${e.name} ${e.vatName}'.split(RegExp(r'\s+')).where((w) => letters(w).length >= 3)]
                .map((n) => TextPatterns.similarity(letters(n), letters(c.name)))
                .reduce(math.max)),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      if (rates.length == 1 && scored.isNotEmpty && scored.first.$2 >= 0.5 && (scored.length == 1 || scored.first.$2 - scored[1].$2 >= 0.15)) {
        m = (categoryId: scored.first.$1.id, suggested: null, match: MatchKind.possible, warning: null);
      }
    }
    // The account's own name first: a sales section read a line off pairs names wrongly.
    final same = read.where((l) => l.amount == amount && l.categoryId != null).firstOrNull;
    if (m.categoryId == null && same != null) {
      return ZLine(label: same.label, amount: amount, printedRate: same.printedRate, categoryId: same.categoryId, match: same.match, warning: warning);
    }
    // An account name is read badly ("Dychu", "o"): a row with a category is shown by
    // the category's name. Not when the owner's saved rule chose the category: the paper's
    // word stays, so a wrong rule can be seen.
    final cat = categories.where((c) => c.id != null && c.id == m.categoryId).firstOrNull;
    return ZLine(
      label: e.name.isNotEmpty && (cat == null || m.match == MatchKind.remembered) ? e.name : cat?.name ?? ZLine.unnamed,
      amount: amount,
      categoryId: m.categoryId,
      suggestedCategoryId: m.categoryId == null ? m.suggested : null,
      match: m.categoryId != null ? m.match : (m.suggested != null ? MatchKind.possible : MatchKind.none),
      warning: warning,
    );
  }
}
