part of '../invoice_parser.dart';

extension _Supplier on InvoiceParser {
  Extracted<String> _invoiceNumber(List<TextRow> rows, List<String> norm) {
    final labelled = _labelledValue(
        rows,
        norm,
        ['fakturanummer', 'fakturanr', 'faktura nr', 'fakturanr.', 'kvittonr', 'kvitto nr', 'kvittonummer', 'löpnr', 'köpnota nr', 'avinr', 'avi nr', 'avinummer',
         'invoice number', 'invoice no', 'invoice nr', 'invoice #', 'receipt number', 'receipt no', 'receipt #'],
        // Never part of a word: "0" in a misread "0CR" is no invoice number.
        // The first form is a code with letters and digits, a hyphen and digits ("9BF0758D-11211702").
        RegExp(r'\b(?=[A-Z]*\d)[A-Z0-9]{6,12}-\d{4,}(?![A-Za-zÅÄÖåäö\d])|[A-Za-z]{0,4}-?\d[\d\-/]{0,19}(?![A-Za-zÅÄÖåäö\d])'),
        below: RegExp(r'(?<![\d\-,.])\d{4,12}(?![\d\-,.])'),
        fuzzy: 'fakturanummer');
    if (labelled.hasValue) return labelled;
    // A plain "Nr:" in the title box, with the number on the row or the next.
    const notInvoice = ['moms', 'vat', 'order', 'konto', 'leverans', 'org', 'kassa', 'tel', 'artikel', 'po '];
    final long = RegExp(r'(?<![\d-])\d{7,12}(?![\d-])');
    for (var i = 0; i < rows.length; i++) {
      final m = RegExp(r'\bnr\s*:').firstMatch(norm[i]);
      if (m == null || notInvoice.any(norm[i].substring(0, m.start).contains)) continue;
      final after = long.firstMatch(norm[i].substring(m.end));
      if (after != null) return Extracted(after.group(0)!, Confidence.medium, source: rows[i].text);
      if (i + 1 < rows.length) {
        final next = long.allMatches(rows[i + 1].text).lastOrNull;
        if (next != null) return Extracted(next.group(0)!, Confidence.low, source: '${rows[i].text} / ${rows[i + 1].text}');
      }
    }
    return const Extracted.none();
  }

  /// The supplier, and a question when a name may be the owner's own company.
  /// The org number and address decide first; only a close name with no such
  /// proof is asked about.
  (Extracted<String>, OwnNameQuestion?) _resolveSupplier(List<TextRow> rows, List<String> norm) {
    final mine = _namesAtOwnAddress(rows);
    final first = _supplier(rows, norm, mine);
    final name = first.value;
    if (name == null || knownSuppliers.contains(name) || !_closeToOwn(name)) return (first, null);
    // A different org number beside the name: a real supplier with a similar name.
    final at = rows.indexWhere((r) => r.text.contains(name));
    if (at >= 0 && _otherOrgNear(rows, at)) return (first, null);
    final other = _supplier(rows, norm, {...mine, InvoiceParser._squeeze(name)});
    final otherName = other.value;
    // The owner's own org number printed beside the name ("REGISTRATION NUMBER
    // 5560000175" under it, as on a card acquirer's statement): it is the owner, never
    // the supplier, so no question is asked.
    if (at >= 0 && _ownOrgNear(rows, at)) return (otherName == null ? const Extracted<String>.none() : other, null);
    if (otherName == null) return (first, OwnNameQuestion(name, null, assumeMine: false));
    if (_ownOrgOnPaper(rows)) return (other, null);
    return (other, OwnNameQuestion(name, otherName, assumeMine: true));
  }

