part of '../repository.dart';

/// Company settings: form, tax estimate, fiscal year, own names, profile and VAT rates.
mixin _CompanyStore on _RepositoryBase {
  /// Enskild firma or aktiebolag; null until chosen.
  Future<CompanyForm?> companyForm() async => CompanyForm.parse(await setting(SettingsKeys.companyForm));

  Future<void> setCompanyForm(CompanyForm form) => setSetting(SettingsKeys.companyForm, form.name);

  /// The tax estimate shown under Resultat; see [TaxEstimate].
  Future<TaxEstimate> taxEstimate() async => TaxEstimate(
        form: await companyForm(),
        mode: await setting(SettingsKeys.taxMode) == 'amount' ? TaxMode.amount : TaxMode.percent,
        percentTenths: int.tryParse(await setting(SettingsKeys.taxPercent) ?? '') ?? 300,
        yearlyAmount: Money(int.tryParse(await setting(SettingsKeys.taxAmount) ?? '') ?? 0),
      );

  Future<void> setTaxEstimate(TaxMode mode, int percentTenths, Money yearlyAmount) async {
    await setSetting(SettingsKeys.taxMode, mode == TaxMode.amount ? 'amount' : 'percent');
    await setSetting(SettingsKeys.taxPercent, '$percentTenths');
    await setSetting(SettingsKeys.taxAmount, '${yearlyAmount.ore}');
  }

  /// First month of the financial year, 1 = January (January to December).
  Future<int> fiscalStartMonth() async => int.tryParse(await setting(SettingsKeys.fiscalStartMonth) ?? '') ?? 1;

  Future<void> setFiscalStartMonth(int month) => setSetting(SettingsKeys.fiscalStartMonth, '$month');

  /// Other names the owner's company has on papers ("EXEMPEL").
  Future<List<String>> ownNames() async =>
      (await setting(SettingsKeys.ownNames) ?? '').split('\n').where((n) => n.trim().isNotEmpty).toList();

  Future<void> addOwnName(String name) async {
    final n = name.trim();
    final names = await ownNames();
    if (n.isEmpty || names.any((x) => x.toLowerCase() == n.toLowerCase())) return;
    await setSetting(SettingsKeys.ownNames, [...names, n].join('\n'));
  }

  Future<void> removeOwnName(String name) async {
    final names = await ownNames();
    await setSetting(SettingsKeys.ownNames, names.where((x) => x != name).join('\n'));
  }

  // ---------- Business profile ----------

  Future<BusinessProfile> profile() async {
    final rows = await db.query('business_profile', where: 'id = 1');
    if (rows.isEmpty) return const BusinessProfile();
    final r = rows.first;
    return BusinessProfile(
      name: r['name'] as String,
      orgNumber: r['org_number'] as String,
      address: r['address'] as String,
      postCode: (r['post_code'] as String?) ?? '',
      city: (r['city'] as String?) ?? '',
      email: (r['email'] as String?) ?? '',
    );
  }

  Future<void> saveProfile(BusinessProfile p) => db.insert(
      'business_profile',
      {
        'id': 1,
        'name': p.name.trim(),
        'org_number': p.orgNumber.trim(),
        'address': p.address.trim(),
        'post_code': p.postCode.trim(),
        'city': p.city.trim(),
        'email': p.email.trim(),
        'updated_at': _now(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- VAT rates ----------

  Future<List<VatRate>> vatRates() async {
    final rows = await db.query('vat_rates', where: 'active = 1', orderBy: 'basis_points');
    return [for (final r in rows) VatRate(r['basis_points'] as int)];
  }

  Future<void> addVatRate(VatRate rate) => db.insert(
      'vat_rates', {'basis_points': rate.basisPoints, 'active': 1},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
