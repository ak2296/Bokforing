import 'package:http/http.dart' as http;

import 'money.dart';

/// Whether the amounts on a paper are in euro: "€ 22,50" or "22.50 EUR", and no
/// amount in kronor beside it (an IBAN line with "EUR" alone does not count).
bool looksLikeEuro(String text) =>
    RegExp(r'(€|\bEUR\b|\beuro\b)[ \t]*-?\d|\d[.,]\d{2}[ \t]*(€|EUR\b|euro\b)', caseSensitive: false).hasMatch(text) &&
    !RegExp(r'\d[ \t]*(kr|SEK)\b|\bSEK[ \t]*-?\d', caseSensitive: false).hasMatch(text);

/// Kronor for one euro, and the bank day the rate is from.
typedef EuroRate = ({double rate, String date});

/// The European Central Bank's latest rate on or before [day] (the moms law
/// allows it). Only the date is sent. Null when it cannot be fetched.
Future<EuroRate?> euroRate(String day, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.parse('https://data-api.ecb.europa.eu/service/data/EXR/D.SEK.EUR.SP00.A'
            '?endPeriod=$day&lastNObservations=1&format=csvdata'))
        .timeout(const Duration(seconds: 8));
    return r.statusCode == 200 ? parseEuroRate(r.body) : null;
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

EuroRate? parseEuroRate(String csv) {
  final lines = csv.split('\n');
  if (lines.length < 2) return null;
  // The two columns come before any quoted text with commas in it.
  final head = lines[0].split(','), row = lines[1].split(',');
  final d = head.indexOf('TIME_PERIOD'), v = head.indexOf('OBS_VALUE');
  if (d < 0 || v < 0 || row.length <= v || row.length <= d) return null;
  final rate = double.tryParse(row[v]);
  return rate == null || rate <= 0 ? null : (rate: rate, date: row[d]);
}

Money inKronor(Money euro, double rate) => Money((euro.ore * rate).round());
