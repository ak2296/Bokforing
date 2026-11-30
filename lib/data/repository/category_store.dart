part of '../repository.dart';

/// The owner's sales categories.
mixin _CategoryStore on _RepositoryBase {
  // ---------- Categories ----------

  Future<List<Category>> categories({bool includeInactive = false}) async {
    final rows = await db.query('categories',
        where: includeInactive ? null : 'active = 1', orderBy: 'sort_order, id');
    return rows.map(_category).toList();
  }

  Category _category(Map<String, Object?> r) => Category(
        id: r['id'] as int,
        name: r['name'] as String,
        vat: VatRate(r['vat_bp'] as int),
        sortOrder: r['sort_order'] as int,
        active: (r['active'] as int) == 1,
      );

  /// Replaces the active category list with [list], in order. Categories
  /// that disappear are deactivated (not deleted) so old days keep their link.
  Future<void> saveCategories(List<Category> list) async {
    await db.transaction((txn) async {
      final existing = await txn.query('categories');
      final keepIds = list.where((c) => c.id != null).map((c) => c.id).toSet();
      for (final r in existing) {
        final id = r['id'] as int;
        if (!keepIds.contains(id) && (r['active'] as int) == 1) {
          await txn.update('categories', {'active': 0, 'updated_at': _now()},
              where: 'id = ?', whereArgs: [id]);
          await _audit(txn, 'category', id, 'deactivate', '${r['name']}');
        }
      }
      for (var i = 0; i < list.length; i++) {
        final c = list[i];
        final values = {
          'name': c.name.trim(),
          'vat_bp': c.vat.basisPoints,
          'sort_order': i,
          'active': 1,
          'updated_at': _now(),
        };
        if (c.id == null) {
          final id = await txn.insert('categories', {...values, 'created_at': _now()});
          await _audit(txn, 'category', id, 'create', '${c.name} ${c.vat.label}');
        } else {
          final before = existing.where((r) => r['id'] == c.id).toList();
          await txn.update('categories', values, where: 'id = ?', whereArgs: [c.id]);
          if (before.isNotEmpty &&
              (before.first['name'] != c.name.trim() ||
                  before.first['vat_bp'] != c.vat.basisPoints)) {
            await _audit(txn, 'category', c.id, 'update',
                '${before.first['name']} ${VatRate(before.first['vat_bp'] as int).label} -> ${c.name} ${c.vat.label}');
          }
        }
      }
    });
  }
}
