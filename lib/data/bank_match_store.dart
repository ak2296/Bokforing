import 'dart:convert';

import '../domain/bank_check.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import 'repository.dart';

const _key = 'bank_match';

/// What the owner's last bank files said about the Z-reports and the invoices paid from
/// the bank or by card: only yes or no per Z-report day and per invoice. Nothing else
/// from the bank file (text, amounts, balances) is kept.
class BankMatchFlags {
  /// Z-report day (ISO) to whether a deposit was found.
  final Map<String, bool> z;

  /// Invoice id to whether a payment was found.
  final Map<int, bool> invoices;
  const BankMatchFlags({this.z = const {}, this.invoices = const {}});

  bool get isEmpty => z.isEmpty && invoices.isEmpty;

  /// "3 av 4": Z-report days with card takings that a deposit was found for. "–" when
  /// no bank file has been read for these days.
  String zText(List<DailySales> sales) {
    final days = [for (final d in sales) if ((d.card ?? Money.zero) > Money.zero) d.businessDate];
    if (days.isEmpty || !days.any(z.containsKey)) return '–';
    return '${days.where((d) => z[d] == true).length} av ${days.length}';
  }

  /// "4 av 5": invoices and receipts paid from the bank or by card that a payment in the
  /// bank file was found for.
  String invoiceText(List<Invoice> list) {
    final ids = [for (final i in list) if (i.paid && i.bankPart > Money.zero && i.id != null) i.id!];
    if (ids.isEmpty || !ids.any(invoices.containsKey)) return '–';
    return '${ids.where((i) => invoices[i] == true).length} av ${ids.length}';
  }
}

Future<BankMatchFlags> loadBankMatch(Repository repo) async {
  final raw = await repo.setting(_key);
  if (raw == null || raw.isEmpty) return const BankMatchFlags();
  try {
    final json = jsonDecode(raw) as Map;
    return BankMatchFlags(
      z: {for (final e in (json['z'] as Map? ?? {}).entries) '${e.key}': e.value == true},
      invoices: {for (final e in (json['i'] as Map? ?? {}).entries) if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): e.value == true},
    );
  } catch (_) {
    return const BankMatchFlags();
  }
}

const _okKey = 'bank_ok';

/// What the owner approved by hand although the bank file did not show it, for example
/// card takings that the card company pays out in the next month. Z-report days (ISO) and
/// invoice ids. Kept across bank files so the answer stays "stämmer" everywhere.
class BankApprovals {
  final Set<String> days;
  final Set<int> invoices;
  const BankApprovals({this.days = const {}, this.invoices = const {}});
}

Future<BankApprovals> loadBankApprovals(Repository repo) async {
  final raw = await repo.setting(_okKey);
  if (raw == null || raw.isEmpty) return const BankApprovals();
  try {
    final j = jsonDecode(raw) as Map;
    return BankApprovals(
      days: {for (final d in (j['z'] as List? ?? [])) '$d'},
      invoices: {for (final i in (j['i'] as List? ?? [])) if (i is num) i.toInt()},
    );
  } catch (_) {
    return const BankApprovals();
  }
}

/// Approves ([ok] true) or takes back the approval of Z-report [days] and invoice [ids].
/// An approved item counts as found in every check; taking it back leaves it as not found
/// until a bank file shows it.
Future<void> setBankApproval(Repository repo, {List<String> days = const [], List<int> ids = const [], required bool ok}) async {
  final a = await loadBankApprovals(repo);
  final d = {...a.days}, i = {...a.invoices};
  if (ok) {
    d.addAll(days);
    i.addAll(ids);
  } else {
    d.removeAll(days);
    i.removeAll(ids);
  }
  await repo.setSetting(_okKey, jsonEncode({'z': d.toList(), 'i': i.toList()}));
  await saveBankMatch(repo, z: {for (final x in days) x: ok}, invoices: {for (final x in ids) x: ok});
}

const _checkKey = 'bank_check';

/// The last bank file's answers with the reason for each "not found", so the card on
/// Försäljning and on Utgifter can show what did not match without the file.
Future<BankCheckResult?> loadBankCheck(Repository repo) async {
  final raw = await repo.setting(_checkKey);
  if (raw == null || raw.isEmpty) return null;
  try {
    return BankCheckResult.fromJson(jsonDecode(raw) as Map);
  } catch (_) {
    return null;
  }
}

Future<void> saveBankCheck(Repository repo, BankCheckResult r) => repo.setSetting(_checkKey, r.toJson());

/// Adds the newest answers to what is already kept.
Future<void> saveBankMatch(Repository repo, {Map<String, bool> z = const {}, Map<int, bool> invoices = const {}}) async {
  final old = await loadBankMatch(repo);
  await repo.setSetting(
    _key,
    jsonEncode({
      'z': {...old.z, ...z},
      'i': {for (final e in {...old.invoices, ...invoices}.entries) '${e.key}': e.value},
    }),
  );
}
