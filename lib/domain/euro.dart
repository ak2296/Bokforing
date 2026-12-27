import 'dart:convert';

import 'package:http/http.dart' as http;

import 'money.dart';

/// Whether the amounts on a paper are in euro: "€ 22,50" or "22.50 EUR", and no
/// amount in kronor beside it (an IBAN line with "EUR" alone does not count).
bool looksLikeEuro(String text) =>
    RegExp(r'(€|\bEUR\b|\beuro\b)[ \t]*-?\d|\d[.,]\d{2}[ \t]*(€|EUR\b|euro\b)', caseSensitive: false).hasMatch(text) &&
    !RegExp(r'\d[ \t]*(kr|SEK)\b|\bSEK[ \t]*-?\d', caseSensitive: false).hasMatch(text);

/// Kronor for one euro, and the bank day the rate is from.
typedef EuroRate = ({double rate, String date});

/// Sveriges riksbank's latest mid rate on or before [day] (the moms law allows the latest
/// rate on the Swedish market). Only the date is sent. Null when it cannot be fetched.
// Not the ECB: its certificate root is missing on many Android phones.
Future<EuroRate?> euroRate(String day, {http.Client? client}) async {
  final asked = DateTime.tryParse(day);
  if (asked == null) return null;
  final now = DateTime.now();
  final to = asked.isAfter(now) ? now : asked;
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  final c = client ?? http.Client();
  try {
    // Two weeks back covers every run of bank holidays.
    final r = await c
        .get(Uri.parse('https://api.riksbank.se/swea/v1/Observations/SEKEURPMI/'
            '${iso(to.subtract(const Duration(days: 14)))}/${iso(to)}'))
        .timeout(const Duration(seconds: 8));
    return r.statusCode == 200 ? parseEuroRate(r.body) : null;
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// The last day of the answer, `[{"date":"2026-09-15","value":11.274}, …]`.
EuroRate? parseEuroRate(String body) {
  try {
    final last = (jsonDecode(body) as List).last as Map;
    final rate = (last['value'] as num).toDouble();
    return rate <= 0 ? null : (rate: rate, date: last['date'] as String);
  } catch (_) {
    return null;
  }
}

Money inKronor(Money euro, double rate) => Money((euro.ore * rate).round());
