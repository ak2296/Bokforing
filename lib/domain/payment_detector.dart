import 'invoice_parser.dart';
import 'pay_method.dart';
import 'text_patterns.dart';

enum PaymentKind { kvitto, faktura, unknown }

class PaymentDetection {
  final PaymentKind kind;

  /// True for a receipt, or for an invoice stamped as paid.
  final bool paid;
  final Confidence confidence;
  final List<String> reasons;

  /// How the paper says it was paid, when it says: only a suggestion (a card
  /// can be the company's or the owner's own). [methodReason] says why.
  final PayMethod? method;
  final String? methodReason;
  const PaymentDetection(this.kind, this.paid, this.confidence, this.reasons, {this.method, this.methodReason});

  bool get isCertain => kind != PaymentKind.unknown && confidence == Confidence.high;
}

/// Tells a receipt (already paid) from an invoice to pay. Several signals
/// are weighed; the title alone ("Kvitto", "Faktura") never decides.
class PaymentDetector {
  const PaymentDetector();

  static const _receipt = <String, int>{
    'kvitto': 2,
    'kassakvitto': 3,
    'receipt': 2,
    'kontokort': 3,
    'kortbetalning': 3,
    'betalt med': 3,
    'betalat': 2,
    'kontant': 2,
    'swish': 2,
    'mottaget': 3,
    'erhållet': 3,
    'växel': 3,
    'godkänd': 2,
    'godkänt': 2,
    'terminal': 2,
    'kortnr': 2,
    '****': 2,
    'contactless': 2,
    'kontaktlös': 2,
    'kassör': 2,
    'kassa nr': 2,
    'öppet köp': 3,
    'spara kvittot': 3,
    'paid by': 3,
    'card': 1,
    'cash': 2,
    'change': 2,
  };

  static const _invoice = <String, int>{
    'faktura': 2,
    'fakturanummer': 3,
    'fakturanr': 3,
    'fakturadatum': 2,
    'förfallodatum': 4,
    'förfallodag': 4,
    'förfaller': 3,
    'betalas senast': 4,
    'betala senast': 4,
    'bankgiro': 3,
    'plusgiro': 3,
    'ocr': 2,
    'betalningsvillkor': 3,
    'dröjsmålsränta': 3,
    'kundnummer': 1,
    'kundnr': 1,
    'invoice': 2,
    'due date': 4,
    'amount due': 3,
    'payment terms': 3,
  };

  static const possibleStamp = 'möjlig stämpel BETALD';
  static const cashPayment = 'betalningsvillkor Kontant';

  /// A short line of its own that is or nearly is BETALD. Words that really
  /// mean "to pay" are left out.
  static bool isStampRow(String normalized) {
    final n = normalized.trim();
    if (!RegExp(r'^[a-zåäö]{4,8}\W*$').hasMatch(n)) return false;
    final word = n.replaceAll(RegExp(r'\W'), '');
    if (const {'betala', 'betalas', 'belopp', 'detalj', 'detaljer', 'metall'}.contains(word)) return false;
    return TextPatterns.similarity(word, 'betald') >= 0.65 || TextPatterns.similarity(word, 'betalt') >= 0.65;
  }

