part of '../repository.dart';

/// Daily sales from Z-reports.
mixin _SalesStore on _RepositoryBase {
  // ---------- Daily sales (Z-reports) ----------

  Future<int> saveDailySales(DailySales d) async {
    return db.transaction((txn) async {
      final values = {
        'business_date': d.businessDate,
        'z_number': d.zNumber,
        'reported_total_ore': d.reportedTotal.ore,
        'card_ore': d.card?.ore,
        'cash_ore': d.cash?.ore,
        'note': d.note,
        'source': d.meta.source.name,
        'manually_edited': d.meta.manuallyEdited ? 1 : 0,
        'confirmed': 1,
        'scan_id': d.meta.scanId,
        'updated_at': _now(),
      };
      int id;
      if (d.id == null) {
        id = await txn.insert('daily_sales', {...values, 'created_at': _now()});
        await _audit(txn, 'daily_sales', id, 'create', _dailyJson(d));
      } else {
        id = d.id!;
        final before = await _loadDaily(txn, id);
        await txn.update('daily_sales', {...values, 'manually_edited': 1},
            where: 'id = ?', whereArgs: [id]);
        await txn.delete('daily_sales_items', where: 'daily_sales_id = ?', whereArgs: [id]);
        await _audit(txn, 'daily_sales', id, 'update',
            jsonEncode({'before': before == null ? null : jsonDecode(_dailyJson(before)), 'after': jsonDecode(_dailyJson(d))}));
      }
      for (var i = 0; i < d.items.length; i++) {
        final it = d.items[i];
        await txn.insert('daily_sales_items', {
          'daily_sales_id': id,
          'category_id': it.categoryId,
          'category_name': it.categoryName,
          'vat_bp': it.vat.basisPoints,
          'amount_ore': it.amount.ore,
          'source_label': it.sourceLabel,
          'position': i,
        });
      }
      return id;
    });
  }

  Future<List<DailySales>> dailySalesBetween(String fromIso, String toIso) async {
    final rows = await db.query('daily_sales',
        where: 'business_date >= ? AND business_date <= ?',
        whereArgs: [fromIso, toIso],
        orderBy: 'business_date, id');
    return [for (final r in rows) await _dailyFromRow(db, r)];
  }

  Future<DailySales?> dailySales(int id) => _loadDaily(db, id);

  /// The Z numbers of the latest saved reports, newest day first.
  Future<List<String>> recentZNumbers({int limit = 60}) async {
    final rows = await db.query('daily_sales',
        columns: ['z_number'], where: "z_number IS NOT NULL AND z_number != ''", orderBy: 'business_date DESC, id DESC', limit: limit);
    return [for (final r in rows) r['z_number'] as String];
  }

  Future<List<DailySales>> findDuplicateDailySales(DailySales d) async {
    final rows = await db.query('daily_sales',
        where: 'business_date = ? AND id != ?', whereArgs: [d.businessDate, d.id ?? -1]);
    final out = <DailySales>[];
    for (final r in rows) {
      final z = r['z_number'] as String?;
      final total = r['reported_total_ore'] as int;
      final sameZ = z != null && z.isNotEmpty && z == d.zNumber;
      final sameTotal = total == d.reportedTotal.ore;
      if (sameZ || sameTotal || (z == null || z.isEmpty || d.zNumber == null)) {
        out.add(await _dailyFromRow(db, r));
      }
    }
    return out;
  }

  Future<void> deleteDailySales(int id) async {
    await db.transaction((txn) async {
      final before = await _loadDaily(txn, id);
      await txn.delete('daily_sales', where: 'id = ?', whereArgs: [id]);
      await _audit(txn, 'daily_sales', id, 'delete', before == null ? '' : _dailyJson(before));
    });
  }
}
