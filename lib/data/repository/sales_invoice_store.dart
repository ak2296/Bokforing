part of '../repository.dart';

/// Invoices the owner sent to customers (income).
mixin _SalesInvoiceStore on _RepositoryBase {
  Future<int> saveSalesInvoice(SalesInvoice s) => db.transaction((txn) async {
        final values = {
          'invoice_date': s.invoiceDate,
          'due_date': s.dueDate,
          'customer': s.customer.trim(),
          'invoice_number': s.invoiceNumber.trim(),
          'ocr': s.ocr.trim(),
          'total_ore': s.total.ore,
          'vat_total_ore': s.vatTotal.ore,
          'vat_lines': jsonEncode([for (final l in s.vatLines) {'bp': l.rate.basisPoints, 'vat': l.vat.ore}]),
          'paid_date': s.paidDate,
          'paper': s.paper,
          'pay_method': s.payMethod.name,
          'pay_split': s.paySplit.isEmpty ? '' : PaymentPart.encode(s.paySplit),
          'source': s.meta.source.name,
          'manually_edited': s.meta.manuallyEdited ? 1 : 0,
          'confirmed': 1,
          'scan_id': s.meta.scanId,
          'updated_at': _now(),
        };
        final detail = '${s.invoiceDate} ${s.customer} ${s.total.ore}';
        if (s.id == null) {
          final id = await txn.insert('sales_invoices', {...values, 'created_at': _now()});
          await _audit(txn, 'sales_invoice', id, 'create', detail);
          return id;
        }
        await txn.update('sales_invoices', {...values, 'manually_edited': 1}, where: 'id = ?', whereArgs: [s.id]);
        await _audit(txn, 'sales_invoice', s.id, 'update', detail);
        return s.id!;
      });

  SalesInvoice _salesInvoice(Map<String, Object?> r) => SalesInvoice(
        id: r['id'] as int,
        invoiceDate: r['invoice_date'] as String,
        dueDate: r['due_date'] as String?,
        customer: r['customer'] as String,
        invoiceNumber: r['invoice_number'] as String,
        ocr: r['ocr'] as String? ?? '',
        total: Money(r['total_ore'] as int),
        vatLines: [
          for (final l in jsonDecode(r['vat_lines'] as String) as List)
            InvoiceVatLine(rate: VatRate((l as Map)['bp'] as int), vat: Money(l['vat'] as int)),
        ],
        paidDate: r['paid_date'] as String?,
        meta: _meta(r),
        paper: r['paper'] as String? ?? '',
        payMethod: PayMethod.parse(r['pay_method'] as String?),
        paySplit: PaymentPart.decode(r['pay_split'] as String?),
      );

  Future<SalesInvoice?> salesInvoice(int id) async {
    final rows = await db.query('sales_invoices', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _salesInvoice(rows.first);
  }

  /// By invoice date.
  Future<List<SalesInvoice>> salesInvoicesBetween(String fromIso, String toIso) async {
    final rows = await db.query('sales_invoices',
        where: 'invoice_date >= ? AND invoice_date <= ?', whereArgs: [fromIso, toIso], orderBy: 'invoice_date, id');
    return rows.map(_salesInvoice).toList();
  }

  /// Same invoice number, or same customer, date and total.
  Future<List<SalesInvoice>> findDuplicateSalesInvoices(SalesInvoice s) async {
    final rows = await db.query('sales_invoices', where: 'id != ?', whereArgs: [s.id ?? -1]);
    final number = s.invoiceNumber.trim().toLowerCase();
    return rows.map(_salesInvoice).where((o) {
      final sameNumber = number.isNotEmpty && o.invoiceNumber.trim().toLowerCase() == number;
      final same = o.invoiceDate == s.invoiceDate &&
          o.total == s.total &&
          Repository.normalizeLabel(o.customer) == Repository.normalizeLabel(s.customer);
      return sameNumber || same;
    }).toList();
  }

  Future<void> setSalesInvoicePaid(int id, String paidDate) => db.transaction((txn) async {
        await txn.update('sales_invoices', {'paid_date': paidDate, 'updated_at': _now()}, where: 'id = ?', whereArgs: [id]);
        await _audit(txn, 'sales_invoice', id, 'paid', paidDate);
      });

  Future<void> deleteSalesInvoice(int id) => db.transaction((txn) async {
        await txn.delete('sales_invoices', where: 'id = ?', whereArgs: [id]);
        await _audit(txn, 'sales_invoice', id, 'delete', '');
      });
}
