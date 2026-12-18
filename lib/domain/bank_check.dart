import 'dart:convert';

import 'bank_match.dart';
import 'bank_statement.dart';
import 'dates.dart';
import 'models.dart';
import 'money.dart';

/// What one bank file said about one run of Z-report days, one invoice or one game
/// settlement: found or not, and in plain Swedish why not. Kept after the file is closed so
/// the answer can be read again on Försäljning and on Utgifter. Only the app's own figures,
/// the answer and a short reason are kept, never the rows of the file.
class ZCheckLine {
  final List<String> days;
  final Money expected;
  final bool matched;
  final bool pending;
  final String? depositDate;
  final Money fee;
  final String note;
  const ZCheckLine(this.days, this.expected, this.matched, this.pending, this.depositDate, this.fee, this.note);

  Map<String, dynamic> toJson() => {
        'd': days,
        'e': expected.ore,
        'm': matched,
        'p': pending,
        'dd': depositDate,
        'f': fee.ore,
        'n': note,
      };
  factory ZCheckLine.fromJson(Map j) => ZCheckLine(
        [for (final d in (j['d'] as List? ?? [])) '$d'],
        Money((j['e'] as num?)?.toInt() ?? 0),
        j['m'] == true,
        j['p'] == true,
        j['dd'] as String?,
        Money((j['f'] as num?)?.toInt() ?? 0),
        '${j['n'] ?? ''}',
      );
}

class InvoiceCheckLine {
  final int id;
  final String supplier;
  final String date;
  final Money total;
  final bool found;
  final String note;
  const InvoiceCheckLine(this.id, this.supplier, this.date, this.total, this.found, this.note);

  Map<String, dynamic> toJson() => {'i': id, 's': supplier, 'd': date, 't': total.ore, 'f': found, 'n': note};
  factory InvoiceCheckLine.fromJson(Map j) => InvoiceCheckLine(
        (j['i'] as num?)?.toInt() ?? 0,
        '${j['s'] ?? ''}',
        '${j['d'] ?? ''}',
        Money((j['t'] as num?)?.toInt() ?? 0),
        j['f'] == true,
        '${j['n'] ?? ''}',
      );
}

class GameCheckLine {
  final String title;
  final String settleDate;
  final Money settlement;
  final bool found;
  final String note;
  const GameCheckLine(this.title, this.settleDate, this.settlement, this.found, this.note);

  Map<String, dynamic> toJson() => {'t': title, 'd': settleDate, 's': settlement.ore, 'f': found, 'n': note};
  factory GameCheckLine.fromJson(Map j) => GameCheckLine(
        '${j['t'] ?? ''}',
        '${j['d'] ?? ''}',
        Money((j['s'] as num?)?.toInt() ?? 0),
        j['f'] == true,
        '${j['n'] ?? ''}',
      );
}

class BankCheckResult {
  /// When the file was read and the first and last day it covers.
  final String readAt;
  final String from;
  final String to;
  final List<ZCheckLine> z;
  final List<InvoiceCheckLine> invoices;
  final List<GameCheckLine> games;
  const BankCheckResult({required this.readAt, required this.from, required this.to, this.z = const [], this.invoices = const [], this.games = const []});

  bool get isEmpty => z.isEmpty && invoices.isEmpty && games.isEmpty;

  /// Something was looked for and none of it is in the file: most likely the wrong
  /// account or bank file, so the answer is shown but not kept.
  bool get nothingFound =>
      (z.any((l) => !l.pending) || invoices.isNotEmpty || games.isNotEmpty) &&
      !z.any((l) => l.matched) &&
      !invoices.any((l) => l.found) &&
      !games.any((l) => l.found);

  String toJson() => _encode({
        'at': readAt,
        'from': from,
        'to': to,
        'z': [for (final l in z) l.toJson()],
        'i': [for (final l in invoices) l.toJson()],
        'g': [for (final l in games) l.toJson()],
      });

  static BankCheckResult? fromJson(Map j) {
    try {
      return BankCheckResult(
        readAt: '${j['at'] ?? ''}',
        from: '${j['from'] ?? ''}',
        to: '${j['to'] ?? ''}',
        z: [for (final l in (j['z'] as List? ?? [])) ZCheckLine.fromJson(l as Map)],
        invoices: [for (final l in (j['i'] as List? ?? [])) InvoiceCheckLine.fromJson(l as Map)],
        games: [for (final l in (j['g'] as List? ?? [])) GameCheckLine.fromJson(l as Map)],
      );
    } catch (_) {
      return null;
    }
  }
}

String _encode(Object o) => jsonEncode(o);

/// The reasons: what was looked for and what the file had instead. Pure functions of the
/// registered figures and the file's rows, so they can be tested.
class BankCheckNotes {
  const BankCheckNotes._();

  static String _kr(Money m) => m.format(compact: true);

