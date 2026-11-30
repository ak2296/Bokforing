part of '../repository.dart';

/// Payouts from delivery partners.
mixin _OnlineStore on _RepositoryBase {
  // ---------- Online sales ----------

  Future<int> saveOnlineSale(OnlineSale s) => db.transaction((txn) async {
        final values = {
          'payment_date': s.paymentDate,
          'partner': s.partner.trim(),
          'document_number': s.documentNumber.trim(),
          'amount_ore': s.amount.ore,
          'vat_ore': s.vat.ore,
          'vat_bp': s.vatRate?.basisPoints,
          'source': s.meta.source.name,
          'manually_edited': s.meta.manuallyEdited ? 1 : 0,
          'confirmed': 1,
          'scan_id': s.meta.scanId,
          'updated_at': _now(),
        };
        final detail = '${s.paymentDate} ${s.partner} ${s.amount.ore}';
        if (s.id == null) {
          final id = await txn.insert('online_sales', {...values, 'created_at': _now()});
          await _audit(txn, 'online_sale', id, 'create', detail);
          return id;
        }
        await txn.update('online_sales', {...values, 'manually_edited': 1}, where: 'id = ?', whereArgs: [s.id]);
        await _audit(txn, 'online_sale', s.id, 'update', detail);
        return s.id!;
      });

  OnlineSale _online(Map<String, Object?> r) => OnlineSale(
        id: r['id'] as int,
        paymentDate: r['payment_date'] as String,
        partner: r['partner'] as String,
        documentNumber: r['document_number'] as String,
        amount: Money(r['amount_ore'] as int),
        vat: Money(r['vat_ore'] as int? ?? 0),
        vatRate: r['vat_bp'] == null ? null : VatRate(r['vat_bp'] as int),
        meta: _meta(r),
      );

  Future<OnlineSale?> onlineSale(int id) async {
    final rows = await db.query('online_sales', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _online(rows.first);
  }

  Future<List<OnlineSale>> onlineSalesBetween(String fromIso, String toIso) async {
    final rows = await db.query('online_sales',
        where: 'payment_date >= ? AND payment_date <= ?',
        whereArgs: [fromIso, toIso],
        orderBy: 'payment_date, id');
    return rows.map(_online).toList();
  }

  /// Same document number, or same partner, date and amount.
  Future<List<OnlineSale>> findDuplicateOnlineSales(OnlineSale s) async {
    final rows = await db.query('online_sales', where: 'id != ?', whereArgs: [s.id ?? -1]);
    final number = s.documentNumber.trim().toLowerCase();
    return rows.map(_online).where((o) {
      final sameNumber = number.isNotEmpty && o.documentNumber.trim().toLowerCase() == number;
      final samePayment = o.paymentDate == s.paymentDate &&
          o.amount == s.amount &&
          Repository.normalizeLabel(o.partner) == Repository.normalizeLabel(s.partner);
      return sameNumber || samePayment;
    }).toList();
  }

  Future<void> deleteOnlineSale(int id) => db.transaction((txn) async {
        await txn.delete('online_sales', where: 'id = ?', whereArgs: [id]);
        await _audit(txn, 'online_sale', id, 'delete', '');
      });
}
