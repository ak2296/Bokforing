part of '../repository.dart';

/// Invoices and receipts, supplier hints and payments.
mixin _InvoiceStore on _RepositoryBase, _PayslipStore {
  // ---------- Invoices ----------

  Future<int> saveInvoice(Invoice inv) async {
    return db.transaction((txn) async {
      final values = {
        'invoice_date': inv.invoiceDate,
        'supplier': inv.supplier.trim(),
        'invoice_number': inv.invoiceNumber.trim(),
        'total_ore': inv.total.ore,
        'vat_total_ore': inv.vatTotal.ore,
        'vat_calculated': inv.vatCalculated ? 1 : 0,
        'due_date': inv.dueDate,
        'ocr_reference': inv.ocrReference.trim(),
        'source': inv.meta.source.name,
        'manually_edited': inv.meta.manuallyEdited ? 1 : 0,
        'confirmed': 1,
        'scan_id': inv.meta.scanId,
        'paid': inv.paid ? 1 : 0,
        'paid_date': inv.paid ? inv.paidDate : null,
        'paid_on_paper': inv.paid && inv.paidOnPaper ? 1 : 0,
        'bankgiro': inv.bankgiro.trim(),
        'plusgiro': inv.plusgiro.trim(),
        'cost_type': inv.costType,
        'eu_purchase': inv.euPurchase,
        'fx_note': inv.fxNote,
        'pay_method': inv.paid ? inv.payMethod.name : PayMethod.bank.name,
        'pay_split': inv.paid && inv.paymentSplit.length > 1 ? PaymentPart.encode(inv.paymentSplit) : null,
        'updated_at': _now(),
      };
      int id;
      if (inv.id == null) {
        id = await txn.insert('invoices', {...values, 'created_at': _now()});
        await _audit(txn, 'invoice', id, 'create', _invoiceJson(inv));
      } else {
        id = inv.id!;
        final before = await _loadInvoice(txn, id);
        await txn.update('invoices', {...values, 'manually_edited': 1},
            where: 'id = ?', whereArgs: [id]);
        await txn.delete('invoice_vat', where: 'invoice_id = ?', whereArgs: [id]);
        await _audit(txn, 'invoice', id, 'update',
            jsonEncode({'before': before == null ? null : jsonDecode(_invoiceJson(before)), 'after': jsonDecode(_invoiceJson(inv))}));
      }
      for (final l in inv.vatLines) {
        await txn.insert('invoice_vat', {
          'invoice_id': id,
          'vat_bp': l.rate.basisPoints,
          'vat_ore': l.vat.ore,
          'net_ore': l.net?.ore,
          'gross_ore': l.gross?.ore,
          'calculated': l.calculated ? 1 : 0,
        });
      }
      return id;
    });
  }

  /// The same rule as [Invoice.bookingDate].
  static const _bookingDate =
      "COALESCE(CASE WHEN paid = 1 AND paid_on_paper = 1 THEN NULLIF(paid_date, '') END, NULLIF(due_date, ''), invoice_date)";

  Future<List<Invoice>> invoicesBetween(String fromIso, String toIso) async {
    final rows = await db.query('invoices',
        where: "$_bookingDate >= ? AND $_bookingDate <= ?",
        whereArgs: [fromIso, toIso],
        orderBy: "$_bookingDate, id");
    return [for (final r in rows) await _invoiceFromRow(db, r)];
  }

  Future<Invoice?> invoice(int id) => _loadInvoice(db, id);

  /// Likely duplicates: same supplier + invoice number, or same date and
  /// amount (with matching supplier when both have one).
  /// Invoices that may be [inv] saved before. Asked about before saving;
  /// the user decides. The OCR number alone is enough (it is unique per
  /// faktura); otherwise the same supplier with the same invoice number, the
  /// same date and amount, or the same amount within 10 days (a misread date).
  /// Invoices as the reports add them up: summa and moms in whole kronor when
  /// "Avrunda utgifter" is on. The saved amounts are never changed.
  ///
  /// Payslips count as expenses without moms: bruttolön as Löner and
  /// arbetsgivaravgift as Sociala avgifter, on the payout date.
  Future<List<Invoice>> invoicesForReports(String fromIso, String toIso) async {
    final list = [
      ...await invoicesBetween(fromIso, toIso),
      for (final p in await payslipsBetween(fromIso, toIso)) ...p.asExpenses(),
    ];
    final all = await boolSetting(SettingsKeys.roundExpenses);
    return [for (final i in list) i.forShow(all)];
  }

  Future<List<Invoice>> findDuplicateInvoices(Invoice inv) async {
    final rows = await db.query('invoices', where: 'id != ?', whereArgs: [inv.id ?? -1]);
    final out = <Invoice>[];
    String fold(String s) =>
        s.toLowerCase().replaceAll(RegExp('[åä]'), 'a').replaceAll('ö', 'o').replaceAll(RegExp(r'[^a-z0-9]'), '');
    final number = fold(inv.invoiceNumber);
    final ocr = inv.ocrReference.replaceAll(RegExp(r'\D'), '');
    final supplier = fold(inv.supplier);
    final day = SwedishDates.parseIso(inv.invoiceDate);
    bool sameSupplier(String other) {
      final o = fold(other);
      if (supplier.isEmpty || o.isEmpty) return true;
      return o == supplier || o.contains(supplier) || supplier.contains(o) || TextPatterns.similarity(o, supplier) >= 0.8;
    }

    for (final r in rows) {
      final rSupplier = r['supplier'] as String;
      final rOcr = (r['ocr_reference'] as String).replaceAll(RegExp(r'\D'), '');
      final sameOcr = ocr.length >= 5 && rOcr == ocr;
      final sameNumber = number.isNotEmpty && fold(r['invoice_number'] as String) == number && sameSupplier(rSupplier);
      final sameAmount = r['total_ore'] == inv.total.ore;
      final sameDateAmount = r['invoice_date'] == inv.invoiceDate && sameAmount && sameSupplier(rSupplier);
      final rDay = SwedishDates.parseIso(r['invoice_date'] as String);
      final nearby = sameAmount &&
          supplier.isNotEmpty &&
          fold(rSupplier).isNotEmpty &&
          sameSupplier(rSupplier) &&
          day != null &&
          rDay != null &&
          day.difference(rDay).inDays.abs() <= 10;
      if (sameOcr || sameNumber || sameDateAmount || nearby) out.add(await _invoiceFromRow(db, r));
    }
    return out;
  }

  Future<void> deleteInvoice(int id) async {
    await db.transaction((txn) async {
      final before = await _loadInvoice(txn, id);
      await txn.delete('invoices', where: 'id = ?', whereArgs: [id]);
      await _audit(txn, 'invoice', id, 'delete', before == null ? '' : _invoiceJson(before));
    });
  }

  Future<List<String>> knownPartners() async {
    final rows = await db.rawQuery("SELECT DISTINCT partner FROM online_sales WHERE partner != '' AND cash_ore IS NULL ORDER BY id DESC");
    return [for (final r in rows) r['partner'] as String];
  }

  /// Learned labels for [supplier]'s papers.
  Future<List<SupplierHint>> supplierHints(String supplier) async {
    final key = SupplierHints.key(supplier);
    if (key.length < 3) return const [];
    final rows = await db.query('supplier_hints', where: 'supplier_key = ?', whereArgs: [key]);
    return [
      for (final r in rows)
        if (HintField.byName(r['field'] as String) case final f?)
          SupplierHint(key, f, r['label'] as String, r['hits'] as int),
    ];
  }

  /// Remembers that [supplier] prints [field] after [label]. The same label
  /// again counts up; a new one replaces the old.
  Future<void> learnHint(String supplier, HintField field, String label) async {
    final key = SupplierHints.key(supplier);
    if (key.length < 3) return;
    final old = await db.query('supplier_hints',
        where: 'supplier_key = ? AND field = ?', whereArgs: [key, field.name], limit: 1);
    final hits = old.isNotEmpty && old.first['label'] == label ? (old.first['hits'] as int) + 1 : 1;
    await db.insert(
      'supplier_hints',
      {'supplier_key': key, 'supplier': supplier.trim(), 'field': field.name, 'label': label, 'hits': hits, 'updated_at': _now()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Everything learned, for Inställningar.
  Future<List<({String supplier, String key, HintField field, String label, int hits})>> allHints() async {
    final rows = await db.query('supplier_hints', orderBy: 'supplier, field');
    return [
      for (final r in rows)
        if (HintField.byName(r['field'] as String) case final f?)
          (supplier: r['supplier'] as String, key: r['supplier_key'] as String, field: f, label: r['label'] as String, hits: r['hits'] as int),
    ];
  }

  Future<void> forgetHint(String key, HintField field) =>
      db.delete('supplier_hints', where: 'supplier_key = ? AND field = ?', whereArgs: [key, field.name]);

  /// The cost type last chosen for [supplier], to suggest it again.
  Future<String?> lastCostType(String supplier) async {
    if (supplier.trim().isEmpty) return null;
    // Compared in Dart: SQLite's lower() leaves Å, Ä and Ö as they are.
    final key = TextPatterns.normalize(supplier);
    final rows = await db.query('invoices',
        columns: ['supplier', 'cost_type'], where: "cost_type != ''", orderBy: 'id DESC');
    for (final r in rows) {
      if (TextPatterns.normalize(r['supplier'] as String) == key) return r['cost_type'] as String;
    }
    return null;
  }

  Future<List<String>> knownSuppliers() async {
    final rows = await db.rawQuery("SELECT DISTINCT supplier FROM invoices WHERE supplier != ''");
    return [for (final r in rows) r['supplier'] as String];
  }

  /// "Markera som betald" / "Markera som obetald", with an audit entry.
  Future<void> setInvoicePaid(int id,
      {required bool paid, String? paidDate, PayMethod? payMethod, List<PaymentPart> split = const []}) async {
    await db.transaction((txn) async {
      await txn.update(
          'invoices',
          {
            'paid': paid ? 1 : 0,
            'paid_date': paid ? paidDate : null,
            'paid_on_paper': 0,
            // An invoice that is not paid again is booked from the bank until it is paid.
            if (!paid) 'pay_method': PayMethod.bank.name else if (payMethod != null) 'pay_method': payMethod.name,
            if (!paid || payMethod != null) 'pay_split': paid && split.length > 1 ? PaymentPart.encode(split) : null,
            'updated_at': _now(),
          },
          where: 'id = ?',
          whereArgs: [id]);
      final how = paid && payMethod != null ? ' ${payMethod.name}' : '';
      await _audit(txn, 'invoice', id, paid ? 'paid' : 'unpaid', paid ? '${paidDate ?? ''}$how'.trim() : '');
    });
  }

  /// Unpaid invoices, earliest due date first (no due date last).
  Future<List<Invoice>> unpaidInvoices() async {
    final rows = await db.query('invoices',
        where: 'paid = 0', orderBy: 'due_date IS NULL, due_date, invoice_date, id');
    return [for (final r in rows) await _invoiceFromRow(db, r)];
  }
}
