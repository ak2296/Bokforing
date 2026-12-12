// Periodisk sammanställning: sales to businesses in other EU countries, as the
// semicolon-separated file Skatteverket's file transfer takes (SKV574008).
import 'dart:convert';
import 'dart:typed_data';

import 'agi.dart';

/// One buyer in the list. Amounts in whole kronor; a credit is negative.
class EuSale {
  final String vat;
  final int goods;
  final int triangular;
  final int services;
  const EuSale({required this.vat, this.goods = 0, this.triangular = 0, this.services = 0});

  /// The member states Skatteverket counts as "other EU countries", with the VAT
  /// number's prefix (Greece uses EL).
  static const countries = {
    'AT', 'BE', 'BG', 'CY', 'CZ', 'DE', 'DK', 'EE', 'EL', 'ES', 'FI', 'FR', 'HR', 'HU', 'IE', 'IT', 'LT', 'LU', 'LV', 'MT', 'NL', 'PL', 'PT', 'RO', 'SI', 'SK',
    // Northern Ireland, for goods.
    'XI',
  };

  /// The VAT number as typed, without spaces or dots, in capitals.
  static String clean(String s) => s.replaceAll(RegExp(r'[\s.\-]'), '').toUpperCase();

  /// What is wrong with the VAT number, or null. Only the country code and the length are
  /// checked; Skatteverket checks the rest.
  static String? vatProblem(String raw) {
    final v = clean(raw);
    if (v.length < 4) return 'Skriv köparens momsregistreringsnummer med landskod, till exempel DK12345678.';
    if (!countries.contains(v.substring(0, 2))) return 'Landskoden ${v.substring(0, 2)} är inte ett annat EU-land.';
    if (v.length > 14) return 'Numret är för långt, högst 14 tecken.';
    if (!RegExp(r'^[A-Z]{2}[A-Z0-9]+$').hasMatch(v)) return 'Numret innehåller tecken som inte får vara med.';
    return null;
  }

  EuSale copyWith({String? vat, int? goods, int? triangular, int? services}) =>
      EuSale(vat: vat ?? this.vat, goods: goods ?? this.goods, triangular: triangular ?? this.triangular, services: services ?? this.services);

  int get total => goods + triangular + services;
}

class PeriodicSummary {
  /// 12 digits: SE, the organisation number and 01.
  final String vatNumber;

  /// `2612` for a month, `26-4` for a quarter.
  final String periodCode;
  final AgiContact contact;
  final List<EuSale> rows;
  const PeriodicSummary({required this.vatNumber, required this.periodCode, required this.contact, required this.rows});

  /// The company's momsregistreringsnummer from the organisation number, or null.
  static String? vatNumberOf(String orgNumber) {
    final d = orgNumber.replaceAll(RegExp(r'\D'), '');
    final ten = d.length == 12 ? d.substring(2) : d;
    return ten.length == 10 ? 'SE${ten}01' : null;
  }

  static String monthCode(int year, int month) => '${(year % 100).toString().padLeft(2, '0')}${month.toString().padLeft(2, '0')}';
  static String quarterCode(int year, int quarter) => '${(year % 100).toString().padLeft(2, '0')}-$quarter';

  /// The 25th of the month after the period.
  static DateTime due(int year, int lastMonthOfPeriod) => DateTime(year, lastMonthOfPeriod + 1, 25);

  /// The same buyer on several rows is added up: Skatteverket warns about duplicates.
  List<EuSale> get merged {
    final by = <String, EuSale>{};
    for (final r in rows) {
      final v = EuSale.clean(r.vat);
      final o = by[v];
      by[v] = o == null
          ? r.copyWith(vat: v)
          : o.copyWith(goods: o.goods + r.goods, triangular: o.triangular + r.triangular, services: o.services + r.services);
    }
    return by.values.toList();
  }

  /// The phone number without spaces; the file allows digits and hyphens only.
  String get phone => contact.phone.replaceAll(RegExp(r'\s'), '');

  String toText() {
    String amount(int v) => v == 0 ? '' : '$v';
    // The name and the phone number are free of ; and line breaks.
    String t(String s) => s.replaceAll(RegExp(r'[;\r\n]'), ' ').trim();
    final lines = <String>[
      'SKV574008',
      '$vatNumber;$periodCode;${t(contact.name)};${t(phone)};${t(contact.email)}',
      for (final r in merged) '${r.vat};${amount(r.goods)};${amount(r.triangular)};${amount(r.services)};',
    ];
    return '${lines.join('\r\n')}\r\n';
  }

  /// ISO 8859-1, as the other files of the tax authority.
  Uint8List toBytes() => Uint8List.fromList(latin1.encode(toText().replaceAll(RegExp(r'[^\x00-\xFF]'), '?')));

  String get fileName => 'periodisksammanstallning${periodCode.replaceAll('-', 'k')}.csv';

  /// What stops the file from being made: the first problem, or null.
  String? get problem {
    if (!RegExp(r'^SE\d{10}01$').hasMatch(vatNumber)) return 'Företagets organisationsnummer saknas eller är fel.';
    if (contact.name.trim().isEmpty || contact.name.trim().length > 35) return 'Kontaktpersonens namn saknas eller är längre än 35 tecken.';
    if (!RegExp(r'^\+?[0-9\-]{3,17}$').hasMatch(phone)) return 'Telefonnumret ska ha högst 17 tecken: siffror och bindestreck, eller + först.';
    for (final r in rows) {
      final p = EuSale.vatProblem(r.vat);
      if (p != null) return '${r.vat}: $p';
    }
    return rows.isEmpty ? 'Lägg till minst en köpare.' : null;
  }
}
