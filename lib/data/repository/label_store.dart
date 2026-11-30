part of '../repository.dart';

/// Remembered Z-report labels: aliases, ignored labels and rules.
mixin _LabelStore on _RepositoryBase {
  static const _candidatesKey = 'z_label_candidates';

  /// True when this row name was given a category on an earlier report too. Only then is
  /// it kept as a rule: a name the phone misread comes out different every time, so it
  /// never comes back, while a name the till prints does. A first sighting is noted.
  Future<bool> zLabelSeenBefore(String label) async {
    final key = Repository.normalizeLabel(label);
    final raw = await setting(_candidatesKey);
    final seen = raw == null || raw.isEmpty ? <String>[] : (jsonDecode(raw) as List).map((e) => '$e').toList();
    if (seen.contains(key)) {
      seen.remove(key);
      await setSetting(_candidatesKey, jsonEncode(seen));
      return true;
    }
    seen.add(key);
    // Only the latest few hundred first sightings are kept.
    if (seen.length > 300) seen.removeRange(0, seen.length - 300);
    await setSetting(_candidatesKey, jsonEncode(seen));
    return false;
  }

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
  static const _learnedKey = 'z_label_learned';

  /// The row names the app learned from the owner's choices on saved Z-reports, as opposed
  /// to the fields the owner set up in Fält på Z-rapport or the setup wizard. The first
  /// time, rules saved more than ten minutes after the first rule (the setup wizard) count
  /// as learned.
  Future<Set<String>> learnedZLabels() async {
    final raw = await setting(_learnedKey);
    if (raw != null && raw.isNotEmpty) return {for (final e in jsonDecode(raw) as List) '$e'};
    final rows = [
      ...await db.query('category_aliases', columns: ['label', 'created_at']),
      ...await db.query('z_ignored_labels', columns: ['label', 'created_at']),
    ];
    final times = [for (final r in rows) DateTime.tryParse('${r['created_at']}')].whereType<DateTime>().toList()..sort();
    final learned = <String>{};
    if (times.isNotEmpty) {
      final cut = times.first.add(const Duration(minutes: 10));
      for (final r in rows) {
        final t = DateTime.tryParse('${r['created_at']}');
        if (t != null && t.isAfter(cut)) learned.add('${r['label']}');
      }
    }
    await _saveLearned(learned);
    return learned;
  }

  Future<void> _saveLearned(Set<String> labels) => setSetting(_learnedKey, jsonEncode(labels.toList()..sort()));

  /// Once: removes learned rules for names the phone misread (digits or stray marks, more
  /// than three words, one letter off a category). They never matched a later report, so
  /// nothing is read worse without them. Returns how many were removed.
  Future<int> clearMisreadZLabelsOnce() async {
    const done = 'z_labels_cleaned';
    if (await boolSetting(done)) return 0;
    final cats = await (this as Repository).categories(includeInactive: true);
    var removed = 0;
    for (final l in await learnedZLabels()) {
      if (ZReportParser.worthRemembering(l, cats)) continue;
      await (this as Repository).deleteZLabelRule(l);
      removed++;
    }
    await setBoolSetting(done, true);
    return removed;
  }

  /// A rule learned on a saved Z-report; it is listed under Inlärda fält.
  Future<void> learnZLabelRule(String label, int? categoryId) async {
    final l = Repository.normalizeLabel(label);
    if (l.isEmpty) return;
    final learned = await learnedZLabels();
    await _applyZLabelRule(l, categoryId);
    await _saveLearned(learned..add(l));
  }

  /// A rule the owner sets up (Fält på Z-rapport, setup wizard); it is listed there.
  Future<void> setZLabelRule(String label, int? categoryId) async {
    final l = Repository.normalizeLabel(label);
    if (l.isEmpty) return;
    final learned = await learnedZLabels();
    await _applyZLabelRule(l, categoryId);
    if (learned.remove(l)) await _saveLearned(learned);
  }

  Future<void> _applyZLabelRule(String label, int? categoryId) async {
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
    final learned = await learnedZLabels();
    await db.delete('category_aliases', where: 'label = ?', whereArgs: [l]);
    await db.delete('z_ignored_labels', where: 'label = ?', whereArgs: [l]);
    if (learned.remove(l)) await _saveLearned(learned);
  }

  /// The rules, sorted by label: (label, category id or null = not counted). [learned]
  /// true gives only the learned ones, false only the owner's own, null all.
  Future<List<({String label, int? categoryId})>> zLabelRules({bool? learned}) async {
    final aliases = await categoryAliases();
    final ignored = await ignoredZLabels();
    final mark = learned == null ? const <String>{} : await learnedZLabels();
    bool keep(String l) => learned == null || mark.contains(l) == learned;
    final out = <({String label, int? categoryId})>[
      for (final e in aliases.entries)
        if (keep(e.key)) (label: e.key, categoryId: e.value),
      for (final l in ignored)
        if (keep(l)) (label: l, categoryId: null),
    ]..sort((a, b) => a.label.compareTo(b.label));
    return out;
  }
}
