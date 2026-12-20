part of '../repository.dart';

/// Lönebesked.
mixin _PayslipStore on _RepositoryBase {
  // ---------- Payslips (lönebesked) ----------

  Future<int> savePayslip(Payslip s) => db.transaction((txn) async {
        final values = {
          'employee_name': s.employeeName.trim(),
          'personnummer': s.personnummer.trim(),
          'period_from': s.periodFrom,
          'period_to': s.periodTo,
          'payout_date': s.payoutDate,
          'gross_ore': s.gross.ore,
          'employer_fee_ore': s.employerFee.ore,
          'tax_ore': s.tax.ore,
          'pay_method': s.payMethod.name,
          'pay_split': s.paymentSplit.length > 1 ? PaymentPart.encode(s.paymentSplit) : null,
          'details': _encodeDetails(s.details),
          'source': s.meta.source.name,
          'manually_edited': s.meta.manuallyEdited ? 1 : 0,
          'confirmed': 1,
          'scan_id': s.meta.scanId,
          'updated_at': _now(),
        };
        // The personnummer is in the table, not repeated in the change history.
        final detail = '${s.payoutDate} ${s.employeeName.trim()} ${s.gross.ore} ${s.employerFee.ore} ${s.tax.ore}';
        if (s.id == null) {
          final id = await txn.insert('payslips', {...values, 'created_at': _now()});
          await _audit(txn, 'payslip', id, 'create', detail);
          return id;
        }
        await txn.update('payslips', {...values, 'manually_edited': 1}, where: 'id = ?', whereArgs: [s.id]);
        await _audit(txn, 'payslip', s.id, 'update', detail);
        return s.id!;
      });

  static String? _encodeDetails(Map<String, String> details) {
    final kept = {
      for (final k in Payslip.savedDetails)
        if (details[k] != null) k: details[k]!,
    };
    return kept.isEmpty ? null : jsonEncode(kept);
  }

  Payslip _payslip(Map<String, Object?> r) => Payslip(
        id: r['id'] as int,
        employeeName: r['employee_name'] as String,
        personnummer: r['personnummer'] as String,
        periodFrom: r['period_from'] as String?,
        periodTo: r['period_to'] as String?,
        payoutDate: r['payout_date'] as String,
        gross: Money(r['gross_ore'] as int),
        employerFee: Money(r['employer_fee_ore'] as int),
        tax: Money(r['tax_ore'] as int),
        payMethod: PayMethod.parse(r['pay_method'] as String?),
        paymentSplit: PaymentPart.decode(r['pay_split'] as String?),
        details: r['details'] == null ? const {} : Map<String, String>.from(jsonDecode(r['details'] as String) as Map),
        meta: _meta(r),
      );

  Future<Payslip?> payslip(int id) async {
    final rows = await db.query('payslips', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _payslip(rows.first);
  }

  /// Payslips paid out between the two dates, oldest first.
  Future<List<Payslip>> payslipsBetween(String fromIso, String toIso) async {
    final rows = await db.query('payslips',
        where: 'payout_date >= ? AND payout_date <= ?', whereArgs: [fromIso, toIso], orderBy: 'payout_date, id');
    return rows.map(_payslip).toList();
  }

  /// The same person paid the same amount on the same day.
  Future<List<Payslip>> findDuplicatePayslips(Payslip s) async {
    final rows = await db.query('payslips',
        where: 'id != ? AND payout_date = ? AND gross_ore = ?', whereArgs: [s.id ?? -1, s.payoutDate, s.gross.ore]);
    return rows.map(_payslip).where((p) {
      final samePnr = s.personnummer.trim().isNotEmpty && p.personnummer.trim() == s.personnummer.trim();
      return samePnr || Repository.normalizeLabel(p.employeeName) == Repository.normalizeLabel(s.employeeName);
    }).toList();
  }

  Future<void> deletePayslip(int id) => db.transaction((txn) async {
        await txn.delete('payslips', where: 'id = ?', whereArgs: [id]);
        await _audit(txn, 'payslip', id, 'delete', '');
      });
}
