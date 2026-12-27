import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../app/settings_keys.dart';
import '../domain/company_pair.dart';
import '../domain/dates.dart';
import '../domain/license.dart';
import '../domain/closed_days.dart';
import '../domain/models.dart';
import '../domain/pay_method.dart';
import '../domain/money.dart';
import '../domain/tax_estimate.dart';
import '../domain/supplier_hints.dart';
import '../domain/text_patterns.dart';
import '../domain/vat.dart';
import '../domain/z_report_parser.dart';

part 'repository/license_store.dart';
part 'repository/company_store.dart';
part 'repository/category_store.dart';
part 'repository/label_store.dart';
part 'repository/scan_store.dart';
part 'repository/sales_store.dart';
part 'repository/invoice_store.dart';
part 'repository/online_store.dart';
part 'repository/sales_invoice_store.dart';
part 'repository/payslip_store.dart';
part 'repository/tax_payment_store.dart';
part 'repository/overview_store.dart';

String _now() => DateTime.now().toIso8601String();

Money? _money(Object? ore) => ore is int ? Money(ore) : null;

/// What every part of the repository shares: the database, the clock, settings, the
/// audit log and the row helpers for records.
abstract class _RepositoryBase {
  Database get db;
  DateTime Function() get now;

  // ---------- Settings ----------

