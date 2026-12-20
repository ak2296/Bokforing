import 'money.dart';

/// Arbetsgivaravgift and preliminär skatt, to the öre (never rounded to kronor).
/// Rates checked on skatteverket.se in December 2026.

/// The birth year in a personnummer, or null. A 10-digit one has no century:
/// the latest year not after [now] is meant, one earlier with "+".
int? birthYear(String personnummer, int now) {
  final t = personnummer.trim();
  final digits = t.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12) return int.parse(digits.substring(0, 4));
  if (digits.length != 10) return null;
  var year = now - now % 100 + int.parse(digits.substring(0, 2));
  if (year > now) year -= 100;
  return t.contains('+') ? year - 100 : year;
}

/// [ore] times [basisPoints] hundredths of a percent.
int _share(int ore, int basisPoints) => (ore * basisPoints / 10000).round();

/// The age groups that decide the fee.
enum FeeAge {
  youth('19–23 år (20,81 % upp till 25 000 kr)'),
  normal('Under 19 eller 24–66 år (31,42 %)'),
  senior('67 år eller äldre (10,21 %)'),
  exempt('Född 1937 eller tidigare (0 %)');

  final String label;
  const FeeAge(this.label);
}

int _year(String payoutIso) =>
    int.tryParse(payoutIso.length >= 4 ? payoutIso.substring(0, 4) : '') ?? DateTime.now().year;

/// The group a personnummer points to; [FeeAge.normal] when it does not say.
/// 67 is counted at the start of the year.
FeeAge feeAgeFor(String personnummer, String payoutIso) {
  final year = _year(payoutIso);
  final born = birthYear(personnummer, year);
  if (born == null) return FeeAge.normal;
  if (born <= 1937) return FeeAge.exempt;
  if (born <= year - 68) return FeeAge.senior;
  return born >= year - 23 && born <= year - 19 ? FeeAge.youth : FeeAge.normal;
}

/// The fee for one month's pay. The youth rate only counts for pay paid out
/// April 2026 – September 2027.
Money employerFee(Money gross, FeeAge age, String payoutIso) {
  if (age == FeeAge.exempt) return Money.zero;
  if (age == FeeAge.senior) return Money(_share(gross.ore, 1021));
  final youth = age == FeeAge.youth &&
      payoutIso.compareTo('2026-04-01') >= 0 &&
      payoutIso.compareTo('2027-09-30') <= 0;
  if (!youth) return Money(_share(gross.ore, 3142));
  const cap = 2500000;
  final low = gross.ore < cap ? gross.ore : cap;
  return Money(_share(low, 2081) + _share(gross.ore - low, 3142));
}

/// Tax as a percentage of the pay ("30" or "22,5"), or null if not a percentage.
Money? taxFor(Money gross, String percent) {
  final p = double.tryParse(percent.trim().replaceAll(',', '.').replaceAll('%', '').trim());
  return p == null || p < 0 || p > 100 ? null : Money(_share(gross.ore, (p * 100).round()));
}
