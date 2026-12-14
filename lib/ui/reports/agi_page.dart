import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../data/agi_contact_store.dart';
import '../../data/repository.dart';
import '../../domain/agi.dart';
import '../../domain/dates.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/report_period.dart';
import '../app_icons.dart';
import '../harvest.dart'; // HARVEST
import '../theme.dart';
import '../widgets/tax_payment_card.dart';
import 'report_hero.dart';

const _infoUrl = 'https://skatteverket.se/foretag/arbetsgivare/lamnaarbetsgivardeklaration.4.2cf1b5cd163796a5c8bf20e.html';
const _numbersKey = 'agi_numbers';

String _kr(int v) => Money.kr(v).format(unit: false, compact: true);

/// "Arbetsgivardeklaration": the month's lönebesked as the XML file Skatteverket's
/// e-service takes. Quee sends nothing; the owner uploads and signs there.
class AgiPage extends StatefulWidget {
  final ReportPeriod period;
  final BusinessProfile profile;
  const AgiPage({super.key, required this.period, required this.profile});

  @override
  State<AgiPage> createState() => _AgiPageState();
}

class _AgiPageState extends State<AgiPage> {
  AgiReturn? _r;
  AgiContact _contact = const AgiContact();
  bool _busy = false;

  Repository get _repo => AppScope.read(context).repo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = _repo;
    final from = widget.period.fromDate;
    final slips = await repo.payslipsBetween(widget.period.from, widget.period.to);
    final contact = await loadAgiContact(repo);
    if (mounted) {
      setState(() {
        _r = AgiReturn.fromPayslips(from.year, from.month, slips);
        _contact = contact;
      });
    }
  }

  Future<void> _editContact() async {
    final c = await showAgiContactDialog(context, _contact);
    if (c == null || !mounted) return;
    await saveAgiContact(_repo, c);
    if (mounted) setState(() => _contact = c);
  }

  /// Each person keeps the same specifikationsnummer for good, so a corrected
  /// file replaces the earlier uppgift instead of adding one.
  Future<List<int>> _bytes(AgiReturn r, String employer) async {
    final repo = _repo;
    final numbers = <String, int>{
      for (final e in (jsonDecode(await repo.setting(_numbersKey) ?? '{}') as Map<String, dynamic>).entries) e.key: e.value as int,
    };
    for (final person in r.persons) {
      numbers.putIfAbsent(person.id!, () => numbers.length + 1);
    }
    await repo.setSetting(_numbersKey, jsonEncode(numbers));
    return r.toBytes(employer: employer, contact: _contact, numbers: numbers, created: DateTime.now());
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(AgiReturn r, String employer) => _run(() async {
        final bytes = await _bytes(r, employer);
        final saved = await FilePicker.saveFile(dialogTitle: 'Spara filen', fileName: SwedishDates.datedFileName(r.fileName, DateTime.now()), bytes: Uint8List.fromList(bytes));
        if (saved != null && mounted) {
          showHarvestDone(context, HarvestDone.coins, title: 'Filen är sparad', text: 'Lämna in den hos Skatteverket.'); // HARVEST
        }
      });

  Future<void> _share(AgiReturn r, String employer) => _run(() async {
        final dir = await getTemporaryDirectory();
        final file = File(p.join(dir.path, SwedishDates.datedFileName(r.fileName, DateTime.now())));
        await file.writeAsBytes(await _bytes(r, employer), flush: true);
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/xml')], subject: 'Arbetsgivardeklaration ${widget.period.title}'));
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final period = widget.period;
    final r = _r;
    final monthly = period.kind == PeriodKind.month;
    final employer = employerId(widget.profile.orgNumber, period.fromDate.year);
    final noId = r?.persons.where((x) => x.id == null).map((x) => x.name).toList() ?? const <String>[];
    final differs = r?.persons.where((x) => x.feeDiffers).toList() ?? const <AgiPerson>[];
    final ready = monthly && r != null && employer != null && noId.isEmpty && r.persons.isNotEmpty;
    final canSend = ready && _contact.complete && !_busy;

    Widget line(String a, String b, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(a, style: bold ? t.titleSmall : t.bodyMedium)),
            Text(b, style: (bold ? t.titleSmall : t.bodyMedium)?.merge(moneyStyle)),
          ]),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Arbetsgivardeklaration')),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                ReportHero(
                  color: AppTheme.accounting,
                  label: 'Att betala för ${period.title}',
                  value: monthly ? '${_kr(r.toPay)} kr' : 'Välj en månad',
                  chips: [
                    ('Senast', monthly ? SwedishDates.mediumDay(SwedishDates.iso(r.dueDate)) : '–'),
                    ('Anställda', '${r.persons.length}'),
                  ],
                ),
                const SizedBox(height: 10),
                if (monthly)
                  TaxPaymentCard(
                    kind: TaxPayment.agi,
                    tag: '${period.fromDate.year}-${period.fromDate.month.toString().padLeft(2, '0')}',
                    expected: Money.kr(r.toPay),
                    expectedTax: Money.kr(r.totalTax),
                  ),
                if (!monthly)
                  const _Notice('Arbetsgivardeklarationen lämnas varje månad. Välj Månad högst upp på rapportsidan.')
                else if (r.persons.isEmpty)
                  const _Notice('Inga lönebesked med utbetalningsdag den här månaden. Skanna lönebeskeden först.')
                else ...[
                  if (employer == null) const _Notice('Företagets organisationsnummer saknas eller är fel.'),
                  if (noId.isNotEmpty) _Notice('Personnummer saknas för ${noId.join(', ')}. Öppna lönebeskedet och fyll i det.'),
                  for (final x in differs)
                    _Notice('${x.name}: pappret säger ${_kr(x.printedFee.ore ~/ 100)} kr i arbetsgivaravgift, Quee räknar ${_kr(x.fee.ore ~/ 100)} kr. Filen följer Quees siffra.'),
                  if (!r.knownYear) const _Notice('Quee har avgifterna för 2026 och 2027. Kontrollera dem för det här året.'),
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final x in r.persons) ...[
                          Text(x.name.isEmpty ? 'Utan namn' : x.name, style: t.titleSmall?.copyWith(color: AppTheme.accountingInk)),
                          line('Bruttolön', _kr(x.gross.ore ~/ 100)),
                          line('Avdragen skatt', _kr(x.tax.ore ~/ 100)),
                          line('Arbetsgivaravgift', _kr(x.fee.ore ~/ 100)),
                          Divider(color: AppTheme.hairline, height: 20),
                        ],
                        line('Avdragen skatt', '${_kr(r.totalTax)} kr'),
                        line('Arbetsgivaravgifter', '${_kr(r.totalFee)} kr'),
                        line('Att betala till skattekontot', '${_kr(r.toPay)} kr', bold: true),
                      ]),
                    ),
                  ),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(AppIcons.edit, color: AppTheme.accountingInk),
                      title: Text(_contact.complete ? _contact.name : 'Fyll i kontaktperson'),
                      subtitle: Text(_contact.complete ? '${_contact.phone} · ${_contact.email}' : 'Namn, telefon och e-post. Skatteverket kräver det.'),
                      onTap: _editContact,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.accounting, foregroundColor: Colors.white),
                    icon: const Icon(AppIcons.save, size: 18),
                    label: const Text('Spara filen'),
                    onPressed: canSend ? () => _save(r, employer) : null,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(AppIcons.mail, size: 18),
                    label: const Text('Dela filen'),
                    onPressed: canSend ? () => _share(r, employer) : null,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(AppIcons.openOutside, size: 18),
                    label: const Text('Öppna Skatteverkets sida'),
                    onPressed: () => launchUrl(Uri.parse(_infoUrl), mode: LaunchMode.externalApplication),
                  ),
                  const SizedBox(height: 12),
                  Text(
                      'Ladda upp filen hos Skatteverket, kontrollera siffrorna och skriv under med e-legitimation. Betala till skattekontot senast datumet ovan. Förmåner, frånvaro och sjuklön ingår inte i filen.',
                      style: t.bodySmall),
                ],
              ],
            ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice(this.text);

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.warningTint,
          border: Border.all(color: AppTheme.warningBorder),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(AppIcons.warning, size: 20, color: AppTheme.warning),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: AppTheme.warning, fontSize: 13.5, height: 1.35))),
        ]),
      );
}

/// The contact person the file asks for. Returns the new one, or null when cancelled.
Future<AgiContact?> showAgiContactDialog(BuildContext context, AgiContact current) async {
  final name = TextEditingController(text: current.name);
  final phone = TextEditingController(text: current.phone);
  final email = TextEditingController(text: current.email);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Kontaktperson'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Namn')),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon')),
          const SizedBox(height: 8),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-post')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Spara')),
      ],
    ),
  );
  if (ok != true) return null;
  return AgiContact(name: name.text.trim(), phone: phone.text.trim(), email: email.text.trim());
}