  /// The company name printed as a logo: the tallest text in the top third of
  /// the page, clearly taller than ordinary text. Null when nothing stands out.
  String? _logoName(OcrResult ocr) {
    final lines = ocr.lines.where((l) => !ocr.isMarginText(l)).toList();
    if (lines.length < 4) return null;
    final heights = lines.map((l) => l.box.height).toList()..sort();
    final median = heights[heights.length ~/ 2];
    if (median <= 0) return null;
    final top = lines.map((l) => l.box.top).reduce((a, b) => a < b ? a : b);
    final bottom = lines.map((l) => l.box.bottom).reduce((a, b) => a > b ? a : b);
    OcrLine? best;
    for (final l in lines) {
      if (l.box.top > top + (bottom - top) / 3) continue;
      if (l.box.height < median * 1.6) continue;
      final t = l.text.trim();
      if (!RegExp(r'[A-Za-zÅÄÖåäö]{3,}').hasMatch(t) || TextPatterns.amounts(t).isNotEmpty) continue;
      final n = TextPatterns.normalize(t);
      if (const ['faktura', 'kvitto', 'invoice', 'receipt', 'kreditnota', 'returfaktura', 'returnota', 'retur', 'specifikation', 'inbetalning', 'kopia']
          .any(n.contains)) {
        continue;
      }
      // A line with a date or a date label is never a company name.
      if (TextPatterns.dates(t).isNotEmpty || const ['datum', 'date', 'förfall', 'forfall', 'sida', 'page'].any(n.contains)) continue;
      if (_closeToOwn(t) || [ownName, ...ownNames].any((o) => InvoiceParser._squeeze(o).length >= 3 && InvoiceParser._squeeze(t).contains(InvoiceParser._squeeze(o)))) {
        continue;
      }
      if (best == null || l.box.height > best.box.height) best = l;
    }
    if (best == null) return null;
    // A logo in two lines ("Sam" over "Grossist"): a large line right below
    // or above it, overlapping it sideways, is part of it.
    final b = best;
    double gap(OcrLine l) => l.box.top >= b.box.top ? l.box.top - b.box.bottom : b.box.top - l.box.bottom;
    final parts = [
      for (final l in lines)
        if (l == b ||
            (l.box.height >= median * 1.4 &&
                gap(l) < b.box.height * 0.6 &&
                l.box.left < b.box.right &&
                l.box.right > b.box.left &&
                RegExp(r'^[A-Za-zÅÄÖåäö&\- ]{3,}$').hasMatch(l.text.trim())))
          l,
    ]..sort((x, y) => x.box.top.compareTo(y.box.top));
    return parts.map((l) => l.text.trim()).join(' ');
  }

  /// Uses the logo name to back up or confirm the supplier read from the text.
  Extracted<String> _checkWithLogo(Extracted<String> supplier, String logo, List<TextRow> rows) {
    String fold(String s) => InvoiceParser._squeeze(s).replaceAll(RegExp('[åä]'), 'a').replaceAll('ö', 'o');
    // The logo's name with a company form in the text ("Svekraft" and
    // "Returadress: Svekraft AB"): two places agree, so that is the supplier.
    final formal = RegExp(
        '(?<![A-Za-zÅÄÖåäö])(${RegExp.escape(logo)})' r'\s+(AB|HB|KB|Aktiebolag|Handelsbolag|Ltd|Limited|Oy|AS|ApS)\b',
        caseSensitive: false);
    for (final r in rows) {
      final m = formal.firstMatch(r.text);
      if (m == null || _closeToOwn(m[0]!)) continue;
      final name = m[0]!.replaceAll(RegExp(r'\s+'), ' ');
      final current = supplier.value;
      // A known supplier, or a fuller name that holds this one ("Axfood
      // Snabbgross AB" for "Snabbgross AB"), stays.
      if (current != null && (supplier.confidence == Confidence.high || fold(current) == fold(name))) {
        return Extracted(current, Confidence.high, source: supplier.source);
      }
      if (current != null && fold(current).contains(fold(name)) && !current.contains('/')) return supplier;
      return Extracted(name, Confidence.medium, source: r.text, note: 'Samma namn som logotypen');
    }
    final name = supplier.value;
    if (name == null) return Extracted(logo, Confidence.medium, source: logo, note: 'Namnet i logotypen');
    final a = fold(name), b = fold(logo);
    final agree = b.length >= 3 && (a.contains(b) || b.contains(a) || TextPatterns.similarity(a, b) >= 0.8);
    if (agree) {
      // Two places on the paper give the same name.
      return supplier.confidence == Confidence.low
          ? Extracted(name, Confidence.medium, source: supplier.source, note: 'Stämmer med logotypen')
          : supplier;
    }
    // A guess from the page loses to the logo; a labelled or known name stays.
    if (supplier.confidence == Confidence.low) {
      return Extracted(logo, Confidence.medium, source: logo, note: 'Namnet i logotypen');
    }
    return supplier;
  }

