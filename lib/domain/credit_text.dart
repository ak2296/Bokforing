/// What shops and suppliers call a document that gives money and VAT back:
/// a kreditnota, but also a return invoice or return receipt. Matched as whole
/// words, so "Rabatter & Krediteringar" or "Returadress" is no return.
const creditWords = [
  'kreditnota', 'kreditnotan', 'kredit nota', 'kreditfaktura', 'kreditfakturan', 'kredit faktura',
  'kreditkvitto', 'kredit kvitto', 'kreditering',
  'returfaktura', 'retur faktura', 'returnota', 'retur nota', 'returkvitto', 'retur kvitto', 'returbevis',
  'varuretur', 'varu retur', 'återköpskvitto',
  'rättelsefaktura', 'korrigeringsfaktura', 'avdragsnota', 'gutschrift',
  'credit note', 'creditnota', 'credit memo', 'credit invoice', 'return invoice', 'return receipt', 'refund receipt',
];

/// A row that is only the word "retur" (or "kredit") is the title of a return paper.
final _creditTitle = RegExp(r'^(retur|kredit|returnerad|returnerade varor)\W*$');

/// True when the normalised rows of a paper say it is a return or credit.
bool isCreditText(Iterable<String> norm) => norm.any((n) =>
    _creditTitle.hasMatch(n.trim()) || creditWords.any((w) => RegExp('(?<![a-zåäö])$w(?![a-zåäö])').hasMatch(n)));
