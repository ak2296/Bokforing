import 'dart:math' as math;

import 'dates.dart';
import 'document_parser.dart';
import 'models.dart';
import 'money.dart';
import 'ocr_models.dart';
import 'text_patterns.dart';
import 'vat.dart';

enum MatchKind { exact, remembered, possible, ignored, none }

/// One sales row found on the Z-report and how it relates to the user's
/// categories. Only [exact] and [remembered] matches are assigned
/// automatically; [possible] needs the user's confirmation.
class ZLine {
  /// Label of an amount whose name could not be read on the paper.
  static const unnamed = 'Rad utan namn';

  final String label;
  final Money amount;
  final VatRate? printedRate;
  final int? categoryId;
  final int? suggestedCategoryId;
  final MatchKind match;
  final String? warning;

  const ZLine({
    required this.label,
    required this.amount,
    this.printedRate,
    this.categoryId,
    this.suggestedCategoryId,
    required this.match,
    this.warning,
  });
}

/// What a Z-report says about payments (section "Betalmetoder"): card (with Swish) and
/// cash. Each is [Extracted.none] when the report does not say; when only one is found
/// the other is worked out from the day's sales. The till (växelkassa, given växel)
/// is not read.
class ZCash {
  final Extracted<Money> card;
  final Extracted<Money> cash;

  /// Set when "Avräkningskonto" and "Betalmetoder" differ (returns, cash paid out):
  /// what each said, in Swedish, for the owner.
  final String? difference;
  const ZCash({
    this.card = const Extracted.none(),
    this.cash = const Extracted.none(),
    this.difference,
  });

  bool get isEmpty => !(card.hasValue || cash.hasValue);

  /// The words the reports use, in normalised form (lower case). Learned from the
  /// layouts of several registers, never from a customer's own papers.
  static const cardWords =
      r'kort|kortbetalning(?:ar)?|kortköp|kortförsäljning|bankkort|kontokort|betalkort|debetkort|kreditkort|visa|mastercard|amex|card|cards|credit card|debit card|card payment';
  static const swishWords = r'swish|swishbetalning(?:ar)?';
  static const cashWords =
      r'kontant försäljning|kontanter försäljning|kontant netto|kontanter netto|netto kontant|kontanter|kontant|kontantbetalning(?:ar)?|kontantförsäljning|betalt kontant|cash|cash payment';
  static const methodWords = r'betalmetod(?:er)?|betalsätt|betalningsmetod(?:er)?|betalningssätt|payment methods?';
  // Rows of the till (växelkassa, given växel) must never be taken for cash.
  static const tillWords =
      r'ingående|utgående|växel|given|kassabehållning|kassasaldo|insättning|uttag|utbetalning|kontanter in|kontant in|kontanter ut|kontant ut';

  static RegExp _label(String words) =>
      RegExp('^(?:summa |totalt |total )?(?:$words)(?![a-zåäö])');
  static final _card = _label(cardWords);
  static final _swish = _label(swishWords);
  static final _cash = _label(cashWords);
  static final _method = RegExp('^(?:$methodWords)(?![a-zåäö])');
  static final _till = RegExp('^(?:$tillWords)');

  /// "Avräkningskonto Kort" / "Avräkningskonto Kontanter" (also "Avräknad kort/kontant"):
  /// what is really settled, after returns and cash paid out. Found anywhere on the
  /// paper, also in the "Bokföringsunderlag". In an amount here a letter read for a digit
  /// ("8 U66.00") is put right, because the card and cash must add up to the day's sales.
  static ({Money? card, Money? cash}) settlement(List<TextRow> rows, List<String> norm) {
    Money? card, cash;
    for (var i = 0; i < rows.length; i++) {
      final plain = norm[i].replaceAll(RegExp('[åäàáâ]'), 'a').replaceAll('ö', 'o');
      final word = RegExp(r'av\s?r?a?kn\w*').firstMatch(plain);
      if (word == null) continue;
      // The words after "avräkning..." say which account.
      final after = plain.substring(word.end);
      final isCard = RegExp(r'\bk(?:or?t|[ou]r[t1l])\b').hasMatch(after);
      final isCash = !isCard && RegExp(r'\bk[ou]n?t\w*').hasMatch(after.replaceFirst(RegExp(r'\bkonto\b'), ''));
      if (!isCard && !isCash) continue;
      final text = rows[i].text.replaceAllMapped(
          RegExp(r'(?<=\d[ .,]?)[UuOo](?=[\dUuOo]*[ .,]?\d)'), (_) => '0');
      final amounts = TextPatterns.amounts(text).where((a) => a.hasDecimals).toList();
      if (amounts.isEmpty) continue;
      final value = amounts.last.value.abs();
      if (isCard) {
        card ??= value;
      } else {
        cash ??= value;
      }
    }
    return (card: card, cash: cash);
  }