  /// Names printed directly above the owner's street and number, in the same
  /// column. The number matters: the seller can be on the same street.
  Set<String> _namesAtOwnAddress(List<TextRow> rows) {
    final m = RegExp(r'^\s*([A-Za-zÅÄÖåäö]{4,})\.?\s*(\d+)').firstMatch(ownAddress);
    final found = <String>{};
    if (m == null) return found;
    final street = m[1]!.toLowerCase();
    bool isStreet(String column) => RegExp(r'([A-Za-zÅÄÖåäö]{4,})\.?\s*(\d+)').allMatches(column).any(
        (w) => w[2] == m[2] && TextPatterns.similarity(w[1]!.toLowerCase(), street) >= 0.8);
    final split = RegExp(r'\s{3,}');
    for (var i = 1; i < rows.length; i++) {
      final columns = rows[i].text.split(split);
      final k = columns.indexWhere(isStreet);
      if (k < 0) continue;
      final above = rows[i - 1].text.split(split);
      final printed = above[k < above.length ? k : above.length - 1];
      // A company form names a company; it is the owner's only if it is close
      // to the owner's name ("Axfood Snabbgross AB" on the same street number
      // is the seller).
      if (RegExp(r'\b(AB|HB|KB|Aktiebolag|Handelsbolag)\b').hasMatch(printed) && !_closeToOwn(printed)) continue;
      final name = InvoiceParser._squeeze(printed);
      if (name.length >= 3) found.add(name);
    }
    return found;
  }

  bool _closeToOwn(String name) {
    String firstWord(String s) => s.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return [ownName, ...ownNames].where((o) => o.trim().isNotEmpty).any((o) {
      final a = firstWord(name);
      if (a.length >= 4 && TextPatterns.similarity(a, firstWord(o)) >= 0.8) return true;
      return TextPatterns.similarity(InvoiceParser._squeeze(name), InvoiceParser._squeeze(o)) >= 0.7;
    });
  }

  String get _ownOrgDigits => ownOrgNumber.replaceAll(RegExp(r'\D'), '');

  bool _ownOrgOnPaper(List<TextRow> rows) =>
      _ownOrgDigits.length == 10 && rows.any((r) => r.text.replaceAll(RegExp(r'\D'), '').contains(_ownOrgDigits));

  bool _ownOrgNear(List<TextRow> rows, int at) {
    if (_ownOrgDigits.length != 10) return false;
    for (var i = at - 1; i <= at + 2; i++) {
      if (i >= 0 && i < rows.length && rows[i].text.replaceAll(RegExp(r'\D'), '').contains(_ownOrgDigits)) return true;
    }
    return false;
  }

  bool _otherOrgNear(List<TextRow> rows, int at) {
    for (var i = at - 1; i <= at + 1; i++) {
      if (i < 0 || i >= rows.length) continue;
      for (final m in RegExp(r'(?<!\d)\d{6}-?\d{4}(?!\d)').allMatches(rows[i].text)) {
        if (m[0]!.replaceAll('-', '') != _ownOrgDigits) return true;
      }
    }
    return false;
  }

