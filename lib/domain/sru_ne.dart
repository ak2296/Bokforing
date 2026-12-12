// Inkomstdeklaration for an enskild firma: the NE attachment as SRU files
// (INFO.SRU and BLANKETTER.SRU), the format Skatteverket's file transfer takes.
// Field codes from Skatteverket's field table NE_SKV2161 for 2026P4.
import 'dart:convert';
import 'dart:typed_data';

import 'agi.dart';
import 'ledger.dart';
import 'money.dart';

/// Where the file says the sender is. The postnummer and postort are required.
class SruSender {
  final String name;
  final String address;
  final String postnummer;
  final String postort;
  final AgiContact contact;
  const SruSender({required this.name, this.address = '', required this.postnummer, required this.postort, this.contact = const AgiContact()});

  /// Postnummer and postort from an address typed as one line ("Storgatan 1, 123 45 Stad").
  static (String, String)? parsePost(String address) {
    final m = RegExp(r'(\d{3})\s?(\d{2})\s+([^\d,;]+?)\s*$').firstMatch(address.trim());
    return m == null ? null : ('${m.group(1)}${m.group(2)}', m.group(3)!.trim());
  }
}

/// The figures of NE that the bookkeeping gives: the result of the business for the
/// financial year, as the numbers of the form, in whole kronor.
class NeDraft {
  final String idNumber;
  final String name;

  /// ISO dates of the financial year.
  final String from;
  final String to;

  /// R1 momspliktiga intäkter, R2 momsfria intäkter.
  final int r1, r2;

  /// R5 varor, material och tjänster; R6 övriga externa kostnader; R7 anställd personal;
  /// R8 räntekostnader; R9 and R10 avskrivningar.
  final int r5, r6, r7, r8, r9, r10;
  const NeDraft({
    required this.idNumber,
    required this.name,
    required this.from,
    required this.to,
    required this.r1,
    required this.r2,
    required this.r5,
    required this.r6,
    required this.r7,
    required this.r8,
    required this.r9,
    required this.r10,
  });

  /// R11 and R12: the bookkept result.
  int get result => r1 + r2 - (r5 + r6 + r7 + r8 + r9 + r10);

  /// The income year for the blankett's name, 2026P4 for the year ending in 2026.
  String get blankett => 'NE-${to.substring(0, 4)}P4';

  factory NeDraft.fromLedger(Ledger l, {required String idNumber, required String name, required String from, required String to}) {
    int sum(bool Function(int) test, {bool credit = false}) {
      var s = Money.zero;
      for (final a in l.accounts) {
        if (test(a.number)) s += credit ? -a.balance : a.balance;
      }
      return s.roundedToKr().ore ~/ 100;
    }

    return NeDraft(
      idNumber: idNumber,
      name: name,
      from: from,
      to: to,
      r1: sum((n) => n >= 3000 && n < 4000 && n != 3004 && n != 3740, credit: true),
      r2: sum((n) => n == 3004 || n == 3740, credit: true),
      r5: sum((n) => n >= 4000 && n < 5000),
      r6: sum((n) => n >= 5000 && n < 7000),
      r7: sum((n) => n >= 7000 && n < 7700),
      r9: sum((n) => n >= 7700 && n < 7800),
      r10: sum((n) => n >= 7800 && n < 7900),
      r8: sum((n) => n >= 8000 && n < 9000),
    );
  }

  String? get problem {
    if (!RegExp(r'^\d{12}$').hasMatch(idNumber)) return 'Personnumret saknas eller är fel.';
    return null;
  }
}

class SruFiles {
  final String info;
  final String blanketter;
  const SruFiles(this.info, this.blanketter);

  Uint8List get infoBytes => _latin1(info);
  Uint8List get blanketterBytes => _latin1(blanketter);

  static Uint8List _latin1(String s) => Uint8List.fromList(latin1.encode(s.replaceAll(RegExp(r'[^\x00-\xFF]'), '?')));

  /// The two files for [d]. [created] is when they are made.
  static SruFiles ne(NeDraft d, SruSender sender, DateTime created) {
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${created.year}${two(created.month)}${two(created.day)}';
    final time = '${two(created.hour)}${two(created.minute)}${two(created.second)}';
    String t(String s) => s.replaceAll(RegExp(r'[#\r\n]'), ' ').trim();
    String d8(String iso) => iso.replaceAll('-', '');
    final info = [
      '#DATABESKRIVNING_START',
      '#PRODUKT SRU',
      '#SKAPAD $date $time',
      '#PROGRAM Quee 1',
      '#FILNAMN BLANKETTER.SRU',
      '#DATABESKRIVNING_SLUT',
      '#MEDIELEV_START',
      '#ORGNR ${d.idNumber}',
      '#NAMN ${t(sender.name)}',
      if (sender.address.trim().isNotEmpty) '#ADRESS ${t(sender.address)}',
      '#POSTNR ${sender.postnummer}',
      '#POSTORT ${t(sender.postort)}',
      if (sender.contact.name.trim().isNotEmpty) '#KONTAKT ${t(sender.contact.name)}',
      if (sender.contact.email.contains('@')) '#EMAIL ${t(sender.contact.email)}',
      if (sender.contact.phone.trim().isNotEmpty) '#TELEFON ${t(sender.contact.phone)}',
      '#MEDIELEV_SLUT',
    ];
    final fields = <(int, int)>[
      (7400, d.r1),
      (7401, d.r2),
      (7500, d.r5),
      (7501, d.r6),
      (7502, d.r7),
      (7503, d.r8),
      (7504, d.r9),
      (7505, d.r10),
      (7440, d.result),
      (7600, d.result),
      // No adjustments are made here, so the result before them is the surplus or deficit.
      if (d.result >= 0) (7630, d.result) else (7730, -d.result),
    ];
    final blanketter = [
      '#BLANKETT ${d.blankett}',
      '#IDENTITET ${d.idNumber} $date $time',
      '#NAMN ${t(d.name)}',
      '#UPPGIFT 7011 ${d8(d.from)}',
      '#UPPGIFT 7012 ${d8(d.to)}',
      for (final (code, v) in fields)
        if (v != 0) '#UPPGIFT $code $v',
      '#BLANKETTSLUT',
      '#FIL_SLUT',
    ];
    return SruFiles('${info.join('\r\n')}\r\n', '${blanketter.join('\r\n')}\r\n');
  }
}