  /// Reads the figures from the rows of a report. "Avräkningskonto" comes first, since it
  /// counts returns and cash paid out; what it does not say is taken from "Betalmetoder".
  /// [total] is the day's sales: it checks that card and cash add up and fills in
  /// whichever one is missing.
  static ZCash read(List<TextRow> rows, List<String> norm, Money? total) {
    final paid = _methods(rows, norm, total);
    final settled = settlement(rows, norm);
    if (settled.card == null && settled.cash == null) return paid;
    // One settled figure with the day's sales gives the other.
    Money? rest(Money? other) {
      if (total == null || other == null || (total - other).isNegative) return null;
      return total - other;
    }

    final card = settled.card ?? rest(settled.cash);
    final cash = settled.cash ?? rest(settled.card);
    final fits = total != null && card != null && cash != null && (card + cash - total).abs() < Money.ignoredDifference;
    Extracted<Money> value(Money? v, Money? read, Extracted<Money> fallback, String name) {
      if (v == null) return fallback;
      return Extracted(v, fits && read != null ? Confidence.high : Confidence.medium,
          source: 'Avräkningskonto $name',
          note: read == null
              ? 'Räknat: dagens summa minus avräknad ${name == 'kort' ? 'kontant' : 'kort'}'
              : (fits ? null : 'Avräknad kort och kontant stämmer inte med dagens summa'));
    }

    // A figure worked out from the others still counts when the paper prints it ("203,00"
    // whose name could not be read).
    bool onPaper(Extracted<Money> e) =>
        e.note == null || rows.any((r) => TextPatterns.amounts(r.text).any((a) => a.value == e.value));
    final differs = <String>[
      if (cash != null && paid.cash.hasValue && onPaper(paid.cash) && (paid.cash.value! - cash).abs() >= Money.ignoredDifference)
        'kontant ${paid.cash.value!.format()} enligt betalmetoder, ${cash.format()} avräknat '
            '(skillnad ${(paid.cash.value! - cash).abs().format()}, till exempel utbetalning eller retur)',
      if (card != null && paid.card.hasValue && onPaper(paid.card) && (paid.card.value! - card).abs() >= Money.ignoredDifference)
        'kort ${paid.card.value!.format()} enligt betalmetoder, ${card.format()} avräknat',
    ];
    return ZCash(
      card: value(card, settled.card, paid.card, 'kort'),
      cash: value(cash, settled.cash, paid.cash, 'kontant'),
      difference: differs.isEmpty ? null : 'Avräknade belopp används: ${differs.join('; ')}.',
    );
  }

  /// The figures under "Betalmetoder" (or the first rows that name card and cash).
  static ZCash _methods(List<TextRow> rows, List<String> norm, Money? total) {
    // Prefer the "Betalmetoder" section; the cash section above it has other rows.
    var start = norm.indexWhere(_method.hasMatch);
    if (start < 0) start = 0;
    Extracted<Money> find(RegExp label) {
      for (var i = start; i < rows.length; i++) {
        if (!label.hasMatch(norm[i]) || _till.hasMatch(norm[i])) continue;
        final here = TextPatterns.amounts(rows[i].text).where((a) => a.hasDecimals).toList();
        if (here.isNotEmpty) return Extracted(here.last.value, Confidence.high, source: rows[i].text);
        if (i + 1 < rows.length) {
          final next = TextPatterns.amounts(rows[i + 1].text).where((a) => a.hasDecimals).toList();
          if (next.length == 1 && !RegExp(r'[a-zåäö]{3,}').hasMatch(norm[i + 1])) {
            return Extracted(next.single.value, Confidence.medium, source: '${rows[i].text} / ${rows[i + 1].text}');
          }
        }
      }
      return const Extracted.none();
    }

    var card = find(_card);
    final swish = find(_swish);
    var cash = find(_cash);
    if (swish.hasValue) {
      card = Extracted((card.value ?? Money.zero) + swish.value!,
          card.hasValue && card.confidence == Confidence.high && swish.confidence == Confidence.high ? Confidence.high : Confidence.medium,
          source: '${card.source ?? ''} ${swish.source ?? ''}'.trim(), note: 'Kort och Swish tillsammans');
    }
    // Card and cash should add up to the day's sales; when they do, both are sure.
    if (total != null && card.hasValue && cash.hasValue) {
      final fits = (card.value! + cash.value! - total).abs() < Money.ignoredDifference;
      if (fits) {
        card = Extracted(card.value, Confidence.high, source: card.source, note: card.note);
        cash = Extracted(cash.value, Confidence.high, source: cash.source);
      } else {
        card = Extracted(card.value, Confidence.medium, source: card.source, note: 'Kort och kontant stämmer inte med summan');
        cash = Extracted(cash.value, Confidence.medium, source: cash.source);
      }
    }
    // One found, the other follows from the day's sales (yellow, so it gets checked). A
    // result below zero means the total is wrong, so nothing is filled in.
    if (total != null && card.hasValue && !cash.hasValue && !(total - card.value!).isNegative) {
      cash = Extracted(total - card.value!, Confidence.medium, note: 'Räknat: dagens summa minus kort');
    } else if (total != null && cash.hasValue && !card.hasValue && !(total - cash.value!).isNegative) {
      card = Extracted(total - cash.value!, Confidence.medium, note: 'Räknat: dagens summa minus kontant');
    }
    return ZCash(card: card, cash: cash);
  }
}

class ZReportDraft {
  final Extracted<String> date;
  final List<String> otherDates;
  final Extracted<String> zNumber;
  final Extracted<Money> total;
  final List<ZLine> lines;
  final bool sectionFound;
  final List<String> notes;

  /// Payments and the till, when the report says.
  final ZCash cash;

  /// Names in the sales section with no amount beside them: a sign that the
  /// amount column is a line off.
  final int unlabelled;