  /// [skip] holds squeezed names that are the owner's own on this paper.
  Extracted<String> _supplier(List<TextRow> rows, List<String> norm, Set<String> skip) {
    final mine = {
      for (final o in [ownName, ...ownNames]) InvoiceParser._squeeze(o),
      ...skip,
    }.where((o) => o.length >= 3);
    bool isOwn(String t) => mine.any(InvoiceParser._squeeze(t).contains);
    // A supplier the owner already has, even if OCR split the name
    // ("CENTRUMGROSS ISTEN AB"). Longest name first, so "ICA Maxi" beats "ICA".
    final known = knownSuppliers.where((s) => InvoiceParser._squeeze(s).length >= 4 && !isOwn(s)).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final s in known) {
      final key = InvoiceParser._squeeze(s);
      for (final r in rows) {
        if (InvoiceParser._squeeze(r.text).contains(key)) return Extracted(s, Confidence.high, source: r.text);
      }
    }
    // A printed label wins: "Leverantör: EVRY". "Säljare" is often the seller's
    // staff member, so it doesn't count.
    // "Betalningsmottagare (endast namn)": the note in brackets is no name.
    String unbracketed(String s) => s.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    final letters = RegExp(r'[A-Za-zÅÄÖåäö]{3,}');
    bool giroWord(String s) => RegExp(r'giro|girering', caseSensitive: false).hasMatch(s);
    // "Betalningsmottagare" as a heading, the name below it after the number.
    for (var i = 0; i + 1 < rows.length; i++) {
      if (!RegExp(r'(betalningsmottagare|utställare)\W*$', caseSensitive: false).hasMatch(unbracketed(rows[i].text))) continue;
      final name = rows[i + 1].text.split(RegExp(r'\s{3,}')).lastWhere(
          (c) => letters.hasMatch(c) && !giroWord(c),
          orElse: () => '');
      if (name.isNotEmpty) return Extracted(InvoiceParser._clean(name), Confidence.medium, source: rows[i + 1].text);
    }
    for (var i = 0; i < rows.length; i++) {
      // "Annan leverantör" on an electricity bill is someone else.
      final m = RegExp(r'(?<!annan\s)(leverantör|avsändare|betalningsmottagare|utställare)\s*[:.]?\s*(.+)$', caseSensitive: false)
          .firstMatch(unbracketed(rows[i].text));
      if (m != null && RegExp(r'[A-Za-zÅÄÖåäö]{2,}').hasMatch(m.group(2)!) && !giroWord(m.group(2)!)) {
        return Extracted(InvoiceParser._clean(m.group(2)!), Confidence.medium, source: rows[i].text);
      }
    }
    final top = rows.take((rows.length * 0.35).ceil().clamp(1, 12)).where((r) => !isOwn(r.text)).toList();
    // A company name: first at the top, then anywhere (often in the footer).
    // The buyer's own block ("Betalare ANKAN RESTAURANG AB") is not the supplier.
    final company = RegExp(r'\b(?:(?:AB|HB|KB|Aktiebolag|Handelsbolag|Ltd|Limited|Oy|AS|ApS)\b|S\.A\.)');
    // A company named inside a sentence ("avtal med Svensk Scen & Film AB
    // (org.nr …)") is not the sender.
    bool inSentence(String column) {
      final m = company.firstMatch(column);
      if (m == null) return true;
      final before = column.substring(0, m.start).trim();
      final words = before.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (words.length > 5 || (words.isNotEmpty && RegExp(r'^[a-zåäö]{3,}$').hasMatch(words.first) && words.length > 2)) {
        return true;
      }
      // The sentence goes on after the name and its bracket.
      final after = unbracketed(column.substring(m.end)).split(RegExp(r'\s+')).where((w) => letters.hasMatch(w));
      return after.length > 3;
    }

