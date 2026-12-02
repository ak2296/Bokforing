part of '../z_report_parser.dart';

extension _Matching on ZReportParser {
  /// The one active category not yet on the report whose name is one letter
  /// away from [label] (OCR mixes up letters like n and r). Null when none or
  /// several fit, or the name is shorter than three letters.
  Category? _oneLetterOff(String label, Set<int?> taken) {
    final f = ZReportParser._fold(ZReportParser.normalizeLabel(label));
    if (f.length < 3) return null;
    final close = categories.where((c) {
      if (!c.active || c.id == null || taken.contains(c.id)) return false;
      final g = ZReportParser._fold(ZReportParser.normalizeLabel(c.name));
      if (g.length < 3) return false;
      final longest = f.length > g.length ? f.length : g.length;
      return ((1 - TextPatterns.similarity(f, g)) * longest).round() <= 1;
    }).toList();
    return close.length == 1 ? close.single : null;
  }

  /// A very short name that has only one real letter because OCR read a digit
  /// for the other. It counts as a name only when it matches something of the
  /// owner's once look-alike characters are folded.
  bool _looksLikeShortName(String label) =>
      label.length <= 5 && RegExp(r'[A-Za-zÅÄÖåäö]').hasMatch(label) && _match(label, null).match != MatchKind.none;

  ({int? categoryId, int? suggested, MatchKind match, String? warning}) _match(String label, VatRate? printed) {
    final n = ZReportParser.normalizeLabel(label);
    final active = categories.where((c) => c.active && c.id != null).toList();
    // Rules may be stored in any case ("Öl" or "öl"); compare them the same way.
    final aliases = {for (final e in this.aliases.entries) ZReportParser.normalizeLabel(e.key): e.value};
    final ignored = {for (final l in this.ignored) ZReportParser.normalizeLabel(l)};

    String? rateWarning(Category c) => printed != null && printed != c.vat
        ? 'Rapporten visar ${printed.label} men ${c.name} har ${c.vat.label}.'
        : null;

    // The owner's own rules ("Fält på Z-rapport") come first.
    if (ignored.contains(n)) {
      return (categoryId: null, suggested: null, match: MatchKind.ignored, warning: null);
    }
    final alias = aliases[n];
    if (alias != null && active.any((c) => c.id == alias)) {
      final c = active.firstWhere((c) => c.id == alias);
      final w = rateWarning(c);
      return w == null
          ? (categoryId: alias, suggested: null, match: MatchKind.remembered, warning: null)
          : (categoryId: null, suggested: alias, match: MatchKind.possible, warning: w);
    }
    for (final c in active) {
      if (ZReportParser.normalizeLabel(c.name) == n) {
        final w = rateWarning(c);
        return w == null
            ? (categoryId: c.id, suggested: null, match: MatchKind.exact, warning: null)
            : (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: w);
      }
    }
    // The same name with the dots lost ("avhamtning" for "avhämtning"): a common OCR slip,
    // counted as that name when only one rule or category fits.
    String undotted(String s) => s.replaceAll('ä', 'a').replaceAll('å', 'a').replaceAll('ö', 'o');
    final plain = undotted(n);
    final dotted = {
      for (final e in aliases.entries)
        if (undotted(e.key) == plain && active.any((c) => c.id == e.value)) e.value,
      for (final c in active)
        if (undotted(ZReportParser.normalizeLabel(c.name)) == plain) c.id!,
    };
    if (dotted.length == 1) {
      final c = active.firstWhere((c) => c.id == dotted.first);
      final w = rateWarning(c);
      return w == null
          ? (categoryId: c.id, suggested: null, match: MatchKind.remembered, warning: null)
          : (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: w);
    }
    // The same name read with look-alike characters ("0l" for "öl"): only
    // suggested, the owner confirms.
    final folded = ZReportParser._fold(n);
    {
      for (final e in aliases.entries) {
        final c = active.where((c) => c.id == e.value).firstOrNull;
        if (c != null && ZReportParser._fold(e.key) == folded) {
          return (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: rateWarning(c));
        }
      }
      for (final c in active) {
        if (ZReportParser._fold(ZReportParser.normalizeLabel(c.name)) == folded) {
          return (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: rateWarning(c));
        }
      }
    }
    // A line one letter off the owner's own rule ("avhäntning") counts as that
    // rule, as the owner decided; a line further off is only suggested.
    String? closest;
    var closestScore = 0.0;
    for (final key in aliases.keys) {
      final s = TextPatterns.similarity(n, key);
      if (s > closestScore) {
        closestScore = s;
        closest = key;
      }
    }
    if (closest != null && closestScore >= 0.8) {
      final id = aliases[closest]!;
      final c = active.where((c) => c.id == id).firstOrNull;
      final oneLetterOff = closest.length >= 5 && (1 - closestScore) * closest.length <= 1.01;
      if (c != null && oneLetterOff && rateWarning(c) == null) {
        return (categoryId: id, suggested: null, match: MatchKind.remembered, warning: null);
      }
      if (c != null) {
        return (categoryId: null, suggested: id, match: MatchKind.possible, warning: 'Liknar "$closest" som räknas som ${c.name}.');
      }
    }
    // Possible matches: a category name as a whole word, or close spelling.
    Category? best;
    var bestScore = 0.0;
    for (final c in active) {
      final cn = ZReportParser.normalizeLabel(c.name);
      var score = TextPatterns.similarity(n, cn);
      final words = n.split(' ');
      if (words.contains(cn) || cn.split(' ').every(words.contains)) score = score < 0.75 ? 0.75 : score;
      // "Mat avhaLnL" is Mat avhämtning, not Mat: each word of a longer name is there, whole
      // or with its first three letters.
      final parts = cn.split(' ');
      bool begins(String w, String p) => w.length >= 3 && p.length >= 4 && undotted(p).startsWith(undotted(w).substring(0, 3));
      if (parts.length >= 2 && parts.every((p) => words.any((w) => w == p || begins(w, p)))) score = score < 0.8 ? 0.8 : score;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    if (best != null && bestScore >= 0.75) {
      return (categoryId: null, suggested: best.id, match: MatchKind.possible, warning: rateWarning(best));
    }
    // A cut-off name ("Dryc") or one with junk around it ("XDycka"): only suggested,
    // and only when exactly one category fits, so a short or common name never guesses.
    final names = <String, int>{
      for (final c in active) ZReportParser.normalizeLabel(c.name): c.id!,
      for (final e in aliases.entries)
        if (active.any((c) => c.id == e.value)) e.key: e.value,
    };
    final byPrefix = {
      for (final e in names.entries)
        if (n.length >= 4 && e.key.length > n.length && e.key.startsWith(n)) e.value,
    };
    var ids = byPrefix;
    if (ids.isEmpty && n.length >= 5) {
      var bestDist = 3;
      final near = <int>{};
      for (final e in names.entries) {
        if (e.key.length < 6) continue;
        final longest = n.length > e.key.length ? n.length : e.key.length;
        final dist = ((1 - TextPatterns.similarity(n, e.key)) * longest).round();
        if (dist <= 2 && dist < bestDist) {
          bestDist = dist;
          near
            ..clear()
            ..add(e.value);
        } else if (dist <= 2 && dist == bestDist) {
          near.add(e.value);
        }
      }
      ids = near;
    }
    if (ids.length == 1) {
      final c = active.firstWhere((c) => c.id == ids.single);
      return (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: rateWarning(c));
    }
    return (categoryId: null, suggested: null, match: MatchKind.none, warning: null);
  }
}