  const ZReportDraft({
    this.unlabelled = 0,
    this.cash = const ZCash(),
    required this.date,
    required this.otherDates,
    required this.zNumber,
    required this.total,
    required this.lines,
    required this.sectionFound,
    required this.notes,
  });

  /// Sum of the rows assigned to a category, with optional user overrides
  /// (row index -> category id, or null to ignore the row).
  Money sumWith(Map<int, int?> overrides) {
    var sum = Money.zero;
    for (var i = 0; i < lines.length; i++) {
      final id = overrides.containsKey(i) ? overrides[i] : lines[i].categoryId;
      if (id != null) sum += lines[i].amount;
    }
    return sum;
  }
}

/// Generic Z-report reader. Layouts differ between cash registers, so it
/// looks for a per-category section when there is one and otherwise matches
/// rows against the user's own categories.
class ZReportParser implements DocumentParser<ZReportDraft> {
  final List<Category> categories;
  final Map<String, int> aliases;
  final Set<String> ignored;

  /// How many earlier Z-reports each category (by id) was on. Used to guess
  /// which category a nameless amount belongs to.
  final Map<int, int> usage;

  /// Used only to reject impossible future dates; defaults to now.
  final DateTime? today;

  /// Z numbers of earlier saved reports, newest first. A "Z" read as a 2 is only put
  /// right when these show that the owner's till writes it with a Z.
  final List<String> zHistory;
  const ZReportParser(this.categories,
      {this.aliases = const {}, this.ignored = const {}, this.usage = const {}, this.today, this.zHistory = const []});

  static const _sectionStart = [
    'försäljning per varugrupp', 'per varugrupp', 'varugrupper', 'varugrupp', 'artikelgrupper',
    'per artikelgrupp', 'avdelningar', 'per avdelning', 'kategorier', 'försäljning per kategori',
    // Other registers and English reports.
    'huvudgrupp', 'produktgrupp', 'product group', 'by category', 'per category', 'by department', 'departments',
  ];
  static const _sectionEnd = [
    'momsgrupp', 'per moms', 'moms', 'betalning', 'betalsätt', 'betalningsmedel', 'kvitton', 'kvitto',
    'grand total', 'kassalåda', 'växelkassa', 'bokföringsunderlag', 'returer', 'rabatter', 'personal',
    'per timme', 'per säljare', 'summa varugrupper', 'totalt varugrupper',
    'momssats', 'vat', 'betalmedel', 'betalningssätt', 'payment', 'tips', 'dricks', 'refund', 'discount',
    'summering', 'summary',
  ];
  static const _totalLabels = <String, int>{
    'total försäljning': 100,
    'totalförsäljning': 100,
    'periodens försäljning': 100,
    'dagens försäljning': 100,
    'försäljning totalt': 95,
    'summa försäljning': 95,
    'försäljning inkl': 95,
    'bruttoförsäljning': 90,
    'total sales': 100,
    'sales total': 95,
    'total turnover': 95,
    'gross sales': 90,
    'total omsättning': 90,
    'summa varugrupper': 80,
    'totalt varugrupper': 80,
    'totalt': 50,
    'summa': 40,
  };
  /// Company details and footer text that may sit next to amounts.
  static const _notSales = [
    'org nr', 'org.nr', 'orgnr', 'org. nr', 'organisationsnr', 'organisationsnummer', 'http', 'www', 'tel ',
    'telefon', 'momsreg', 'kvitto på köp', 'kvitto pa kop', 'kassa nr', 'kassanr', 'kassör', 'ej kvitto',
    '.com', '.se/', 'report',
    // Amounts that are not sales.
    'dricks', 'tips', 'växelkassa', 'change float', 'presentkort', 'gift card', 'kvittokopi', 'lådöppning',
  ];

  /// The VAT table after the sales: its heading ("per momsgrupp", also misread as
  /// "momsyrupp") or a row with a VAT rate followed by an amount ("12.00 %  784.82").
  static bool _isVatTable(String n) =>
      RegExp(r'per\s*moms').hasMatch(n) || RegExp(r'(?<![\d.,])(?:6|12|25)[.,]00(?![\d])\s*%?\s+-?\d').hasMatch(n);

  /// The web address and page number at the foot of a printed report.
  static bool _isFooter(String n) => _notSales.any(n.contains) || RegExp(r'\d\s*/\s*\d\s*$').hasMatch(n);

  static const _titleWords = ['z-rapport', 'z rapport', 'zrapport', 'z-report', 'z report', 'dagsrapport', 'kassarapport'];

  static const _printStamp = ['utskri', 'skriven', 'printed', 'kopia skapad'];

  static const _notTotal = ['grand total', 'ackumulerad', 'exkl', 'netto', 'moms', 'retur', 'rabatt', 'kontant', 'kort', 'swish', 'antal'];