  /// [paperAspect] is height / width of the paper in the photo, when known.
  /// Thermal receipts are long and narrow; invoices are usually A4 (≈1.41).
  PaymentDetection detect(List<String> rows, {double? paperAspect}) {
    final norm = [for (final r in rows) TextPatterns.normalize(r)];
    final text = norm.join('\n');
    var receipt = 0, invoice = 0;
    final reasons = <String>[];
    for (final e in _receipt.entries) {
      if (text.contains(e.key)) {
        receipt += e.value;
        reasons.add(e.key);
      }
    }
    for (final e in _invoice.entries) {
      if (text.contains(e.key)) {
        invoice += e.value;
        reasons.add(e.key);
      }
    }
    // Time of purchase ("14:32") is typical for receipts.
    if (RegExp(r'\b\d{1,2}:\d{2}\b').hasMatch(text)) receipt += 1;
    if (paperAspect != null) {
      if (paperAspect >= 2.2) {
        receipt += 3;
        reasons.add('smalt kvittopapper');
      } else if (paperAspect >= 1.3 && paperAspect <= 1.55) {
        invoice += 2;
        reasons.add('A4-format');
      }
    }

    // A stamp "BETALD"/"BETALT" on its own line, or a credit note: nothing to pay.
    final stamped = norm.any((n) => RegExp(r'^(betald|betalt|paid)\b\W*$').hasMatch(n));
    final credit = InvoiceParser.isCreditText(norm);
    // Stamps are often crooked and misread ("BEAD"), and payment terms
    // "Kontant" mean paid on delivery: both are only suggestions.
    final maybeStamp = !stamped && norm.any(isStampRow);
    final cashTerms = norm.any((n) => RegExp(r'^(betalningsvillkor\W*)?kontant\W*$').hasMatch(n));
    // "Kontant 706.00": the amount was paid in cash, as on a receipt. So is a
    // paper whose very title is "Kvitto".
    if (norm.any((n) => RegExp(r'^kontant\s+\d[\d\s.,]*(kr|sek)?$').hasMatch(n))) receipt += 3;
    if (norm.take(3).any((n) => n == 'kvitto')) receipt += 3;
    if (maybeStamp) reasons.add(possibleStamp);
    if (cashTerms) reasons.add(cashPayment);

    // This paper itself says it is paid, even with bankgiro and OCR printed on
    // it: "Kontantnota", "Betald med kort". The same supplier can send a
    // faktura next time, so a word like "Köpnota" decides nothing.
    // So is a card receipt for "Betalning av faktura": the invoice was paid at
    // the counter.
    final cardSlip = RegExp(r'kortnr|\*{4}|godkänd|terminal|kontaktlös|contactless').hasMatch(text);
    final statedPaid = RegExp(r'kontantnota|betal(?:[dt]|ning) med (kort|kontant|swish)').hasMatch(text) ||
        (text.contains('betalning av faktura') && cardSlip);
    if (statedPaid) reasons.add('betalt enligt pappret');

    // Cash ("Kontantnota", "Kontant 706,00", change given) or a card slip.
    PayMethod? method;
    String? methodReason;
    // Also read without the dots: "VAXEL".
    final change = RegExp(r'v[äa]xel').hasMatch(text);
    // "Betalning med kort" on a kontantnota: paid at the counter, by card. A kontantnota
    // only says that it was paid there.
    final saysCard = RegExp(r'betal(?:[dt]|ning) med (kort|swish)').hasMatch(text);
    final cashPaid = (!saysCard && RegExp(r'kontantnota').hasMatch(text)) ||
        RegExp(r'betal(?:[dt]|ning) med kontant').hasMatch(text) ||
        norm.any((n) => RegExp(r'^kontant\s+\d[\d\s.,]*(kr|sek)?$').hasMatch(n)) ||
        // "Mottaget Kontant 4960,00" / "Åter Kontant -6,00", also with the first letters
        // lost on a creased receipt: "tottaget Kontant", "ter Kontant".
        norm.any((n) => RegExp(r'(^|\s)(\w*ttaget|å?ter|ater|tillbaka)\s+kontant\b').hasMatch(n)) ||
        (change && (text.contains('mottaget') || text.contains('kontant')));
    final cardPaid = cardSlip ||
        saysCard ||
        RegExp(r'kortbetalning|kontokort|bankkort|kortköp|mastercard|maestro').hasMatch(text);
    // Payment terms "Kontant" on a row of their own (the amount can sit on the
    // line above it) also mean the paper was paid in cash.
    if (cashPaid || (cashTerms && !cardPaid)) {
      method = PayMethod.cash;
      methodReason = change
          ? 'kvittot säger "Kontant" och visar växel'
          : cashPaid
              ? 'kvittot säger "Kontant"'
              : 'betalningsvillkoret är "Kontant"';
    } else if (cardPaid) {
      method = PayMethod.bank;
      methodReason = 'kvittot visar kortbetalning';
    }

    final margin = (receipt - invoice).abs();
    final kind = statedPaid
        ? PaymentKind.kvitto
        : margin < 3
            ? PaymentKind.unknown
            : receipt > invoice
                ? PaymentKind.kvitto
                : PaymentKind.faktura;
    final paid = kind == PaymentKind.kvitto || stamped || credit || maybeStamp || cashTerms;
    final confidence = statedPaid
        ? Confidence.high
        : maybeStamp || cashTerms
        ? Confidence.medium
        : stamped || credit
        ? Confidence.high
        : margin >= 5
            ? Confidence.high
            : margin >= 3
                ? Confidence.medium
                : Confidence.low;
    if (stamped) reasons.add('stämpel BETALD');
    return PaymentDetection(
        stamped && kind == PaymentKind.unknown ? PaymentKind.faktura : kind, paid, confidence, reasons,
        method: method, methodReason: methodReason);
  }
}
