import 'dart:math' as math;

import 'dates.dart';
import 'document_parser.dart';
import 'models.dart';
import 'money.dart';
import 'ocr_models.dart';
import 'text_patterns.dart';
import 'vat.dart';

part 'z_report/account_list.dart';
part 'z_report/readings.dart';
part 'z_report/rows.dart';
part 'z_report/matching.dart';
part 'z_report/account_check.dart';
part 'z_report/z_number.dart';
part 'z_report/name_set.dart';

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
      // "13 00,00": a figure lost in the thousands, so the amount cannot be told.
      if (RegExp(r'\d\s\d{1,2}[.,]\d\d(?!\d)').hasMatch(text)) continue;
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
      RegExp(r'per\s*moms').hasMatch(n) ||
      // "per If0mSgiupp", "b,00 %   84,73", "Mom   i,00   84,73"
      RegExp(r'\bper\s+\S{0,4}ms\S*g\S*p').hasMatch(n) ||
      RegExp(r'^\W*(?:m[ou]m?\w{0,2}\s+)?\w{1,2}[.,]00\s*%\s+-?\d|^\W*m[ou]m\w{0,2}\s+\w{1,2}[.,]00\s+-?\d').hasMatch(n) || RegExp(r'(?<![\d.,])(?:6|12|25)[.,]00(?![\d])\s*%?\s+-?\d').hasMatch(n);

  /// The web address and page number at the foot of a printed report.
  static bool _isFooter(String n) => _notSales.any(n.contains) || RegExp(r'\d\s*/\s*\d\s*$').hasMatch(n);

  static const _titleWords = ['z-rapport', 'z rapport', 'zrapport', 'z-report', 'z report', 'dagsrapport', 'kassarapport'];

  static const _printStamp = ['utskri', 'skriven', 'printed', 'kopia skapad'];

  static const _notTotal = ['grand total', 'ackumulerad', 'exkl', 'netto', 'moms', 'retur', 'rabatt', 'kontant', 'kort', 'swish', 'antal'];

  @override
  ZReportDraft parse(OcrResult ocr) {
    ocr = _oneColumn(ocr);
    final rows = [for (final r in ocr.rows()) TextRow(_letterDigits(r.text), r.box, r.index)];
    final read = _withoutExtras(_bestReading(ocr));
    return _byCategories(_fromAccounts(read, rows), rows, read.lines);
  }

  /// A report printed on A4 from the till's web page has two columns: sales and
  /// payments at the left, the account list at the right. Read side by side, the rows
  /// of the two mix ("Kort" beside the cash account's amount). The right column is moved
  /// under the left one, so each is read by itself. A thermal slip has only amounts at
  /// the right, so it never counts as two columns.
  static OcrResult _oneColumn(OcrResult ocr) {
    final lines = [for (final l in ocr.lines) if (!ocr.isMarginText(l)) l];
    if (lines.length < 30) return ocr;
    final left = lines.map((l) => l.box.left).reduce(math.min), right = lines.map((l) => l.box.right).reduce(math.max);
    final width = right - left;
    // The widest band in the middle of the page that (almost) no line crosses.
    final step = width / 200;
    double? gapStart, bestStart, bestEnd;
    for (var x = left + width * 0.3; x <= left + width * 0.7; x += step) {
      final crossing = lines.where((l) => l.box.left <= x && x <= l.box.right).length;
      if (crossing <= 2) {
        gapStart ??= x;
        if (bestStart == null || x - gapStart > bestEnd! - bestStart) (bestStart, bestEnd) = (gapStart, x);
      } else {
        gapStart = null;
      }
    }
    if (bestStart == null || bestEnd! - bestStart < width * 0.06) return ocr;
    final middle = (bestStart + bestEnd) / 2;
    bool atRight(OcrLine l) => l.box.left > middle;
    final word = RegExp('[A-Za-zÅÄÖåäö]{4,}');
    final named = lines.where((l) => word.hasMatch(l.text));
    if (named.where(atRight).length < 8 || named.where((l) => !atRight(l)).length < 8) return ocr;
    final leftLines = lines.where((l) => !atRight(l));
    final dy = leftLines.map((l) => l.box.bottom).reduce(math.max) + 50 - lines.where(atRight).map((l) => l.box.top).reduce(math.min);
    final dx = left - lines.where(atRight).map((l) => l.box.left).reduce(math.min);
    OcrBox move(OcrBox b) => OcrBox(b.left + dx, b.top + dy, b.right + dx, b.bottom + dy);
    OcrLine moved(OcrLine l) => !atRight(l)
        ? l
        : OcrLine(l.text, move(l.box),
            words: [for (final w in l.words) OcrElement(w.text, move(w.box), confidence: w.confidence)], confidence: l.confidence, angle: l.angle);
    return OcrResult(
      text: ocr.text,
      blocks: [for (final b in ocr.blocks) OcrBlock(b.text, b.box, [for (final l in b.lines) moved(l)])],
      imageWidth: ocr.imageWidth,
      imageHeight: ocr.imageHeight + dy.ceil(),
    );
  }

  // ---------- Account list ----------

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
    // Neither read: rows like "Kurrt (54)  8 348,00" or "Kunl anter (8)  1 583,00" in
    // Betalmetoder (a name and a count) that look like Kort or Kontanter. Used only when
    // every such row agrees.
    if (fixed == null && card == null && cash == null) {
      final picks = <(Money, Money, bool)>{};
      for (final r in rows) {
        final m = RegExp(r'^\s*([A-Za-zÅÄÖåäö]{3,}|[A-Za-zÅÄÖåäö]{2,} [A-Za-zÅÄÖåäö]{2,})!?\s*[({]\s*[\dOo]+\s*[)}]?(?=\s)').firstMatch(r.text);
        if (m == null) continue;
        final amounts = TextPatterns.amounts(r.text.substring(m.end)).where((a) => a.hasDecimals).toList();
        if (amounts.isEmpty) continue;
        final x = amounts.last.value;
        if (x <= Money.zero || x >= t) continue;
        final word = _fold(m[1]!.toLowerCase()).replaceAll(' ', '');
        final k = TextPatterns.similarity(word, 'kort'), c = math.max(TextPatterns.similarity(word, 'kontanter'), TextPatterns.similarity(word, 'kontant'));
        if (math.max(k, c) < 0.6 || (k - c).abs() < 0.15) continue;
        picks.add(k > c ? (x, t - x, true) : (t - x, x, false));
      }
      if (picks.length == 1) {
        final (k, c, cardRead) = picks.single;
        fixed = cardRead
            ? ZCash(
                card: Extracted(k, Confidence.medium, note: 'Läst ur Betalmetoder, kontant är resten av dagens försäljning. Kontrollera.'),
                cash: Extracted(c, Confidence.medium, note: 'Dagens försäljning minus kort. Kontrollera.'))
            : ZCash(
                card: Extracted(k, Confidence.medium, note: 'Dagens försäljning minus kontant. Kontrollera.'),
                cash: Extracted(c, Confidence.medium, note: 'Läst ur Betalmetoder, kort är resten av dagens försäljning. Kontrollera.'));
      }
    }
    // One read and the other not at all: the rest of the day.
    if (fixed == null && card == null && cash != null && cash < t) {
      fixed = ZCash(card: Extracted(t - cash, Confidence.medium, note: 'Räknat: dagens summa minus kontant'), cash: d.cash.cash, difference: d.cash.difference);
    } else if (fixed == null && cash == null && card != null && card < t) {
      fixed = ZCash(card: d.cash.card, cash: Extracted(t - card, Confidence.medium, note: 'Räknat: dagens summa minus kort'), difference: d.cash.difference);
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

  /// "7 G67.00", "1 C64,28", "155.c0", "3 402, ú0": a letter read for a 0 among the figures
  /// of an amount, and a space after its decimal comma.
  static String _letterDigits(String s) => s
      .replaceAllMapped(RegExp(r'(?<=\d ?)[GÜUOoC](?=\d)'), (_) => '0')
      .replaceAllMapped(RegExp(r'(?<=\d[.,] ?)[GÜUuOoCcúÚ](?=\d(?![\d.,]))'), (_) => '0')
      .replaceAllMapped(RegExp(r'(?<=\d[.,] ?\d)[GÜUuOoCcúÚ](?![\wåäöÅÄÖ])'), (_) => '0')
      .replaceAllMapped(RegExp(r'(?<=\d[.,]) (?=\d\d(?![\d.,]))'), (_) => '');

  static String _vatAccountName(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.length > 1 && TextPatterns.similarity(_fold(words.first.toLowerCase()), 'moms') >= 0.5) return words.skip(1).join(' ');
    return text.trim();
  }

  // ---------- Readings ----------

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

  /// How far the rows of [lines] are from the total of [total], or null when
  /// either is missing.
  static Money? _difference(ZReportDraft lines, ZReportDraft total) {
    final t = total.total.value;
    if (t == null || lines.lines.isEmpty) return null;
    return (Money.sum(lines.lines.map((l) => l.amount)) - t).abs();
  }

  // ---------- Rows ----------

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

  // ---------- Matching ----------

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

  /// True when a row name the owner gave a category is worth keeping as a rule for later
  /// reports. A name the phone misread ("sprit mums ol c9", "vin muns givc") comes out
  /// different on every scan, so a rule for it never matches again and only fills the
  /// list; names close to a category are matched without a rule anyway. The app also waits
  /// for a name to come back on a second report before it keeps it (`zLabelSeenBefore`).
  static bool worthRemembering(String label, List<Category> categories) {
    final t = label.trim();
    if (t.length < 2 || RegExp(r'[^A-Za-zÅÄÖåäöÉéÜü&\-\s]').hasMatch(t)) return false;
    final words = t.split(RegExp(r'\s+'));
    if (words.length > 3) return false;
    String plain(String s) => _fold(s.toLowerCase()).replaceAll(RegExp(r'[^a-z]'), '');
    final names = [for (final c in categories) plain(c.name)].where((n) => n.isNotEmpty).toList();
    final whole = plain(t);
    for (final n in names) {
      if (whole == n) return false;
      // One word, one letter off a category ("Totak", "vir"): matched without a rule.
      if (words.length == 1 && whole.length >= 3) {
        final longest = whole.length > n.length ? whole.length : n.length;
        if (((1 - TextPatterns.similarity(whole, n)) * longest).round() <= 1) return false;
      }
    }
    return true;
  }

  // ---------- Account check ----------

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

  // ---------- Z number ----------

}

