part of '../repository.dart';

/// Payments to skattekontot: the AGI of a month, the moms of a period.
mixin _TaxPaymentStore on _RepositoryBase {
  TaxPayment _taxPayment(Map<String, Object?> r) => TaxPayment(
        id: r['id'] as int,
        kind: r['kind'] as String,
        tag: r['period_tag'] as String,
        paidDate: r['paid_date'] as String,
        amount: Money(r['amount_ore'] as int),
        tax: Money(r['tax_ore'] as int),
        source: r['source'] as String,
      );

  /// One payment per kind and period: saving again replaces it.
  Future<void> saveTaxPayment(TaxPayment p) => db.transaction((txn) async {
        await txn.insert(
          'tax_payments',
          {
            'kind': p.kind,
            'period_tag': p.tag,
            'paid_date': p.paidDate,
            'amount_ore': p.amount.ore,
            'tax_ore': p.tax.ore,
            'source': p.source,
            'created_at': _now(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _audit(txn, 'tax_payment', null, 'paid', '${p.kind} ${p.tag} ${p.paidDate} ${p.amount.ore}');
      });

  Future<void> deleteTaxPayment(String kind, String tag) => db.transaction((txn) async {
        await txn.delete('tax_payments', where: 'kind = ? AND period_tag = ?', whereArgs: [kind, tag]);
        await _audit(txn, 'tax_payment', null, 'unpaid', '$kind $tag');
      });

  Future<TaxPayment?> taxPayment(String kind, String tag) async {
    final rows = await db.query('tax_payments', where: 'kind = ? AND period_tag = ?', whereArgs: [kind, tag]);
    return rows.isEmpty ? null : _taxPayment(rows.first);
  }

  /// Payments made between the two dates, oldest first.
  Future<List<TaxPayment>> taxPaymentsBetween(String fromIso, String toIso) async {
    final rows = await db.query('tax_payments',
        where: 'paid_date >= ? AND paid_date <= ?', whereArgs: [fromIso, toIso], orderBy: 'paid_date, id');
    return rows.map(_taxPayment).toList();
  }

  /// Every payment of a kind, by period.
  Future<Map<String, TaxPayment>> taxPaymentsOf(String kind) async {
    final rows = await db.query('tax_payments', where: 'kind = ?', whereArgs: [kind]);
    return {for (final r in rows) r['period_tag'] as String: _taxPayment(r)};
  }
}
