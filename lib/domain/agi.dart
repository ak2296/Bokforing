// Arbetsgivardeklaration på individnivå (AGI): the month's withheld tax and
// arbetsgivaravgifter, and the XML file Skatteverket's e-service takes.
// Format: teknisk beskrivning 1.1.18, XML schema 1.1.
import 'dart:convert';
import 'dart:typed_data';

import 'models.dart';
import 'money.dart';

/// Twelve digits (century first) from what a payslip carries, or null. A
/// ten-digit number gets the century that makes it a past year; "+" means the
/// person has turned 100.
String? personnummer12(String raw, int year) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12) return digits;
  if (digits.length != 10) return null;
  final yy = int.parse(digits.substring(0, 2));
  var born = year - year % 100 + yy;
  if (born > year) born -= 100;
  if (raw.contains('+')) born -= 100;
  return '${born ~/ 100}$digits';
}

/// The employer's id as Skatteverket wants it: "16" before an organisation
/// number; a sole trader's own personnummer gets its century.
String? employerId(String orgNumber, int year) {
  final digits = orgNumber.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12) return digits;
  if (digits.length != 10) return null;
  // An organisation number has 2 or more as its third digit, a month never.
  return int.parse(digits[2]) >= 2 ? '16$digits' : personnummer12(digits, year);
}

/// The arbetsgivaravgift on [gross] paid in [year]-[month] to a person born
/// [birthYear]. Rates of 2026 and 2027.
Money employerFee(Money gross, {required int birthYear, required int year, required int month}) {
  if (birthYear <= 1937) return Money.zero;
  // 67 or more at the start of the year: only the pension fee.
  if (birthYear <= year - 68) return Money(gross.ore * 1021 ~/ 10000);
  // Temporary cut, April 2026 to September 2027: 18 to 22 at the start of the
  // year, on the first 25 000 kr of the month.
  final inTime = (year == 2026 && month >= 4) || (year == 2027 && month <= 9);
  if (inTime && birthYear >= year - 23 && birthYear <= year - 19) {
    final low = gross.ore < 2500000 ? gross.ore : 2500000;
    return Money((low * 2081 + (gross.ore - low) * 3142) ~/ 10000);
  }
  return Money(gross.ore * 3142 ~/ 10000);
}

/// One person's month.
class AgiPerson {
  final String name;

  /// Twelve digits, or null when the payslips have no usable personnummer.
  final String? id;
  final Money gross;
  final Money tax;

  /// The fee Quee works out, and the sum printed on the payslips.
  final Money fee;
  final Money printedFee;

  const AgiPerson({required this.name, required this.id, required this.gross, required this.tax, required this.fee, required this.printedFee});

  /// The paper says something else than the rates give (more than a krona).
  bool get feeDiffers => printedFee.ore > 0 && (printedFee.ore - fee.ore).abs() > 100;
}

class AgiContact {
  final String name;
  final String phone;
  final String email;
  const AgiContact({this.name = '', this.phone = '', this.email = ''});

  bool get complete => name.trim().isNotEmpty && phone.trim().isNotEmpty && email.trim().contains('@');
}

class AgiReturn {
  final int year;
  final int month;
  final List<AgiPerson> persons;
  const AgiReturn(this.year, this.month, this.persons);

