import 'models.dart';

/// The employees on earlier lönebesked, one per person, by name: the latest
/// payslip of each, with anställningsnummer and address kept from older ones.
List<Payslip> payslipPeople(List<Payslip> oldestFirst) {
  String digits(Payslip p) {
    final d = p.personnummer.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  String name(Payslip p) => p.employeeName.trim().toLowerCase();
  // A scan without a personnummer belongs to the person of that name who has one.
  final byName = {
    for (final p in oldestFirst)
      if (digits(p).isNotEmpty) name(p): digits(p),
  };
  final people = <String, Payslip>{};
  for (final p in oldestFirst) {
    if (name(p).isEmpty) continue;
    final key = digits(p).isNotEmpty ? digits(p) : byName[name(p)] ?? name(p);
    final before = people[key];
    people[key] = Payslip(
      payoutDate: p.payoutDate,
      employeeName: p.employeeName.trim(),
      personnummer: p.personnummer.isEmpty ? before?.personnummer ?? '' : p.personnummer,
      gross: p.gross,
      employerFee: p.employerFee,
      tax: p.tax,
      payMethod: p.payMethod,
      // The skattesats belongs to the latest tax; a newer amount replaces it.
      details: {
        for (final k in const ['anstnr', 'adress'])
          if ((p.details[k] ?? before?.details[k]) case final String v) k: v,
        if (p.details['skattesats'] case final String v) 'skattesats': v,
      },
      meta: p.meta,
    );
  }
  return people.values.toList()..sort((a, b) => a.employeeName.toLowerCase().compareTo(b.employeeName.toLowerCase()));
}
