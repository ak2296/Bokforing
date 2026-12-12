import 'dart:convert';

import '../domain/periodic_summary.dart';
import 'repository.dart';

/// The buyers of one period's periodisk sammanställning, kept on the phone per
/// period ([tag] is the period's file tag, for example `2026-K4`).
String _key(String tag) => 'eu_sales_$tag';

Future<List<EuSale>> loadEuSales(Repository repo, String tag) async {
  final raw = await repo.setting(_key(tag));
  if (raw == null || raw.isEmpty) return [];
  try {
    return [
      for (final e in jsonDecode(raw) as List)
        EuSale(vat: '${e['vat']}', goods: (e['goods'] as num?)?.toInt() ?? 0, triangular: (e['tri'] as num?)?.toInt() ?? 0, services: (e['svc'] as num?)?.toInt() ?? 0),
    ];
  } on Object {
    return [];
  }
}

Future<void> saveEuSales(Repository repo, String tag, List<EuSale> rows) => repo.setSetting(
      _key(tag),
      jsonEncode([for (final r in rows) {'vat': r.vat, 'goods': r.goods, 'tri': r.triangular, 'svc': r.services}]),
    );