  /// The payslips paid out in the month, added up per person.
  factory AgiReturn.fromPayslips(int year, int month, List<Payslip> slips) {
    final byPerson = <String, List<Payslip>>{};
    for (final s in slips) {
      final key = personnummer12(s.personnummer, year) ?? 'namn:${s.employeeName.trim().toLowerCase()}';
      byPerson.putIfAbsent(key, () => []).add(s);
    }
    Money sum(List<Payslip> l, Money Function(Payslip) f) => Money(l.fold(0, (a, s) => a + f(s).ore));
    final persons = [
      for (final e in byPerson.entries)
        () {
          final id = e.key.startsWith('namn:') ? null : e.key;
          final gross = sum(e.value, (s) => s.gross);
          final printed = sum(e.value, (s) => s.employerFee);
          return AgiPerson(
            name: e.value.first.employeeName,
            id: id,
            gross: gross,
            tax: sum(e.value, (s) => s.tax),
            fee: id == null ? printed : employerFee(gross, birthYear: int.parse(id.substring(0, 4)), year: year, month: month),
            printedFee: printed,
          );
        }(),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return AgiReturn(year, month, persons);
  }

  String get period => '$year${month.toString().padLeft(2, '0')}';
  String get fileName => 'arbetsgivardeklaration_$period.xml';

  /// Whole kronor, öre dropped, as Skatteverket counts.
  int get totalTax => persons.fold(0, (a, p) => a + p.tax.ore ~/ 100);
  int get totalFee => persons.fold(0, (a, p) => a + p.fee.ore) ~/ 100;
  int get toPay => totalTax + totalFee;

  /// Rates are only known for 2026 and 2027.
  bool get knownYear => year == 2026 || year == 2027;

  /// The 12th of the month after, the 17th in January and August, moved past a
  /// weekend. For a turnover up to 40 million kronor; holidays are not counted.
  DateTime get dueDate {
    final first = DateTime(year, month + 1);
    var d = DateTime(first.year, first.month, first.month == 1 || first.month == 8 ? 17 : 12);
    while (d.weekday > DateTime.friday) {
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return d;
  }

  /// [numbers] gives each personnummer its specifikationsnummer. It must stay
  /// the same for a person and month, so a corrected file replaces the first.
  String toXml({required String employer, required AgiContact contact, required Map<String, int> numbers, required DateTime created}) {
    assert(persons.every((p) => p.id != null));
    String t(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s.trim());
    final head = '''    <agd:Arendeinformation>
      <agd:Arendeagare>$employer</agd:Arendeagare>
      <agd:Period>$period</agd:Period>
    </agd:Arendeinformation>''';
    String form(String body) => '''
  <agd:Blankett>
$head
    <agd:Blankettinnehall>
$body
    </agd:Blankettinnehall>
  </agd:Blankett>''';
    final hu = form('''      <agd:HU>
        <agd:ArbetsgivareHUGROUP>
          <agd:AgRegistreradId faltkod="201">$employer</agd:AgRegistreradId>
        </agd:ArbetsgivareHUGROUP>
        <agd:RedovisningsPeriod faltkod="006">$period</agd:RedovisningsPeriod>
        <agd:SummaArbAvgSlf faltkod="487">$totalFee</agd:SummaArbAvgSlf>
        <agd:SummaSkatteavdr faltkod="497">$totalTax</agd:SummaSkatteavdr>
      </agd:HU>''');
    final ius = persons.map((p) {
      final old = int.parse(p.id!.substring(0, 4)) <= 1937;
      final pay = old
          ? '<agd:KontantErsattningEjUlagSA faltkod="131">${p.gross.ore ~/ 100}</agd:KontantErsattningEjUlagSA>'
          : '<agd:KontantErsattningUlagAG faltkod="011">${p.gross.ore ~/ 100}</agd:KontantErsattningUlagAG>';
      return form('''      <agd:IU>
        <agd:ArbetsgivareIUGROUP>
          <agd:AgRegistreradId faltkod="201">$employer</agd:AgRegistreradId>
        </agd:ArbetsgivareIUGROUP>
        <agd:BetalningsmottagareIUGROUP>
          <agd:BetalningsmottagareIDChoice>
            <agd:BetalningsmottagarId faltkod="215">${p.id}</agd:BetalningsmottagarId>
          </agd:BetalningsmottagareIDChoice>
        </agd:BetalningsmottagareIUGROUP>
        <agd:RedovisningsPeriod faltkod="006">$period</agd:RedovisningsPeriod>
        <agd:Specifikationsnummer faltkod="570">${numbers[p.id]!.toString().padLeft(3, '0')}</agd:Specifikationsnummer>
        $pay
        <agd:AvdrPrelSkatt faltkod="001">${p.tax.ore ~/ 100}</agd:AvdrPrelSkatt>
      </agd:IU>''');
    }).join();
    final person = '''      <agd:Namn>${t(contact.name)}</agd:Namn>
      <agd:Telefon>${t(contact.phone)}</agd:Telefon>
      <agd:Epostadress>${t(contact.email)}</agd:Epostadress>''';
    return '''<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<Skatteverket omrade="Arbetsgivardeklaration" xmlns="http://xmls.skatteverket.se/se/skatteverket/da/instans/schema/1.1" xmlns:agd="http://xmls.skatteverket.se/se/skatteverket/da/komponent/schema/1.1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://xmls.skatteverket.se/se/skatteverket/da/instans/schema/1.1 http://xmls.skatteverket.se/se/skatteverket/da/arbetsgivardeklaration/arbetsgivardeklaration_1.1.xsd">
  <agd:Avsandare>
    <agd:Programnamn>Quee</agd:Programnamn>
    <agd:Organisationsnummer>$employer</agd:Organisationsnummer>
    <agd:TekniskKontaktperson>
$person
    </agd:TekniskKontaktperson>
    <agd:Skapad>${created.toIso8601String().substring(0, 19)}</agd:Skapad>
  </agd:Avsandare>
  <agd:Blankettgemensamt>
    <agd:Arbetsgivare>
      <agd:AgRegistreradId>$employer</agd:AgRegistreradId>
      <agd:Kontaktperson>
$person
      </agd:Kontaktperson>
    </agd:Arbetsgivare>
  </agd:Blankettgemensamt>$hu$ius
</Skatteverket>
''';
  }

  Uint8List toBytes({required String employer, required AgiContact contact, required Map<String, int> numbers, required DateTime created}) =>
      Uint8List.fromList(utf8.encode(toXml(employer: employer, contact: contact, numbers: numbers, created: created)));
}

/// The checks before an arbetsgivardeklaration goes in: each with whether it holds,
/// and a hint for the ones that do not.
class AgiChecks {
  final List<(String, bool)> list;
  final Map<String, String> hints;
  const AgiChecks(this.list, this.hints);

  /// [months] are the months of the period that have lönebesked; [before] is
  /// each month's persons by personnummer (also the month before the period), to
  /// find someone who was paid last month and not this one.
  factory AgiChecks.of({
    required List<AgiReturn> months,
    required Map<String, Set<String>> before,
    required bool periodOver,
    required bool orgOk,
    required AgiContact contact,
    required DateTime today,
  }) {
    final noId = [for (final m in months) for (final p in m.persons) if (p.id == null) p.name];
    final differs = [for (final m in months) for (final p in m.persons) if (p.feeDiffers) p.name];
    final gone = <String>[];
    for (final m in months) {
      final end = DateTime(m.year, m.month + 1, 0);
      if (!end.isBefore(DateTime(today.year, today.month, today.day))) continue;
      final prev = DateTime(m.year, m.month - 1, 1);
      final was = before['${prev.year}-${prev.month}'] ?? const <String>{};
      final now = {for (final p in m.persons) if (p.id != null) p.id!};
      gone.addAll(was.difference(now).map((id) => id));
    }
    return AgiChecks([
      ('Perioden är slut', periodOver),
      ('Personnummer finns för alla', noId.isEmpty),
      ('Alla som fick lön förra månaden finns med', gone.isEmpty),
      ('Arbetsgivaravgiften stämmer med beräkningen', differs.isEmpty),
      ('Företagets organisationsnummer är ifyllt', orgOk),
      ('Kontaktperson är ifylld', contact.complete),
    ], {
      'Perioden är slut': 'Filen lämnas efter att månaden har gått.',
      'Personnummer finns för alla': noId.isEmpty ? '' : 'Saknas för ${noId.join(', ')}. Öppna lönebeskedet och fyll i det.',
      'Alla som fick lön förra månaden finns med': 'Någon som fick lön förra månaden saknas. Skanna lönebeskedet, eller strunta i det om personen har slutat.',
      'Arbetsgivaravgiften stämmer med beräkningen': differs.isEmpty ? '' : 'Pappret och Quee räknar olika för ${differs.join(', ')}. Filen följer Quees siffra.',
      'Företagets organisationsnummer är ifyllt': 'Fyll i det under Inställningar, företagskortet.',
      'Kontaktperson är ifylld': 'Skatteverket kräver namn, telefon och e-post. Fyll i dem under Kontaktperson.',
    });
  }
}
