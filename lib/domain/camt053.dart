import 'package:xml/xml.dart';

import 'bank_statement.dart';
import 'dates.dart';
import 'money.dart';

/// Reads a camt.053 file (ISO 20022 account statement, the XML file business banks
/// offer beside CSV). Element names are matched without namespace, so every version
/// reads the same. Only booked SEK entries count; a batch entry is one row, the sum
/// that moved on the account. Throws [FormatException] with a Swedish message.
BankStatement parseCamt053(String xml) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on XmlException {
    throw const FormatException('XML-filen går inte att läsa.');
  }
  final statements = doc.descendantElements.where((e) => e.name.local == 'Stmt').toList();
  if (statements.isEmpty) {
    throw const FormatException('XML-filen är inget kontoutdrag (camt.053).');
  }

  final accounts = {
    for (final s in statements) _text(s, ['Acct', 'Id', 'IBAN']) ?? _text(s, ['Acct', 'Id', 'Othr', 'Id']) ?? '',
  };
  // With several accounts in one file a saldo would mean nothing.
  final oneAccount = accounts.length == 1;

  final rows = <BankRow>[];
  var skipped = 0;
  var foreign = 0;
  var mismatch = false;
  for (final statement in statements) {
    Money? opening;
    Money? closing;
    for (final bal in _all(statement, 'Bal')) {
      final code = _text(bal, ['Tp', 'CdOrPrtry', 'Cd']);
      final amount = _signed(bal);
      if (code == 'OPBD' || code == 'PRCD') opening ??= amount;
      if (code == 'CLBD') closing = amount;
    }

    var saldo = oneAccount ? opening : null;
    final entries = <({String date, String text, Money amount})>[];
    for (final entry in _all(statement, 'Ntry')) {
      final status = _text(entry, ['Sts', 'Cd']) ?? _text(entry, ['Sts']);
      if (status != null && status != 'BOOK') continue;
      final currency = _all(entry, 'Amt').firstOrNull?.getAttribute('Ccy');
      if (currency != null && currency != 'SEK') {
        foreign++;
        continue;
      }
      final amount = _signed(entry);
      final date = _date(entry, 'BookgDt') ?? _date(entry, 'ValDt');
      if (amount == null || date == null) {
        skipped++;
        continue;
      }
      entries.add((date: date, text: _description(entry, amount.isNegative), amount: amount));
    }
    // Oldest first; a stable order keeps the bank's own order within a day.
    final order = List.generate(entries.length, (i) => i)
      ..sort((a, b) {
        final d = entries[a].date.compareTo(entries[b].date);
        return d != 0 ? d : a.compareTo(b);
      });
    for (final i in order) {
      final e = entries[i];
      if (saldo != null) saldo = saldo + e.amount;
      rows.add(BankRow(date: e.date, text: e.text, amount: e.amount, balance: saldo));
    }
    if (saldo != null && closing != null && saldo != closing) mismatch = true;
  }
  if (rows.isEmpty) throw const FormatException('Inga betalningar hittades i filen.');
  // The statements of a file need not come in date order.
  final indexed = List.generate(rows.length, (i) => i)
    ..sort((a, b) {
      final d = rows[a].date.compareTo(rows[b].date);
      return d != 0 ? d : a.compareTo(b);
    });

  return BankStatement([for (final i in indexed) rows[i]], [
    if (skipped > 0) '$skipped ${skipped == 1 ? 'rad' : 'rader'} gick inte att läsa och hoppades över.',
    if (foreign > 0) '$foreign ${foreign == 1 ? 'rad' : 'rader'} i annan valuta än SEK hoppades över.',
    if (!oneAccount) 'Filen innehåller flera konton. Alla läses tillsammans.',
    if (mismatch)
      'Saldot stämmer inte med betalningarna. Filen kan sakna betalningar, så kontrollera att den '
          'omfattar hela perioden.',
  ]);
}

Iterable<XmlElement> _all(XmlElement e, String name) => e.childElements.where((c) => c.name.local == name);

String? _text(XmlElement e, List<String> path) {
  XmlElement? at = e;
  for (final name in path) {
    at = _all(at!, name).firstOrNull;
    if (at == null) return null;
  }
  final s = at!.innerText.trim();
  return s.isEmpty ? null : s;
}

/// The Amt of an entry or a balance, negative for a debit. Read here, not with
/// [Money.parse]: XML amounts have a decimal point and up to five decimals.
Money? _signed(XmlElement e) {
  final m = RegExp(r'^(\d+)(?:\.(\d*))?$').firstMatch(_text(e, ['Amt']) ?? '');
  final side = _text(e, ['CdtDbtInd']);
  if (m == null || (side != 'CRDT' && side != 'DBIT')) return null;
  final ore = int.parse(m[1]!) * 100 + int.parse('${m[2] ?? ''}00'.substring(0, 2));
  return Money(side == 'DBIT' ? -ore : ore);
}

String? _date(XmlElement entry, String name) {
  final raw = _text(entry, [name, 'Dt']) ?? _text(entry, [name, 'DtTm']);
  if (raw == null || raw.length < 10) return null;
  final day = raw.substring(0, 10);
  return SwedishDates.isValidIso(day) ? day : null;
}

/// The other party, the message and the reference, plus the bank's own text.
String _description(XmlElement entry, bool outgoing) {
  final parts = <String>{};
  final info = _text(entry, ['AddtlNtryInf']);
  if (info != null) parts.add(info);
  for (final details in _all(entry, 'NtryDtls').expand((d) => _all(d, 'TxDtls'))) {
    final party = outgoing ? 'Cdtr' : 'Dbtr';
    for (final s in [
      _text(details, ['RltdPties', party, 'Nm']) ?? _text(details, ['RltdPties', party, 'Pty', 'Nm']),
      for (final info in _all(details, 'RmtInf').expand((r) => _all(r, 'Ustrd'))) info.innerText.trim(),
      _text(details, ['RmtInf', 'Strd', 'CdtrRefInf', 'Ref']),
    ]) {
      if (s != null && s.isNotEmpty) parts.add(s);
    }
  }
  // A large batch would make an unreadable row.
  return parts.take(6).join(' · ');
}
