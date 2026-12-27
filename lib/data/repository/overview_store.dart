part of '../repository.dart';

/// Lists and counts across all records.
mixin _OverviewStore on _RepositoryBase {
  Future<List<RegistrationSummary>> recentRegistrations({int limit = 10}) async {
    final rows = await db.rawQuery('''
      SELECT 'invoice' AS kind, id, COALESCE(CASE WHEN paid = 1 AND paid_on_paper = 1 THEN NULLIF(paid_date, '') END, NULLIF(due_date, ''), invoice_date) AS date, total_ore AS amount,
             vat_total_ore AS vat, supplier AS title, confirmed, created_at,
             paid, due_date
      FROM invoices
      UNION ALL
      SELECT 'z' AS kind, d.id, d.business_date, d.reported_total_ore,
             0, COALESCE(d.z_number, ''), d.confirmed, d.created_at, 1, NULL
      FROM daily_sales d
      UNION ALL
      SELECT 'online' AS kind, o.id, o.payment_date, o.amount_ore,
             0, o.partner, o.confirmed, o.created_at, 1, NULL
      FROM online_sales o
      UNION ALL
      SELECT 'payslip' AS kind, p.id, p.payout_date, p.gross_ore + p.employer_fee_ore,
             0, p.employee_name, p.confirmed, p.created_at, 1, NULL
      FROM payslips p
      UNION ALL
      SELECT 'sale' AS kind, s.id, s.invoice_date, s.total_ore,
             s.vat_total_ore, s.customer, s.confirmed, s.created_at, 1, NULL
      FROM sales_invoices s
      ORDER BY created_at DESC LIMIT ?''', [limit]);
    return [
      for (final r in rows)
        RegistrationSummary(
          kind: r['kind'] as String,
          id: r['id'] as int,
          date: r['date'] as String,
          amount: Money(r['amount'] as int),
          vat: Money(r['vat'] as int),
          title: r['title'] as String,
          confirmed: (r['confirmed'] as int) == 1,
          createdAt: DateTime.parse(r['created_at'] as String),
          paid: (r['paid'] as int? ?? 0) == 1,
          dueDate: r['due_date'] as String?,
        ),
    ];
  }

  Future<int> documentCount({String? fromIso, String? toIso}) async {
    final where = fromIso == null ? '' : ' WHERE substr(created_at, 1, 10) BETWEEN ? AND ?';
    final args = fromIso == null ? <Object>[] : [fromIso, toIso!];
    final a = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM invoices$where', args)) ?? 0;
    final b = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM daily_sales$where', args)) ?? 0;
    final c = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM online_sales$where', args)) ?? 0;
    final d = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM payslips$where', args)) ?? 0;
    final e = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM sales_invoices$where', args)) ?? 0;
    return a + b + c + d + e;
  }
}
