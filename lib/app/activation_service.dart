import '../data/activation_cloud.dart';
import '../data/repository.dart';
import '../domain/company_pair.dart';
import '../domain/dates.dart';
import '../domain/license.dart';
import '../domain/models.dart';
import 'settings_keys.dart';

/// The activation order: sent from the company in Företag, with the one-week
/// trial, and the code that comes back activates the app by itself.
class ActivationService {
  final Repository repo;
  final ActivationCloud cloud;
  final LicenseChecker checker;
  ActivationService(this.repo, this.cloud, {this.checker = const LicenseChecker()});

  static String? companyProblem(String name, String org) {
    if (name.trim().isEmpty) return 'Fyll i företagsnamn under Inställningar → Företagsuppgifter.';
    if (CompanyPair.orgValid(org)) return null;
    final digits = CompanyPair.normalizeOrg(org).length;
    return digits == 10
        ? 'Organisationsnumret stämmer inte med kontrollsiffran. Kontrollera siffrorna under Inställningar → Företagsuppgifter.'
        : 'Organisationsnumret ska ha 10 siffror, nu $digits. Ändra det under Inställningar → Företagsuppgifter.';
  }

  /// Why an order cannot be sent yet, or null. Besides [companyProblem], the owner
  /// needs the address and e-mail for the invoice.
  static String? orderProblem(BusinessProfile p) {
    final company = companyProblem(p.name, p.orgNumber);
    if (company != null) return company;
    final missing = [
      if (p.address.trim().isEmpty) 'adress',
      if (p.postCode.trim().isEmpty) 'postnummer',
      if (p.city.trim().isEmpty) 'ort',
      if (!p.email.contains('@')) 'e-post',
    ];
    return missing.isEmpty ? null : 'Fyll i ${missing.join(', ')} under Inställningar → Företagsuppgifter. Det behövs för fakturan.';
  }

  /// Sends the order for the company in Företag. Null when sent, else why not.
  Future<String?> placeOrder() async {
    final p = await repo.profile();
    final problem = orderProblem(p);
    if (problem != null) return problem;
    try {
      final r = await cloud.order(p.name, p.orgNumber, street: p.address, zip: p.postCode, city: p.city, email: p.email);
      await repo.saveOrder(r.id, p.name, p.orgNumber);
      final start = r.trialStart;
      if (start != null) {
        await repo.startTrial(SwedishDates.iso(start.add(const Duration(days: ActivationCloud.trialDays))), p.name, p.orgNumber);
      }
      return null;
    } on CloudException catch (e) {
      return e.message;
    }
  }

  /// Asks the server about the order. When the owner has sent the code it is
  /// activated and the order is closed. [status] is '' when nothing is known.
  /// Without an open order an activated phone asks once a day whether the owner
  /// has sent a new code with another last day, and takes it: [changed].
  Future<({bool activated, String status, bool changed})> collect({DateTime? now}) async {
    await syncAddress(now: now);
    final o = await repo.order();
    if (o == null) return (activated: false, status: '', changed: await _newerCode(now ?? DateTime.now()));
    try {
      final a = await cloud.answer(o.id);
      if (a == null) return (activated: false, status: '', changed: false);
      if (a.status == 'skickad' && a.code.isNotEmpty && await repo.activateLicense(a.code) == null) {
        await repo.saveOrder('', '', '');
        return (activated: true, status: a.status, changed: false);
      }
      return (activated: false, status: a.status, changed: false);
    } on CloudException {
      return (activated: false, status: '', changed: false);
    }
  }

  /// Sends the company card's address and e-mail to this phone's orders: once a day, and again when
  /// it changes. Only a phone that has ordered or been activated. Never stops anything.
  Future<void> syncAddress({DateTime? now}) async {
    try {
      final o = await repo.order();
      final code = await repo.setting(SettingsKeys.licenseCode);
      if ((o == null || o.id.isEmpty) && (code == null || code.isEmpty)) return;
      final p = await repo.profile();
      if (p.address.trim().isEmpty && p.postCode.trim().isEmpty && p.city.trim().isEmpty && p.email.trim().isEmpty) return;
      final key = '${p.address.trim()}|${p.postCode.trim()}|${p.city.trim()}|${p.email.trim()}|${SwedishDates.iso(now ?? DateTime.now())}';
      if (await repo.setting(SettingsKeys.addressSent) == key) return;
      if (await cloud.syncAddress(org: p.orgNumber, street: p.address, zip: p.postCode, city: p.city, email: p.email)) {
        await repo.setSetting(SettingsKeys.addressSent, key);
      }
    } catch (_) {
      // Tried again at the next start.
    }
  }

  Future<bool> _newerCode(DateTime now) async {
    final current = await repo.setting(SettingsKeys.licenseCode);
    final today = SwedishDates.iso(now);
    if (current == null || current.isEmpty || await repo.setting(SettingsKeys.codeCheckedOn) == today) return false;
    final code = await cloud.newestCode();
    if (code == null) return false;
    await repo.setSetting(SettingsKeys.codeCheckedOn, today);
    if (code.replaceAll(RegExp(r'\s'), '') == current) return false;
    // A shorter last day counts too: the owner decides, also a day already past.
    return await repo.activateLicense(code, checker: checker, allowExpired: true) == null;
  }
}
