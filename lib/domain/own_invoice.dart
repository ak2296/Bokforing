/// Tells an invoice the owner sent (income) from one they got (a cost), and finds the
/// customer on it. Only a guess: the owner is always asked before anything is booked.
library;

final _buyer = RegExp(r'^\W*(faktureras till|faktureringsadress|fakturamottagare|fakturera till|kund|köpare|beställare)\b\s*[:.]?\s*(.*)$',
    caseSensitive: false);
final _name = RegExp(r'[A-Za-zÅÄÖåäö]{2,}');
String _squeeze(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-zåäö0-9]'), '');

/// The names printed after a buyer label: on the same line, else on the next one.
Iterable<(String, List<String>)> _buyerBlocks(List<String> lines) sync* {
  for (var i = 0; i < lines.length; i++) {
    final m = _buyer.firstMatch(lines[i].trim());
    if (m == null) continue;
    var first = m.group(2)!.trim();
    // "Kund nr 12" or "Kund-ID" is a number, not the customer.
    if (RegExp(r'^[-\s]*(nr|nummer|id)\b', caseSensitive: false).hasMatch(first)) continue;
    final rest = lines.skip(i + 1).take(3).map((l) => l.trim()).toList();
    if (!_name.hasMatch(first) && rest.isNotEmpty) first = rest.first;
    yield (first, [first, ...rest]);
  }
}

/// The owner's organisation number (also inside the momsreg.nr) is printed, and the owner
/// is not in the buyer's block, where a supplier prints their customer's details.
bool looksOwnInvoice(String text, {required String orgNumber, required Iterable<String> ownNames}) {
  final org = orgNumber.replaceAll(RegExp(r'\D'), '');
  // A card company's fee statement prints the owner's number too.
  if (org.length < 10 || _squeeze(text).contains('grandtotalfees')) return false;
  final lines = text.split('\n');
  if (!lines.any((l) => l.replaceAll(RegExp(r'[\s\-–]'), '').contains(org))) return false;
  final own = [for (final n in ownNames) if (_squeeze(n).length >= 3) _squeeze(n)];
  return !_buyerBlocks(lines).any((b) => b.$2.any((l) => own.any(_squeeze(l).contains)));
}

/// A supplier the owner has booked a cost from is named on the paper, outside the
/// buyer's block: it is their paper, not the owner's sale. The whole saved name must
/// be there, so a product line with a brand in it does not count.
bool namesKnownSupplier(String text, {required Iterable<String> suppliers, required Iterable<String> ownNames}) {
  final own = [for (final n in ownNames) if (_squeeze(n).length >= 3) _squeeze(n)];
  final lines = text.split('\n');
  final buyer = [for (final b in _buyerBlocks(lines)) _squeeze(b.$1)];
  final all = _squeeze(text);
  return suppliers.map(_squeeze).any((s) =>
      s.length >= 4 && all.contains(s) && !own.any(s.contains) && !buyer.any((b) => b.contains(s)));
}

/// The customer on an own invoice: the name after a buyer label.
String? customerOn(String text, {required Iterable<String> ownNames}) {
  final own = [for (final n in ownNames) if (_squeeze(n).length >= 3) _squeeze(n)];
  for (final (first, _) in _buyerBlocks(text.split('\n'))) {
    if (_name.hasMatch(first) && !own.any(_squeeze(first).contains)) return first;
  }
  return null;
}
