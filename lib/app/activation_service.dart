import '../data/activation_cloud.dart';
import '../data/repository.dart';
import '../domain/company_pair.dart';
import '../domain/dates.dart';
import '../domain/license.dart';
import 'settings_keys.dart';

/// The activation order: sent from the company in Företag, with the one-week
/// trial, and the code that comes back activates the app by itself.
class ActivationService {
  final Repository repo;
  final ActivationCloud cloud;
  final LicenseChecker checker;
  ActivationService(this.repo, this.cloud, {this.checker = const LicenseChecker()});

  static String? companyProblem(String name, String org) => name.trim().isEmpty || !CompanyPair.orgValid(org)
      ? 'Fyll i företagsnamn och ett giltigt organisationsnummer under Inställningar → Företagsuppgifter.'
      : null;

  /// Sends the order for the company in Företag. Null when sent, else why not.
  Future<String?> placeOrder() async {
    final p = await repo.profile();
    final problem = companyProblem(p.name, p.orgNumber);
    if (problem != null) return problem;
    try {
      final r = await cloud.order(p.name, p.orgNumber, street: p.address, zip: p.postCode, city: p.city);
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