  @override
  ZReportDraft parse(OcrResult ocr) {
    final rows = ocr.rows();
    return _fromAccounts(_withoutExtras(_bestReading(ocr)), rows);
  }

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
    final good = total != null && _adds(d, d) && d.lines.isNotEmpty;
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
    return _cashAgainstTotal(out, printed, rows);
  }

  /// Card plus cash must make the day. When they don't, and one of them with the day's
  /// total gives an amount that is printed on the paper, that amount is the other one.
  static ZReportDraft _cashAgainstTotal(ZReportDraft d, Map<int, int> printed, List<TextRow> rows) {
    final t = d.total.value;
    if (t == null) return d;
    final card = d.cash.card.value, cash = d.cash.cash.value;
    if (card != null && cash != null && (card + cash - t).abs() < Money.ignoredDifference) return d;
    bool onPaper(Money m) => m > Money.zero && printed.containsKey(m.ore);
    ZCash? fixed;
    if (cash != null && onPaper(t - cash) && cash < t) {
      fixed = ZCash(card: Extracted(t - cash, Confidence.medium, note: 'Dagens försäljning minus kontant. Kontrollera.'), cash: d.cash.cash, difference: d.cash.difference);
    } else if (card != null && onPaper(t - card) && card < t) {
      fixed = ZCash(card: d.cash.card, cash: Extracted(t - card, Confidence.medium, note: 'Dagens försäljning minus kort. Kontrollera.'), difference: d.cash.difference);
    }
    // Neither read: rows like "Kurrt (54)  8 348,00" in Betalmetoder (a name and a count)
    // that look like Kort or Kontanter. Used only when every such row agrees.
    if (fixed == null && card == null && cash == null) {
      final picks = <(Money, Money)>{};
      for (final r in rows) {
        final m = RegExp(r'^\s*([A-Za-zÅÄÖåäö]{3,})\s*[({]\s*[\dOo]+\s*[)}]').firstMatch(r.text);
        if (m == null) continue;
        final amounts = TextPatterns.amounts(r.text.substring(m.end)).where((a) => a.hasDecimals).toList();
        if (amounts.isEmpty) continue;
        final x = amounts.last.value;
        if (x <= Money.zero || x >= t) continue;
        final word = _fold(m[1]!.toLowerCase());
        final k = TextPatterns.similarity(word, 'kort'), c = math.max(TextPatterns.similarity(word, 'kontanter'), TextPatterns.similarity(word, 'kontant'));
        if (math.max(k, c) < 0.6 || (k - c).abs() < 0.15) continue;
        picks.add(k > c ? (x, t - x) : (t - x, x));
      }
      if (picks.length == 1) {
        final (k, c) = picks.single;
        fixed = ZCash(
            card: Extracted(k, Confidence.medium, note: 'Läst ur Betalmetoder, kontant är resten av dagens försäljning. Kontrollera.'),
            cash: Extracted(c, Confidence.medium, note: 'Dagens försäljning minus kort. Kontrollera.'));
      }
    }
    if (fixed == null) return d;
    return ZReportDraft(
      date: d.date,
      otherDates: d.otherDates,
      zNumber: d.zNumber,
      total: d.total,
      lines: d.lines,
      sectionFound: d.sectionFound,
      notes: d.notes,
      cash: fixed,
      unlabelled: d.unlabelled,
    );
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
      final name = _accountName(rest.substring(0, amounts.last.start).replaceFirst(RegExp(r'[!|]\s*$'), ''));
      final e = (key: number.substring(4), name: kind == '17' ? _vatAccountName(name) : name, value: amounts.last.value.abs());
      (kind == '15' ? sales : vats).add(e);
    }
    final usedVat = <int>{};
    final out = <({String name, String vatName, Money? net, Money? vat, VatRate? rate})>[];
    for (final sl in sales) {
      var i = [for (var k = 0; k < vats.length; k++) if (!usedVat.contains(k) && vats[k].key == sl.key) k].firstOrNull;
      if (i == null) {
        // "150000 Försäljning Ciuu" with "170006 Moms Ciue": the digits were misread.
        double sim(String a, String b) => TextPatterns.similarity(_fold(a.toLowerCase()), _fold(b.toLowerCase()));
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
        final plain = _fold(t.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '');
        final same = categories.where((c) => c.active && c.id != null && _fold(c.name.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '') == plain).toList();
        if (plain.length >= 2 && same.length == 1) return (categoryId: same.single.id, suggested: null, match: MatchKind.exact, warning: null);
        // "Tobuk" for "Tobak": one letter off, and no other category as close.
        final close = categories
            .where((c) => c.active && c.id != null && plain.length >= 4 && TextPatterns.similarity(_fold(c.name.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), ''), plain) >= 0.8)
            .toList();
        if (close.length == 1) return (categoryId: close.single.id, suggested: null, match: MatchKind.possible, warning: null);
        final m = _match(t, null);
        if (m.categoryId != null) return m;
        if (m.suggested != null) firstSuggestion ??= m;
      }
    }
    return firstSuggestion ?? _match(name.replaceAll(' ', ''), null);
  }

  static String _vatAccountName(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.length > 1 && TextPatterns.similarity(_fold(words.first.toLowerCase()), 'moms') >= 0.5) return words.skip(1).join(' ');
    return text.trim();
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

  ZReportDraft _bestReading(OcrResult ocr) {
    final base = _parseRows(ocr.rows());
    final amountsFirst = _amountsComeFirst(ocr.rows());
    if (!amountsFirst && _adds(base, base) && base.unlabelled == 0) return base;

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
        if (!_adds(l, t) || l.lines.length < 2) continue;
        if (best == null || _doubts(l) < _doubts(best)) best = l;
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

  /// True when the first line with something on it after the sales heading is an amount
  /// alone, and the line after it a name: the amounts were read before their names.
  static bool _amountsComeFirst(List<TextRow> rows) {
    bool letters(String t) => RegExp(r'[A-Za-zÅÄÖåäö]{2,}').hasMatch(t.replaceAll(RegExp(r'\b(kr|sek)\b', caseSensitive: false), ''));
    for (var i = 0; i < rows.length; i++) {
      final n = TextPatterns.normalize(rows[i].text);
      if (!(_sectionStart.any(n.contains) || _looksLikeSalesHeading(n))) continue;
      final rest = [
        for (final r in rows.skip(i + 1))
          if (letters(r.text) || TextPatterns.amounts(_bareAmount(r.text)).isNotEmpty) r.text,
      ];
      return rest.length >= 2 && _amountOnly(_bareAmount(rest[0])) && letters(rest[1]) && TextPatterns.amounts(rest[1]).isEmpty;
    }
    return false;
  }

  /// A line with only an amount, maybe followed by one or two stray letters the phone
  /// read from the column edge or a "kr": "158,00 KN", "2 987,00 i".
  static bool _amountOnly(String text) =>
      RegExp(r'^\s*-?\d[\d\s.,]*\s*[A-Za-zÅÄÖåäö*]{0,2}\s*$').hasMatch(text) && TextPatterns.amounts(text).isNotEmpty;

  /// An amount line whose decimal comma was lost, "151800" for 1 518,00: Z-reports print
  /// öre on every sales amount, so a bare number of five or more digits ending in 00 next
  /// to a name is kronor and öre. Other text is returned as it is.
  static String _bareAmount(String text) {
    final m = RegExp(r'^\s*(\d{3,5})00\s*$').firstMatch(text);
    if (m == null) return text;
    final kr = m.group(1)!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final grouped = kr.length > 3 ? '${kr.substring(0, kr.length - 3)} ${kr.substring(kr.length - 3)}' : kr;
    return '$grouped,00';
  }

  static int _doubts(ZReportDraft d) => d.unlabelled + d.lines.where((l) => l.label == ZLine.unnamed).length;

  /// How doubtful a reading is: names without amounts, amounts without names,
  /// and rows that do not add up to the total (or no total). Zero is a clean
  /// reading. Used to decide whether a slower second reading is worth doing.
  static int doubtsOf(ZReportDraft d) => _doubts(d) + (_adds(d, d) ? 0 : 1);

  static bool _adds(ZReportDraft lines, ZReportDraft total) {
    final diff = _difference(lines, total);
    return diff != null && diff < Money.ignoredDifference;
  }

  /// When the rows with a category already make up the day's total, a row
  /// that matches nothing can't be a sale.
  static ZReportDraft _withoutExtras(ZReportDraft d) {
    final total = d.total.value;
    final counted = d.lines.where((l) => l.categoryId != null);
    if (total == null || counted.isEmpty) return d;
    if ((Money.sum(counted.map((l) => l.amount)) - total).abs() >= Money.ignoredDifference) return d;
    return ZReportDraft(
      date: d.date,
      otherDates: d.otherDates,
      zNumber: d.zNumber,
      total: d.total,
      lines: d.lines.where((l) => l.match != MatchKind.none && l.label != ZLine.unnamed).toList(),
      sectionFound: d.sectionFound,
      notes: d.notes,
      cash: d.cash,
    );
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

  /// How far the rows of [lines] are from the total of [total], or null when
  /// either is missing.
  static Money? _difference(ZReportDraft lines, ZReportDraft total) {
    final t = total.total.value;
    if (t == null || lines.lines.isEmpty) return null;
    return (Money.sum(lines.lines.map((l) => l.amount)) - t).abs();
  }

  ZReportDraft _parseRows(List<TextRow> ocrRows, {bool amountFirst = false}) {
    final rows = [
      for (final r in _pairLabelsWithAmounts(ocrRows, amountFirst: amountFirst)) TextRow(_stripFooter(r.text), r.box, r.index)
    ];
    final norm = [for (final r in rows) TextPatterns.normalize(r.text)];
    final notes = <String>[];

    // Category section.
    var start = -1;
    for (var i = 0; i < rows.length; i++) {
      if (_sectionStart.any((s) => norm[i].contains(s)) && TextPatterns.amounts(rows[i].text).isEmpty) {
        start = i + 1;
        break;
      }
    }
    if (start < 0) {
      final i = norm.indexWhere((n) => _looksLikeSalesHeading(n));
      if (i >= 0 && !TextPatterns.amounts(rows[i].text).any((a) => a.hasDecimals)) start = i + 1;
    }
    var end = rows.length;
    if (start >= 0) {
      for (var i = start; i < rows.length; i++) {
        final isHeading = TextPatterns.amounts(rows[i].text).isEmpty && _sectionEnd.any((s) => norm[i].contains(s));
        final isSectionTotal = _totalLabels.entries.any((e) => e.value >= 80 && norm[i].contains(e.key));
        if (isHeading || isSectionTotal || _isVatTable(norm[i]) || (_sectionEnd.any((s) => norm[i].startsWith(s)))) {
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
        if (start >= 0 && hasLetters.hasMatch(rows[i].text) && !_isFooter(norm[i])) unlabelled++;
        continue;
      }
      final amount = amounts.last;
      final label = _label(rows[i].text, amount.start);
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
      if (_notSales.any((w) => norm[i].contains(w))) continue;
      final m = _match(label, TextPatterns.rate(rows[i].text));
      // Outside a category section only keep rows that look like a category.
      if (start < 0 && (m.match == MatchKind.none || m.match == MatchKind.ignored)) continue;
      if (start < 0 && _notTotal.any((w) => norm[i].contains(w))) continue;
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
      for (final e in _totalLabels.entries) {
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
      final first = _fold(n.split(' ').first.replaceAll(RegExp(r'[^a-zåäöü]'), ''));
      if (score < 85 && TextPatterns.similarity(first, 'forsaljningskvitton') >= 0.7) {
        score = 85;
        label = 'försäljningskvitton';
      }
      if (label == null) continue;
      if (_notTotal.any((w) => n.contains(w)) && score < 90) continue;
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
    final titleRow = norm.indexWhere((n) => TextPatterns.containsAny(n, _titleWords));
    final hasPeriod = rows.any((r) => TextPatterns.dates(r.text).isNotEmpty && RegExp(r'\d\s*[-–]\s*\d{4}-').hasMatch(r.text));
    // "Tid: 2026-11-04 20:31" is when the report was printed.
    final printedAt = RegExp(r'\btid\s*:?\s*\d{4}-\d{2}-\d{2}', caseSensitive: false);
    for (var i = 0; i < rows.length; i++) {
      if (_printStamp.any((w) => norm[i].contains(w))) continue;
      // A bare date above the report title, or beside a printed period, is the
      // browser's print date in the page margin, never the business date.
      final bare = !RegExp(r'[a-zåäö]{2,}').hasMatch(norm[i]);
      if (bare && (i < titleRow || (hasPeriod && i <= titleRow + 2))) continue;
      var text = rows[i].text.replaceAll(printedAt, ' ');
      // The print time can stand before the title on the same line:
      // "2026-11-05 16:56   Z-Rapport (2026-11-04 00:00 - 2026-11-04 23:59)".
      if (i == titleRow) {
        final lower = text.toLowerCase();
        final at = [for (final w in _titleWords) lower.indexOf(w)].where((x) => x > 0).fold<int?>(null, (a, b) => a == null || b < a ? b : a);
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
    final added = checked.where((l) => l.warning?.startsWith(missingRow) ?? false).length;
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
    final learned = zFromHistory(zNumber.value, zHistory);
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

  /// When OCR reads the name column and the amount column separately, a name
  /// row ("Mat avhämtning") is followed by a row that is only an amount
  /// ("1 507,00"). Such pairs are joined. Headings are never joined.
  ///
  /// With [amountFirst] the amount column was read a line too high: an
  /// amount-only row ("5 105,00 kr") is joined with the name row below it
  /// ("Kort"), never with a heading or a total.
  static List<TextRow> _pairLabelsWithAmounts(List<TextRow> rows, {bool amountFirst = false}) {
    bool hasLetters(String s) => RegExp(r'[A-Za-zÅÄÖåäö]{2,}').hasMatch(s.replaceAll(RegExp(r'\b(kr|sek)\b', caseSensitive: false), ''));
    bool isHeading(String s) {
      final n = TextPatterns.normalize(s);
      // A heading like "Sales by VAT rate" ends the section wherever the word is.
      return RegExp(r'per\s*moms').hasMatch(n) ||
          _sectionStart.any(n.contains) ||
          _looksLikeSalesHeading(n) ||
          ZCash._method.hasMatch(n) ||
          _sectionEnd.any((w) => n.startsWith(w) || RegExp('(?<![a-zåäö])${RegExp.escape(w)}(?![a-zåäö])').hasMatch(n));
    }

    bool isName(String s) =>
        hasLetters(s) &&
        TextPatterns.amounts(s).isEmpty &&
        !isHeading(s) &&
        !_totalLabels.keys.any(TextPatterns.normalize(s).contains);

    final out = <TextRow>[];
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      var next = i + 1 < rows.length ? rows[i + 1] : null;
      // "151800" beside a name is 1 518,00 (see _bareAmount).
      if (next != null && isName(next.text) && _bareAmount(r.text) != r.text) r = TextRow(_bareAmount(r.text), r.box, r.index);
      if (next != null && isName(r.text) && _bareAmount(next.text) != next.text) next = TextRow(_bareAmount(next.text), next.box, next.index);
      if (amountFirst) {
        if (next != null && (_amountOnly(r.text) || (!hasLetters(r.text) && TextPatterns.amounts(r.text).isNotEmpty)) && isName(next.text)) {
          out.add(TextRow('${next.text}   ${r.text}', next.box, out.length));
          i++;
        } else {
          out.add(TextRow(r.text, r.box, out.length));
        }
        continue;
      }
      if (next != null &&
          hasLetters(r.text) &&
          TextPatterns.amounts(r.text).isEmpty &&
          !isHeading(r.text) &&
          (_amountOnly(next.text) || (!hasLetters(next.text) && TextPatterns.amounts(next.text).isNotEmpty))) {
        out.add(TextRow('${r.text}   ${next.text}', r.box, out.length));
        i++;
      } else {
        out.add(TextRow(r.text, r.box, out.length));
      }
    }
    return out;
  }

  /// A badly read "Försäljning per varugrupp" ("For sal jing pe varuiyr upp"):
  /// letters only, spaces dropped, compared with the heading. It must be
  /// nearer to it than to "Försäljning per momsgrupp", the VAT section.
  static bool _looksLikeSalesHeading(String n) {
    final c = _fold(n).replaceAll(RegExp(r'[^a-z]'), '');
    if (c.length < 15) return false;
    double near(String target) {
      var best = 0.0;
      for (var len = target.length - 2; len <= target.length + 2; len++) {
        final s = TextPatterns.similarity(c.substring(0, len.clamp(0, c.length)), target);
        if (s > best) best = s;
      }
      return best;
    }

    final sales = near('forsaljningpervarugrupp');
    return sales >= 0.7 && sales > near('forsaljningpermomsgrupp');
  }

  /// Web addresses and page numbers from the foot of the page, cut out of a
  /// row. The row itself is never dropped for them: "öl   2 988,00 kr   https://x.com/report"
  /// is still the row for öl.
  static String _stripFooter(String s) => s
      .replaceAll(RegExp(r'(https?://|www\.)\S*', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\S+\.(com|se|no|net|org|nu|dk|fi)\b\S*', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'(?<![\d,.])\d{1,3}\s*/\s*(?:\d{1,3})?\s*$'), ' ')
      .replaceAll(RegExp(r'\s{2,}'), '   ')
      .trim();

  /// OCR swaps look-alike characters and drops dots, most often in short
  /// words ("0l" or "ol" for "öl"). Used only to compare a name with the owner's categories and rules.
  static String _fold(String n) => n
      .replaceAll('0', 'o')
      .replaceAll('1', 'l')
      .replaceAll('5', 's')
      .replaceAll('8', 'b')
      .replaceAll('ö', 'o')
      .replaceAll('ä', 'a')
      .replaceAll('å', 'a');

  /// The one active category not yet on the report whose name is one letter
  /// away from [label] (OCR mixes up letters like n and r). Null when none or
  /// several fit, or the name is shorter than three letters.
  Category? _oneLetterOff(String label, Set<int?> taken) {
    final f = _fold(normalizeLabel(label));
    if (f.length < 3) return null;
    final close = categories.where((c) {
      if (!c.active || c.id == null || taken.contains(c.id)) return false;
      final g = _fold(normalizeLabel(c.name));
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

  /// Text before the amount, without quantities, percentages and codes.
  static String _label(String row, int amountStart) {
    var s = row.substring(0, amountStart);
    s = s.replaceAll(RegExp(r'\d{1,2}(?:[,.]\d{1,2})?\s?%'), ' ');
    s = s.replaceAll(RegExp(r'(?<![A-Za-zÅÄÖåäö])\d+(?:[,.]\d+)?(?![A-Za-zÅÄÖåäö])'), ' ');
    s = s.replaceAll(RegExp(r'\b(st|kr|sek|x)\b', caseSensitive: false), ' ');
    s = s.replaceAll(RegExp(r'[:.;*#=]+'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String normalizeLabel(String s) => TextPatterns.normalize(s);

  ({int? categoryId, int? suggested, MatchKind match, String? warning}) _match(String label, VatRate? printed) {
    final n = normalizeLabel(label);
    final active = categories.where((c) => c.active && c.id != null).toList();
    // Rules may be stored in any case ("Öl" or "öl"); compare them the same way.
    final aliases = {for (final e in this.aliases.entries) normalizeLabel(e.key): e.value};
    final ignored = {for (final l in this.ignored) normalizeLabel(l)};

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
      if (normalizeLabel(c.name) == n) {
        final w = rateWarning(c);
        return w == null
            ? (categoryId: c.id, suggested: null, match: MatchKind.exact, warning: null)
            : (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: w);
      }
    }
    // The same name read with look-alike characters ("0l" for "öl"): only
    // suggested, the owner confirms.
    final folded = _fold(n);
    {
      for (final e in aliases.entries) {
        final c = active.where((c) => c.id == e.value).firstOrNull;
        if (c != null && _fold(e.key) == folded) {
          return (categoryId: null, suggested: c.id, match: MatchKind.possible, warning: rateWarning(c));
        }
      }
      for (final c in active) {
        if (_fold(normalizeLabel(c.name)) == folded) {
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
      final cn = normalizeLabel(c.name);
      var score = TextPatterns.similarity(n, cn);
      final words = n.split(' ');
      if (words.contains(cn) || cn.split(' ').every(words.contains)) score = score < 0.75 ? 0.75 : score;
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
      for (final c in active) normalizeLabel(c.name): c.id!,
      for (final e in aliases.entries)
        if (active.any((c) => c.id == e.value)) e.key: e.value,
    };
    final byPrefix = {
      for (final e in names.entries)
        if (n.length >= 4 && e.key.length > n.length && e.key.startsWith(n)) e.value,
    };
    var ids = byPrefix;
    if (ids.isEmpty && n.length >= 6) {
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
        sales[key] = (_accountName(m[2]!.substring(0, amounts.last.start)), value);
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
      final near = [for (var k = 0; k < corrected.length; k++) if (!done.contains(k) && _oneDigitOff(corrected[k].amount, gross)) k];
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
            warning: '$missingRow Kontrollera mot pappret.',
          );
        }(),
    ];
    if (stillUnused.isNotEmpty && makesTotal(withMissing)) return withMissing;
    return out;
  }

  /// How the warning of a row taken from the account list begins.
  static const missingRow = 'Raden kunde inte läsas på bilderna och är hämtad från bokföringsunderlaget.';

  /// The category name in "Fürsäl joing öl": the words after the (often garbled) "Försäljning".
  static String _accountName(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    var skip = 0;
    var best = 0.55;
    for (var k = 1; k <= 2 && k < words.length; k++) {
      final head = _fold(words.take(k).join().toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '');
      final score = TextPatterns.similarity(head, 'forsaljning');
      if (score > best) {
        best = score;
        skip = k;
      }
    }
    // Without the minus sign that can stand before the amount.
    return words.skip(skip).join(' ').replaceFirst(RegExp(r'[\s-]+$'), '');
  }

  /// True when the two amounts have as many digits and differ in exactly one.
  static bool _oneDigitOff(Money a, Money b) {
    final x = '${a.ore}', y = '${b.ore}';
    if (x.length != y.length) return false;
    var differ = 0;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) differ++;
    }
    return differ == 1;
  }

  /// "21-208" is "Z1-208" when the newest earlier report of that shape is "Z1-207": the
  /// same prefix with a Z, and a number that follows on (at most a month of reports
  /// later). A till whose saved numbers start with the 2 is left as read. Null when
  /// there is no such proof.
  static String? zFromHistory(String? read, List<String> history) {
    if (read == null) return null;
    final m = RegExp(r'^2([\dlI]{1,3})-(\d{1,8})$').firstMatch(read);
    if (m == null) return null;
    final prefix = m[1]!.replaceAll(RegExp('[lI]'), '1');
    final number = int.parse(m[2]!);
    for (final h in history) {
      // The newest saved number of either shape decides.
      if (h.startsWith('2$prefix-')) return null;
      final z = RegExp('^[Zz]$prefix-(\\d{1,8})\$').firstMatch(h.trim());
      if (z == null) continue;
      final step = number - int.parse(z[1]!);
      return step >= 0 && step <= 31 ? 'Z$prefix-${m[2]}' : null;
    }
    return null;
  }

  /// How weak a reading is, to choose between two readings of the same paper. What can
  /// be checked decides first: a total at all, rows that make it up (and if not, how far
  /// off they are, so a reading that lost rows never looks better), and card and cash
  /// that add up to it. Rows taken from the account list, nameless rows and rows with
  /// no category only break ties.
  static int weaknessOf(ZReportDraft d) {
    final total = d.total.value;
    if (total == null) return 100000000 + doubtsOf(d);
    final adds = _adds(d, d);
    final off = _difference(d, d);
    final offKr = off == null ? 99999 : (off.ore ~/ 100).clamp(0, 99999);
    final card = d.cash.card.value, cash = d.cash.cash.value;
    final paid = card != null && cash != null && (card + cash - total).abs() < Money.ignoredDifference;
    return (adds ? 0 : 10000000 + offKr * 100) +
        (paid ? 0 : 1000000) +
        d.lines.where((l) => l.warning?.startsWith(missingRow) ?? false).length * 100 +
        _doubts(d) * 10 +
        d.lines.where((l) => l.categoryId == null).length;
  }

  Extracted<String> _zNumber(List<TextRow> rows, List<String> norm) {
    final re = RegExp(
        r'(?:z[-\s]?(?:nr|nummer|rapport\s*(?:nr|nummer)?)|rapport\s*nr|rapportnummer|löpnummer|l[øo]penummer|sequence\s*number|report\s*number)\s*[:.#]?\s*(\d{1,8})',
        caseSensitive: false);
    for (var i = 0; i < rows.length; i++) {
      final m = re.firstMatch(rows[i].text);
      // "Z-RAPPORT 2026-11 -17 11:16": a date, not the report number.
      if (m != null && RegExp(r'^\s*[-./]\s*\d{1,2}\s*[-./]').hasMatch(rows[i].text.substring(m.end))) continue;
      // "Z-RAPPORT 2026-1í-28": a year with a misread date after it.
      if (m != null && RegExp(r'^(19|20)\d\d$').hasMatch(m.group(1)!) && RegExp(r'^\s*[-./]').hasMatch(rows[i].text.substring(m.end))) continue;
      if (m != null) return Extracted(m.group(1)!, Confidence.medium, source: rows[i].text);
    }
    // "Rapport 21-207" on a row of its own.
    final own = RegExp(r'^\s*rappor[tl1i]\s+([z]?\d[\dlI]{0,3}-\d{1,6})\s*$', caseSensitive: false);
    for (final r in rows) {
      final m = own.firstMatch(r.text);
      if (m == null) continue;
      // Kept as read: a "Z" read as a 2 cannot be told from a real 2.
      return Extracted(m.group(1)!, Confidence.medium, source: r.text);
    }
    // "Underlag: Z1-180"
    final underlag = RegExp(r'underlag\s*[:.]?\s*([a-z]{0,2}\d[\w-]*)', caseSensitive: false);
    for (final r in rows) {
      final m = underlag.firstMatch(r.text);
      if (m != null) return Extracted(m.group(1)!, Confidence.high, source: r.text);
    }
    return const Extracted.none();
  }
}