    String fold(String s) => InvoiceParser._squeeze(s).replaceAll(RegExp('[åä]'), 'a').replaceAll('ö', 'o');
    for (final r in [...top, ...rows]) {
      final n = TextPatterns.normalize(r.text);
      if (!company.hasMatch(r.text) || n.contains('faktura')) continue;
      final columns = r.text.split(RegExp(r'\s{3,}'));
      final at = columns.indexWhere((c) => company.hasMatch(c) && !isOwn(c) && !inSentence(c));
      if (at < 0) continue;
      // A buyer label counts only before the name: "Axfood AB   Kund: 123" is
      // the seller, "Betalare   ANKAN AB" is the buyer.
      final upToName = columns.take(at + 1).join(' ').toLowerCase();
      if (upToName.contains('betalare') || upToName.contains('mottagare') || RegExp(r'\bkund\b').hasMatch(upToName)) continue;
      // "Bank: Swedbank AB" in the footer is the seller's bank.
      if (RegExp(r'\bbank\b').hasMatch(upToName)) continue;
      var name = InvoiceParser._clean(columns[at].split('(').first);
      // A cut name at the top ("osT AB") printed whole in the footer
      // ("Rest Lillebror Öst AB").
      final key = fold(name);
      if (key.length >= 3) {
        for (final other in rows) {
          for (final c in other.text.split(RegExp(r'\s{3,}'))) {
            final whole = InvoiceParser._clean(c.split('(').first);
            if (company.hasMatch(whole) && !inSentence(whole) && !isOwn(whole) &&
                fold(whole).length > key.length && fold(whole).endsWith(key)) {
              name = whole;
            }
          }
        }
      }
      return Extracted(name, Confidence.medium, source: r.text);
    }
    // A short skip word counts only as a word of its own: "tel" skips "Tel:",
    // never "Telenor".
    bool skipWord(String n) => InvoiceParser._skipSupplier.any((w) => RegExp(r'^[a-zåäö]{1,4}$').hasMatch(w)
        ? RegExp('(?<![a-zåäö])$w(?![a-zåäö])').hasMatch(n)
        : n.contains(w));
    // A receipt's address block: name, street, "232 37 ARLÖV". The name sits
    // above the street, in the first column; labels and a web page title
    // above it are skipped.
    for (var i = 2; i < top.length; i++) {
      if (!RegExp(r'^\d{3} ?\d{2}\s+[A-ZÅÄÖa-zåäö]').hasMatch(top[i].text.trim())) continue;
      for (var k = i - 2; k >= 0 && k >= i - 4; k--) {
        final name = top[k].text.split(RegExp(r'\s{3,}')).first;
        if (!letters.hasMatch(name) || TextPatterns.amounts(name).isNotEmpty) continue;
        if (skipWord(TextPatterns.normalize(name)) || _closeToOwn(name)) continue;
        return Extracted(InvoiceParser._clean(name), Confidence.low, source: top[k].text);
      }
    }
    for (var i = 0; i < top.length; i++) {
      final r = top[i];
      final n = TextPatterns.normalize(r.text);
      if (skipWord(n)) continue;
      if (RegExp(r'^\W*(kronor|öre)\W*$').hasMatch(n)) continue;
      if (!letters.hasMatch(r.text)) continue;
      if (TextPatterns.amounts(r.text).isNotEmpty) continue;
      if (!letters.hasMatch(InvoiceParser._clean(r.text))) continue;
      // A misread logo ("OKEA") is printed again just below ("IKEA MALMÖ").
      final logo = r.text.trim();
      if (!logo.contains(' ')) {
        for (final next in top.skip(i + 1).take(3)) {
          final word = next.text.trim().split(' ').first;
          if (word != logo && word.length == logo.length &&
              TextPatterns.similarity(word.toLowerCase(), logo.toLowerCase()) >= 0.7) {
            return Extracted(word, Confidence.low, source: next.text);
          }
        }
      }
      return Extracted(InvoiceParser._clean(r.text), Confidence.low, source: r.text);
    }
    return const Extracted.none();
  }

  /// The value after a label on its row; for a label alone, the value at the
  /// start of the next row, or anywhere in it when it matches [below].
  Extracted<String> _labelledValue(List<TextRow> rows, List<String> norm, List<String> labels, RegExp value,
      {RegExp? below, String? fuzzy}) {
    for (var i = 0; i < rows.length; i++) {
      final n = norm[i];
      for (final l in [...labels, ?fuzzy]) {
        if (l == 'ocr' && (n.contains('ocr-nummer') || n.contains('ocr nr'))) continue;
        final at = InvoiceParser._findLabel(rows[i].text, l, fuzzy: l == fuzzy ? fuzzy : null);
        if (at == null) continue;
        final after = rows[i].text.substring(at.end);
        final m = value.firstMatch(after.replaceFirst(RegExp(r'^[\s:.#]*'), ''));
        if (m != null && RegExp(r'\d').hasMatch(m.group(0)!)) {
          return Extracted(m.group(0)!, Confidence.high, source: rows[i].text);
        }
        final column = InvoiceParser._sameColumnBelow(rows, i, at.start, below ?? value);
        if (column != null && RegExp(r'\d').hasMatch(column)) {
          return Extracted(column, Confidence.medium, source: '${rows[i].text} / ${rows[i + 1].text}');
        }
        if (i + 1 < rows.length) {
          final next = value.firstMatch(rows[i + 1].text.trim());
          if (next != null && next.start == 0 && RegExp(r'\d').hasMatch(next.group(0)!)) {
            return Extracted(next.group(0)!, Confidence.low, source: '${rows[i].text} / ${rows[i + 1].text}');
          }
          final anywhere = below?.firstMatch(rows[i + 1].text);
          if (anywhere != null) {
            return Extracted(anywhere.group(0)!, Confidence.low, source: '${rows[i].text} / ${rows[i + 1].text}');
          }
        }
      }
    }
    return const Extracted.none();
  }

  /// The OCR reference: five digits or more after an OCR label, never an
  /// amount ("17396,00") or a bankgiro check line ("1185#41#").
  Extracted<String> _ocrNumber(List<TextRow> rows, List<String> norm) {
    final value = RegExp(r'(?<![\d,.])\d(?: ?\d){4,24}(?![\d]|\s?[,.]\d|\s*#\d)');
    const labels = [
      'ocr-nummer', 'ocr nr', 'ocrnr', 'ocr', 'meddelande anges', 'referensnummer', 'fakturareferens',
    ];
    Extracted<String>? found;
    for (var i = 0; i < rows.length && found == null; i++) {
      final n = norm[i];
      // "… referensnr (OCR) IBAN SE33 8000 …" explains how to pay; the IBAN
      // digits are no OCR number.
      if (n.contains('iban')) continue;
      for (final l in labels) {
        if (l == 'ocr' && (n.contains('ocr-nummer') || n.contains('ocr nr'))) continue;
        final at = InvoiceParser._findLabel(rows[i].text, l);
        if (at == null) continue;
        final m = value.firstMatch(rows[i].text.substring(at.end));
        if (m != null) {
          found = Extracted(m[0]!, Confidence.high, source: rows[i].text);
          break;
        }
        // Under a row of labels: the number in the same column.
        final column = InvoiceParser._sameColumnBelow(rows, i, at.start, value);
        if (column != null) {
          found = Extracted(column, Confidence.medium, source: '${rows[i].text} / ${rows[i + 1].text}');
          break;
        }
        // Alone on its row: the number one or two rows below; a long one there
        // need not be first ("grunden för …   526730297326").
        for (var j = i + 1; j <= i + 2 && j < rows.length; j++) {
          final next = value.firstMatch(rows[j].text);
          if (next == null) continue;
          final digits = next[0]!.replaceAll(' ', '').length;
          if ((j == i + 1 && next.start <= 1) || digits >= 10) {
            found = Extracted(next[0]!, Confidence.low, source: '${rows[i].text} / ${rows[j].text}');
            break;
          }
        }
        if (found != null) break;
      }
    }
    // The slip's code line: "# 4005628761 #".
    if (found == null) {
      for (final r in rows) {
        final m = RegExp(r'(?<!\d)(\d{5,25})\s*#\s').firstMatch(r.text);
        if (m != null) {
          found = Extracted(m[1]!, Confidence.low, source: r.text);
          break;
        }
      }
    }
    if (found == null) return const Extracted.none();
    var digits = found.value!.replaceAll(' ', '');
    // A digit cut off at the edge: the same number printed whole elsewhere.
    for (final r in rows) {
      for (final m in RegExp(r'\d{5,25}').allMatches(r.text.replaceAll(RegExp(r'(?<=\d) (?=\d)'), ''))) {
        final other = m[0]!;
        if (other.length > digits.length && other.length <= digits.length + 2 && other.startsWith(digits)) digits = other;
      }
    }
    return Extracted(digits, found.confidence, source: found.source);
  }
}