  Future<String?> setting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) => db.insert(
      'settings', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<ClosedDays> closedDays() async =>
      ClosedDays.decode(await setting(SettingsKeys.closedWeekdays), await setting(SettingsKeys.closedDates),
          noTill: await boolSetting(SettingsKeys.noTill));

  Future<void> saveClosedDays(ClosedDays c) async {
    await setSetting(SettingsKeys.closedWeekdays, c.encodeWeekdays());
    await setSetting(SettingsKeys.closedDates, c.encodeDates());
  }

  Future<bool> boolSetting(String key, {bool fallback = false}) async {
    final v = await setting(key);
    return v == null ? fallback : v == '1';
  }

  Future<void> setBoolSetting(String key, bool value) => setSetting(key, value ? '1' : '0');

  Future<DailySales?> _loadDaily(DatabaseExecutor ex, int id) async {
    final rows = await ex.query('daily_sales', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _dailyFromRow(ex, rows.first);
  }


  Future<DailySales> _dailyFromRow(DatabaseExecutor ex, Map<String, Object?> r) async {
    final id = r['id'] as int;
    final items = await ex.query('daily_sales_items',
        where: 'daily_sales_id = ?', whereArgs: [id], orderBy: 'position');
    return DailySales(
      id: id,
      businessDate: r['business_date'] as String,
      zNumber: r['z_number'] as String?,
      reportedTotal: Money(r['reported_total_ore'] as int),
      card: _money(r['card_ore']),
      cash: _money(r['cash_ore']),
      note: r['note'] as String,
      items: [
        for (final i in items)
          SalesItem(
            categoryId: i['category_id'] as int?,
            categoryName: i['category_name'] as String,
            vat: VatRate(i['vat_bp'] as int),
            amount: Money(i['amount_ore'] as int),
            sourceLabel: i['source_label'] as String?,
          ),
      ],
      meta: _meta(r),
    );
  }

  String _dailyJson(DailySales d) => jsonEncode({
        'datum': d.businessDate,
        'z': d.zNumber,
        'rapporterad_ore': d.reportedTotal.ore,
        'poster': [
          for (final i in d.items)
            {'kategori': i.categoryName, 'moms_bp': i.vat.basisPoints, 'ore': i.amount.ore},
        ],
      });

  Future<Invoice?> _loadInvoice(DatabaseExecutor ex, int id) async {
    final rows = await ex.query('invoices', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _invoiceFromRow(ex, rows.first);
  }

  Future<Invoice> _invoiceFromRow(DatabaseExecutor ex, Map<String, Object?> r) async {
    final id = r['id'] as int;
    final vat = await ex.query('invoice_vat',
        where: 'invoice_id = ?', whereArgs: [id], orderBy: 'vat_bp DESC');
    return Invoice(
      id: id,
      invoiceDate: r['invoice_date'] as String,
      supplier: r['supplier'] as String,
      invoiceNumber: r['invoice_number'] as String,
      total: Money(r['total_ore'] as int),
      vatTotal: Money(r['vat_total_ore'] as int),
      vatCalculated: (r['vat_calculated'] as int) == 1,
      dueDate: r['due_date'] as String?,
      ocrReference: r['ocr_reference'] as String,
      paid: (r['paid'] as int? ?? 0) == 1,
      paidDate: r['paid_date'] as String?,
      paidOnPaper: r['paid_on_paper'] == 1,
      bankgiro: r['bankgiro'] as String? ?? '',
      plusgiro: r['plusgiro'] as String? ?? '',
      costType: r['cost_type'] as String? ?? '',
      euPurchase: r['eu_purchase'] as String? ?? '',
      fxNote: r['fx_note'] as String? ?? '',
      payMethod: PayMethod.parse(r['pay_method'] as String?),
      paymentSplit: PaymentPart.decode(r['pay_split'] as String?),
      vatLines: [
        for (final v in vat)
          InvoiceVatLine(
            rate: VatRate(v['vat_bp'] as int),
            vat: Money(v['vat_ore'] as int),
            net: v['net_ore'] == null ? null : Money(v['net_ore'] as int),
            gross: v['gross_ore'] == null ? null : Money(v['gross_ore'] as int),
            calculated: (v['calculated'] as int) == 1,
          ),
      ],
      meta: _meta(r),
    );
  }

  String _invoiceJson(Invoice i) => jsonEncode({
        'datum': i.invoiceDate,
        'leverantor': i.supplier,
        'fakturanr': i.invoiceNumber,
        'betald': i.paid,
        'betaldatum': i.paidDate,
        'betalsatt': i.payMethod.name,
        if (i.paymentSplit.length > 1) 'betaldelar': [for (final p in i.paymentSplit) {'satt': p.method.name, 'ore': p.amount.ore}],
        'summa_ore': i.total.ore,
        'moms_ore': i.vatTotal.ore,
        'moms': [
          for (final l in i.vatLines) {'bp': l.rate.basisPoints, 'ore': l.vat.ore},
        ],
      });

  // ---------- Shared ----------

  RecordMeta _meta(Map<String, Object?> r) => RecordMeta(
        source: RecordSource.values.firstWhere((s) => s.name == r['source'],
            orElse: () => RecordSource.manual),
        manuallyEdited: (r['manually_edited'] as int) == 1,
        confirmed: (r['confirmed'] as int) == 1,
        scanId: r['scan_id'] as int?,
        createdAt: DateTime.tryParse(r['created_at'] as String),
        updatedAt: DateTime.tryParse(r['updated_at'] as String),
      );

  Future<void> _audit(DatabaseExecutor ex, String entity, int? id, String action, String details) =>
      ex.insert('audit_log', {
        'entity': entity,
        'entity_id': id,
        'action': action,
        'details': details,
        'at': _now(),
      });

  Future<List<Map<String, Object?>>> auditFor(String entity, int id) => db.query('audit_log',
      where: 'entity = ? AND entity_id = ?', whereArgs: [entity, id], orderBy: 'id');
}

/// All reads and writes to the local database. Accounting records are only
/// written through the `save*` methods, which the UI calls exclusively from
/// the user's "Godkänn och spara" action.
class Repository extends _RepositoryBase
    with
        _CompanyStore,
        _LicenseStore,
        _CategoryStore,
        _LabelStore,
        _ScanStore,
        _SalesStore,
        _PayslipStore,
        _TaxPaymentStore,
        _InvoiceStore,
        _OnlineStore,
        _SalesInvoiceStore,
        _OverviewStore {
  @override
  final Database db;
  /// [now] is the clock the licence is judged by; tests set it, so a trial dated in the
  /// past does not end by itself.
  @override
  final DateTime Function() now;
  Repository(this.db, {DateTime Function()? now}) : now = now ?? DateTime.now;

  static String normalizeLabel(String label) => TextPatterns.normalize(label);
}