  static String _day(String iso) => SwedishDates.mediumDay(iso);

  /// Why a run of Z-report days has no deposit in the file.
  static String z(ZBankLine l, List<BankRow> rows, {required String fileFrom, required String fileTo}) {
    if (l.matched) return '';
    final first = l.days.first, last = l.days.last;
    final lastDay0 = SwedishDates.parseIso(l.days.last)!;
    if (fileTo.compareTo(SwedishDates.iso(lastDay0.add(const Duration(days: ZBankMatcher.waitDays)))) < 0) {
      return 'Bankfilen slutar ${_day(fileTo)}. Kortbolaget betalar ut några dagar efter försäljningen, så insättningen kommer efter det. Läs in nästa bankfil så stäms dagarna av, eller godkänn dem här.';
    }
    if (l.pending) return 'Dagarna är för nya: kortinsättningen kommer några dagar efter försäljningen.';
    final want = 'Z-rapporten säger ${_kr(l.expected)} på kort och Swish';
    final lastDay = SwedishDates.parseIso(last)!;
    final end = SwedishDates.iso(lastDay.add(const Duration(days: 14)));
    final deposits = [for (final r in rows) if (r.amount > Money.zero && r.date.compareTo(first) >= 0) r];
    if (deposits.isEmpty) return '$want. Inga insättningar alls i filen från ${_day(first)}.';
    final near = [for (final d in deposits) if (d.date.compareTo(end) <= 0) d]
      ..sort((a, b) => (a.amount - l.expected).abs().ore.compareTo((b.amount - l.expected).abs().ore));
    if (near.isEmpty) return '$want. Ingen insättning mellan ${_day(first)} och ${_day(end)}.';
    final d = near.first;
    if (d.amount > l.expected) {
      return '$want. Närmaste insättning, ${_day(d.date)}, är ${_kr(d.amount)}: högre än Z-rapporten. Kontrollera kortbeloppet i Z-rapporten.';
    }
    final pct = l.expected.ore == 0 ? 0.0 : (l.expected.ore - d.amount.ore) * 100 / l.expected.ore;
    if (pct <= ZBankMatcher.maxFee * 100) {
      return '$want. Närmaste insättning, ${_day(d.date)}, är ${_kr(d.amount)}, men den hör till andra dagar.';
    }
    return '$want. Närmaste insättning, ${_day(d.date)}, är ${_kr(d.amount)}: ${pct.toStringAsFixed(1).replaceAll('.', ',')} % lägre. Avgiften får vara högst ${(ZBankMatcher.maxFee * 100).round()} %. '
        'Kontrollera kortbeloppet i Z-rapporten, eller om flera dagar betalades ut tillsammans.';
  }

  /// Why a receipt or invoice paid from the bank or by card has no payment in the file.
  static String invoice(Invoice i, List<BankRow> rows, {required String fileFrom, required String fileTo, Set<int> usedRows = const {}}) {
    final want = i.bankPart;
    final paid = i.paidDate ?? i.invoiceDate;
    final same = [for (var n = 0; n < rows.length; n++) if (rows[n].amount == -want) (n, rows[n])];
    if (same.isNotEmpty) {
      final r = same.first.$2;
      final free = same.where((e) => !usedRows.contains(e.$1));
      if (free.isEmpty) return 'En utbetalning på exakt ${_kr(want)} finns, ${_day(r.date)}, men den hör redan till ett annat kvitto.';
      return 'En utbetalning på exakt ${_kr(want)} finns, ${_day(r.date)}, men betaldatum $paid ligger för långt från den (högst en vecka före och tio dagar efter).';
    }
    final out = [for (final r in rows) if (r.amount.isNegative) r]
      ..sort((a, b) => ((-a.amount) - want).abs().ore.compareTo(((-b.amount) - want).abs().ore));
    if (out.isEmpty) return 'Inga utbetalningar alls i filen (${_day(fileFrom)} – ${_day(fileTo)}).';
    final n = out.first;
    return 'Ingen utbetalning på exakt ${_kr(want)}. Närmast är ${_kr(-n.amount)}, ${_day(n.date)}. Kontrollera summan på kvittot.';
  }

  /// Why a Svenska Spel settlement has no payment in the file.
  static String game(OnlineSale g, List<BankRow> rows) {
    final s = g.settlement;
    if (s == null) return '';
    final near = [for (final r in rows) if ((r.amount.isNegative == s.isNegative)) r]
      ..sort((a, b) => (a.amount - s).abs().ore.compareTo((b.amount - s).abs().ore));
    if (near.isEmpty) return 'Ingen ${s.isNegative ? 'utbetalning' : 'insättning'} i filen.';
    final n = near.first;
    return 'Letade efter ${_kr(s)} inom tre dagar från ${_day(g.settleDate!)}. Närmast är ${_kr(n.amount)}, ${_day(n.date)}.';
  }
}
