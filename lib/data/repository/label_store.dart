part of '../repository.dart';

/// Remembered Z-report labels: aliases, ignored labels and rules.
mixin _LabelStore on _RepositoryBase {
  // ---------- Remembered label -> category mappings ----------


  /// For each category id: on how many earlier Z-reports it had an amount.
  Future<Map<int, int>> categoryUsage() async {
    final rows = await db.rawQuery('SELECT category_id AS c, COUNT(DISTINCT daily_sales_id) AS n '
        'FROM daily_sales_items WHERE category_id IS NOT NULL GROUP BY category_id');
    return {for (final r in rows) r['c'] as int: r['n'] as int};
  }

  Future<Map<String, int>> categoryAliases() async {
    final rows = await db.rawQuery('''
      SELECT a.label, a.category_id FROM category_aliases a
      JOIN categories c ON c.id = a.category_id WHERE c.active = 1''');
    return {for (final r in rows) r['label'] as String: r['category_id'] as int};
  }

  Future<void> rememberAlias(String label, int categoryId) => db.insert(
      'category_aliases',
      {'label': Repository.normalizeLabel(label), 'category_id': categoryId, 'created_at': _now()},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> forgetAlias(String label) =>
      db.delete('category_aliases', where: 'label = ?', whereArgs: [Repository.normalizeLabel(label)]);

  /// Z-report lines that are never counted ("Räknas inte med").
  Future<Set<String>> ignoredZLabels() async {
    final rows = await db.query('z_ignored_labels');
    return {for (final r in rows) r['label'] as String};
  }

  /// "Fält på Z-rapport": what a printed line is recorded as. A null
  /// category means the line is not counted. Several lines may point to the
  /// same category; their amounts are then added together.
  Future<void> setZLabelRule(String label, int? categoryId) async {
    final l = Repository.normalizeLabel(label);
    if (l.isEmpty) return;
    await db.transaction((txn) async {
      await txn.delete('category_aliases', where: 'label = ?', whereArgs: [l]);
      await txn.delete('z_ignored_labels', where: 'label = ?', whereArgs: [l]);
      if (categoryId == null) {
        await txn.insert('z_ignored_labels', {'label': l, 'created_at': _now()});
      } else {
        await txn.insert('category_aliases', {'label': l, 'category_id': categoryId, 'created_at': _now()});
      }
    });
  }

  Future<void> deleteZLabelRule(String label) async {
    final l = Repository.normalizeLabel(label);
    await db.delete('category_aliases', where: 'label = ?', whereArgs: [l]);
    await db.delete('z_ignored_labels', where: 'label = ?', whereArgs: [l]);
  }

  /// All rules, sorted by label: (label, category id or null = not counted).
  Future<List<({String label, int? categoryId})>> zLabelRules() async {
    final aliases = await categoryAliases();
    final ignored = await ignoredZLabels();
    final out = <({String label, int? categoryId})>[
      for (final e in aliases.entries) (label: e.key, categoryId: e.value),
      for (final l in ignored) (label: l, categoryId: null),
    ]..sort((a, b) => a.label.compareTo(b.label));
    return out;
  }
}
