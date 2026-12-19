import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_controller.dart';
import '../../data/accounting_settings.dart';
import '../../data/tax_due_finder.dart';
import '../../data/agi_contact_store.dart';
import '../../data/balances_store.dart';
import '../../data/eu_sales_store.dart';
import '../../data/year_ledger.dart';
import '../../data/vat_manual_store.dart';
import '../../domain/tax_matcher.dart';
import '../../domain/agi.dart';
import '../../domain/dates.dart';
import '../../domain/ledger.dart';
import '../../domain/periodic_summary.dart';
import '../../domain/sru_ink2.dart';
import '../../domain/sru_ne.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/report_period.dart';
import '../../export/moms_xml.dart';
import '../../export/skv_tables.dart';
import '../../export/table_export.dart';
import '../app_icons.dart';
import '../bank_import_page.dart';
import '../export_actions.dart';
import '../harvest.dart'; // HARVEST
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/ledger_parts.dart';
import 'agi_page.dart';
import 'moms_file_page.dart';
import 'report_hero.dart';

/// One month's arbetsgivardeklaration in the period.
class _AgiMonth {
  final ReportPeriod month;
  final AgiReturn agi;
  final TaxPayment? paid;
  const _AgiMonth(this.month, this.agi, this.paid);
}

enum SkvPart { moms, agi, other, payments }

/// The SKV tab: what is filed with and paid to Skatteverket for the period. The
/// moms (figures, file, paid), the arbetsgivardeklaration of each month in it,
/// and the way to find the payments in a bank file.
class SkvTab extends StatefulWidget {
  final ReportPeriod period;
  final Ledger ledger;
  final BusinessProfile profile;
  final SkvPart part;
  const SkvTab({super.key, required this.period, required this.ledger, required this.profile, this.part = SkvPart.moms});

  @override
  State<SkvTab> createState() => _SkvTabState();
}

class _SkvTabState extends State<SkvTab> {
  Map<int, int>? _manual;
  TaxPayment? _momsPaid;
  List<_AgiMonth> _agi = const [];
  List<TaxDue> _earlier = const [];
  List<TaxPayment> _payments = const [];
  Map<String, Set<String>> _before = const {};
  AgiContact _contact = const AgiContact();
  String _ocr = '';
  List<EuSale> _eu = const [];
  final _euKey = GlobalKey();
  final _incomeKey = GlobalKey();
  NeDraft? _ne;
  Ink2Draft? _ink2;
  TaxPayment? _yearTax;
  CompanyForm? _form;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SkvTab old) {
    super.didUpdateWidget(old);
    _load();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final period = widget.period;
    final manual = await loadVatManual(repo, period.fileTag);
    final momsPaid = await repo.taxPayment(TaxPayment.moms, period.fileTag);
    final paid = await repo.taxPaymentsOf(TaxPayment.agi);
    final agi = <_AgiMonth>[];
    final before = <String, Set<String>>{};
    final first = period.months.first;
    final months = [(first.$1, first.$2 - 1 == 0 ? 12 : first.$2 - 1), ...period.months];
    for (final (i, (y, m)) in months.indexed) {
      final from = DateTime(i == 0 && first.$2 == 1 ? y - 1 : y, m, 1);
      final slips = await repo.payslipsBetween(SwedishDates.iso(from), SwedishDates.iso(DateTime(from.year, from.month + 1, 0)));
      before['${from.year}-${from.month}'] = {for (final p in AgiReturn.fromPayslips(from.year, from.month, slips).persons) if (p.id != null) p.id!};
      if (i == 0) continue;
      final tag = '$y-${m.toString().padLeft(2, '0')}';
      if (slips.isEmpty && !paid.containsKey(tag)) continue;
      agi.add(_AgiMonth(ReportPeriod.containing(PeriodKind.month, from, period.startMonth), AgiReturn.fromPayslips(y, m, slips), paid[tag]));
    }
    final contact = await loadAgiContact(repo);
    final ocr = await repo.setting(ocrKey) ?? '';
    final payments = [for (final p in await repo.taxPaymentsBetween(period.from, period.to)) if (p.kind != TaxPayment.yearTax) p];
    final earlier = [for (final d in await openTaxDues(repo, period.from, period.from)) if (d.amount.ore > 0) d];
    final eu = await loadEuSales(repo, period.fileTag);
    final form = await repo.companyForm();
    NeDraft? ne;
    Ink2Draft? ink2;
    TaxPayment? yearTax;
    if (widget.part == SkvPart.other && form == CompanyForm.enskildFirma) {
      final ledger = await loadLedgerBetween(repo, period.yearFrom, period.yearTo);
      final profile = await repo.profile();
      ne = NeDraft.fromLedger(ledger,
          idNumber: personnummer12(profile.orgNumber, DateTime.parse(period.yearTo).year) ?? '', name: profile.name, from: period.yearFrom, to: period.yearTo);
    } else if (widget.part == SkvPart.other && form == CompanyForm.aktiebolag) {
      final ledger = await loadLedgerBetween(repo, period.yearFrom, period.yearTo);
      final profile = await repo.profile();
      final opening = await loadBalances(repo);
      final usable = !opening.isEmpty && opening.date.compareTo(period.yearTo) <= 0;
      ink2 = Ink2Draft.fromLedger(ledger,
          idNumber: employerId(profile.orgNumber, DateTime.parse(period.yearTo).year) ?? '',
          name: profile.name,
          from: period.yearFrom,
          to: period.yearTo,
          opening: usable ? opening : null,
          balanceLedger: usable ? await loadLedgerBetween(repo, opening.date, period.yearTo) : null);
      yearTax = await repo.taxPayment(TaxPayment.yearTax, period.yearTo.substring(0, 4));
    }
    if (mounted) {
      setState(() {
        _eu = eu;
        _ne = ne;
        _ink2 = ink2;
        _yearTax = yearTax;
        _form = form;
        _payments = payments;
        _before = before;
        _contact = contact;
        _ocr = ocr;
        _manual = manual;
        _momsPaid = momsPaid;
        _agi = agi;
        _earlier = earlier;
      });
    }
  }

  Future<void> _openEarlier(TaxDue d) async {
    if (d.kind == TaxPayment.agi) return _open(_agiPage(d.tag));
    final repo = AppScope.read(context).repo;
    var kind = (await loadAccounting(repo)).kind;
    if (!VatReturn.supports(kind)) kind = PeriodKind.quarter;
    final p = ReportPeriod.containing(kind, DateTime.parse(d.periodEnd), widget.period.startMonth);
    final ledger = await loadLedgerBetween(repo, p.from, p.to);
    if (mounted) _open(MomsFilePage(period: p, ledger: ledger, profile: widget.profile));
  }

  Future<void> _editManual() async {
    final result = await Navigator.of(context).push<Map<int, int>>(MaterialPageRoute(builder: (_) => VatManualPage(initial: _manual ?? {})));
    if (result == null || !mounted) return;
    await saveVatManual(AppScope.read(context).repo, widget.period.fileTag, result);
    if (mounted) setState(() => _manual = result);
  }

  Future<void> _editContact() async {
    final c = await showAgiContactDialog(context, _contact);
    if (c == null || !mounted) return;
    await saveAgiContact(AppScope.read(context).repo, c);
    if (mounted) setState(() => _contact = c);
  }

  /// One month: opens its page. Several: pick the month first.
  Future<void> _openAgi() async {
    if (_agi.length == 1) return _open(AgiPage(period: _agi.first.month, profile: widget.profile));
    final chosen = await showModalBottomSheet<_AgiMonth>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Align(alignment: Alignment.centerLeft, child: Text('Välj månad', style: Theme.of(c).textTheme.titleMedium))),
          for (final a in _agi)
            ListTile(
              title: Text(SwedishDates.capitalize(SwedishDates.months[a.month.fromDate.month - 1])),
              subtitle: Text(a.paid != null ? 'Betald ${SwedishDates.mediumDay(a.paid!.paidDate)}' : 'Senast ${SwedishDates.mediumDay(SwedishDates.iso(a.agi.dueDate))}'),
              trailing: Text(Money.kr(a.paid != null ? a.paid!.amount.ore ~/ 100 : a.agi.toPay).format(compact: true), style: moneyStyle),
              onTap: () => Navigator.pop(c, a),
            ),
        ]),
      ),
    );
    if (chosen != null && mounted) _open(AgiPage(period: chosen.month, profile: widget.profile));
  }

  /// The periodisk sammanställning of the period, or null when the period is not a month
  /// or a calendar quarter.
  PeriodicSummary? _summary() {
    final period = widget.period;
    final from = period.fromDate;
    final String code;
    if (period.kind == PeriodKind.month) {
      code = PeriodicSummary.monthCode(from.year, from.month);
    } else if (period.kind == PeriodKind.quarter && const [1, 4, 7, 10].contains(from.month)) {
      code = PeriodicSummary.quarterCode(from.year, (from.month - 1) ~/ 3 + 1);
    } else {
      return null;
    }
    return PeriodicSummary(vatNumber: PeriodicSummary.vatNumberOf(widget.profile.orgNumber) ?? '', periodCode: code, contact: _contact, rows: _eu);
  }

  Future<void> _saveEuRows(List<EuSale> rows) async {
    await saveEuSales(AppScope.read(context).repo, widget.period.fileTag, rows);
    if (mounted) setState(() => _eu = rows);
  }

  Future<void> _editSale([int? index]) async {
    final result = await showDialog<EuSale>(context: context, builder: (_) => _SaleDialog(current: index == null ? null : _eu[index]));
    if (result == null || !mounted) return;
    final rows = [..._eu];
    index == null ? rows.add(result) : rows[index] = result;
    await _saveEuRows(rows);
  }

  Future<void> _removeSale(int index) => _saveEuRows([..._eu]..removeAt(index));

  Future<void> _saveEuFile(PeriodicSummary s) async {
    final name = SwedishDates.datedFileName(s.fileName, DateTime.now());
    final saved = await FilePicker.saveFile(dialogTitle: 'Spara filen', fileName: name, bytes: s.toBytes());
    if (saved != null && mounted) {
      showHarvestDone(context, HarvestDone.coins, title: 'Filen är sparad', text: 'Lämna in den hos Skatteverket, under Filöverföring.'); // HARVEST
    }
  }

  Future<void> _shareEuFile(PeriodicSummary s) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, SwedishDates.datedFileName(s.fileName, DateTime.now())));
    await file.writeAsBytes(s.toBytes(), flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'text/csv')], subject: 'Periodisk sammanställning ${widget.period.title}'));
  }

  void _scrollTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  /// The sender of the SRU file: the company's own address from the company card.
  SruSender? _sender() {
    final profile = widget.profile;
    final nr = profile.postCode.replaceAll(RegExp(r'\D'), '');
    var post = (nr.length == 5 && profile.city.trim().isNotEmpty) ? (nr, profile.city.trim()) : null;
    // An address typed in one line before the card had its own fields.
    post ??= SruSender.parsePost(profile.address);
    if (post == null) return null;
    return SruSender(name: profile.name, address: profile.address, postnummer: post.$1, postort: post.$2, contact: _contact);
  }

  Future<void> _editPost() async {
    final profile = widget.profile;
    final parsed = _sender();
    final street = TextEditingController(text: profile.address);
    final nr = TextEditingController(text: parsed?.postnummer ?? '');
    final ort = TextEditingController(text: parsed?.postort ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Företagets adress'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: street, decoration: const InputDecoration(labelText: 'Gatuadress')),
            const SizedBox(height: 8),
            TextField(controller: nr, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Postnummer, 5 siffror')),
            const SizedBox(height: 8),
            TextField(controller: ort, decoration: const InputDecoration(labelText: 'Postort')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Spara')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final c = AppScope.read(context);
    await c.repo.saveProfile(profile.copyWith(address: street.text, postCode: nr.text.replaceAll(RegExp(r'\D'), ''), city: ort.text));
    c.dataChanged();
  }

  SruFiles? _sru() {
    final ne = _ne, ink2 = _ink2, sender = _sender();
    if (sender == null || sender.postnummer.length != 5) return null;
    if (ink2 != null) return ink2.problem == null ? ink2.files(sender, DateTime.now()) : null;
    if (ne == null || ne.problem != null) return null;
    return SruFiles.ne(ne, sender, DateTime.now());
  }

  /// Books (or changes) the estimated tax of the year for an aktiebolag, or removes it.
  Future<void> _bookTax(Ink2Draft d) async {
    final c = AppScope.read(context);
    final controller = TextEditingController(text: '${_yearTax != null ? _yearTax!.amount.ore ~/ 100 : d.estimatedTax}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Skatt på årets resultat'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Skatt', suffixText: 'kr')),
          const SizedBox(height: 10),
          Text('20,6 % av resultatet före skatt är ${d.estimatedTax} kr. Det bokförs som kostnad (8910) och skuld (2512) den ${SwedishDates.mediumDay(d.to)}. Det är en uppskattning: din redovisare gör den riktiga beräkningen.', style: Theme.of(x).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Avbryt')),
          FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Boka')),
        ],
      ),
    );
    final kr = int.tryParse(controller.text.replaceAll(RegExp(r'\s'), ''));
    if (ok != true || kr == null || kr <= 0 || !mounted) return;
    await c.repo.saveTaxPayment(TaxPayment(kind: TaxPayment.yearTax, tag: d.to.substring(0, 4), paidDate: d.to, amount: Money.kr(kr)));
    c.dataChanged();
    if (mounted) _load();
  }

  Future<void> _removeTax(Ink2Draft d) async {
    final c = AppScope.read(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Ta bort skatten?'),
        content: const Text('Den bokförda skatten tas bort ur bokföringen, SIE-filen och balansen. Du kan boka den igen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Behåll')),
          TextButton(style: TextButton.styleFrom(foregroundColor: AppTheme.danger), onPressed: () => Navigator.pop(x, true), child: const Text('Ta bort')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await c.repo.deleteTaxPayment(TaxPayment.yearTax, d.to.substring(0, 4));
    c.dataChanged();
    if (mounted) _load();
  }

  Future<void> _saveSru(SruFiles f) async {
    for (final (name, bytes) in [('INFO.SRU', f.infoBytes), ('BLANKETTER.SRU', f.blanketterBytes)]) {
      final saved = await FilePicker.saveFile(dialogTitle: 'Spara $name', fileName: name, bytes: bytes);
      if (saved == null) return;
    }
    if (mounted) showHarvestDone(context, HarvestDone.coins, title: 'Filerna är sparade', text: 'Lämna in båda hos Skatteverket, under Filöverföring.'); // HARVEST
  }

  Future<void> _shareSru(SruFiles f) async {
    final dir = await getTemporaryDirectory();
    final files = <XFile>[];
    for (final (name, bytes) in [('INFO.SRU', f.infoBytes), ('BLANKETTER.SRU', f.blanketterBytes)]) {
      final file = File(p.join(dir.path, name));
      await file.writeAsBytes(bytes, flush: true);
      files.add(XFile(file.path, mimeType: 'text/plain'));
    }
    await SharePlus.instance.share(ShareParams(files: files, subject: 'Inkomstdeklaration, bilaga NE'));
  }

  Future<void> _editOcr() async {
    final controller = TextEditingController(text: _ocr);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('OCR-nummer'),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Företagets OCR-nummer, 13 siffror')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Spara')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final digits = controller.text.replaceAll(RegExp(r'\D'), '');
    await AppScope.read(context).repo.setSetting(ocrKey, digits);
    if (mounted) setState(() => _ocr = digits);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load();
  }

  /// "Till Skatteverket" in the colour of the hero above it.
  ButtonStyle get _heroButton => FilledButton.styleFrom(backgroundColor: AppTheme.compare, foregroundColor: Colors.white);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final manual = _manual;
    if (manual == null) return const Center(child: CircularProgressIndicator());
    final period = widget.period;
    final r = VatReturn.fromLedger(widget.ledger, period, '', manual: manual);
    final out = r.toPay + r.input;
    final supported = VatReturn.supports(period.kind);
    String kr(int v) => Money.kr(v).format(compact: true);
    Widget row(String label, int v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [Expanded(child: Text(label)), Text(kr(v), style: moneyStyle)]),
        );

    final agiLeft = _agi.where((a) => a.paid == null).fold(0, (s, a) => s + a.agi.toPay);
    final table = vatBasisTable(widget.ledger, period.title);

    final paidSum = _payments.fold(0, (s, p) => s + p.amount.ore ~/ 100);
    final agiTax = _agi.fold(0, (s, a) => s + a.agi.totalTax);
    final agiFee = _agi.fold(0, (s, a) => s + a.agi.totalFee);

    final byPerson = <String, AgiPerson>{};
    for (final a in _agi) {
      for (final p in a.agi.persons) {
        final key = p.id ?? 'namn:${p.name.toLowerCase()}';
        final old = byPerson[key];
        byPerson[key] = old == null
            ? p
            : AgiPerson(name: old.name, id: old.id, gross: old.gross + p.gross, tax: old.tax + p.tax, fee: old.fee + p.fee, printedFee: old.printedFee + p.printedFee);
      }
    }
    final persons = byPerson.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    final agiTable = agiUnderlag(period.title, [for (final a in _agi) a.agi]);
    final paymentsTable = taxPaymentsTable(period.title, _payments, taxPaymentLabel);
    final dueItems = <_Due>[
      // Not marked as paid from before this period: still to pay.
      for (final d in _earlier)
        _Due(d.kind == TaxPayment.agi ? AppIcons.people : AppIcons.cloudUpload, d.label,
            d.dueDate == null ? 'Tidigare period' : 'Senast ${SwedishDates.mediumDay(d.dueDate!)}', d.amount.ore ~/ 100, () => _openEarlier(d)),
      if (supported && _momsPaid == null && r.toPay != 0)
        _Due(AppIcons.cloudUpload, 'Moms ${period.title}', 'Lämna momsfilen och markera betalningen', r.toPay,
            () => _open(MomsFilePage(period: period, ledger: widget.ledger, profile: widget.profile))),
      for (final a in _agi)
        if (a.paid == null && a.agi.toPay > 0)
          _Due(AppIcons.people, 'Arbetsgivardeklaration ${SwedishDates.months[a.month.fromDate.month - 1]}',
              'Senast ${SwedishDates.mediumDay(SwedishDates.iso(a.agi.dueDate))}', a.agi.toPay, () => _open(AgiPage(period: a.month, profile: widget.profile))),
    ];
    final dueTotal = dueItems.fold(0, (s, d) => s + d.amount);
    final nextDue = _agi.where((a) => a.paid == null && a.agi.toPay > 0).map((a) => a.agi.dueDate).fold<DateTime?>(null, (m, d) => m == null || d.isBefore(m) ? d : m);
    final summary = _summary();
    final ne = _ne;
    final sru = _sru();
    final incomeTax = <Widget>[
      if (period.to != period.yearTo)
        const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Lämnas en gång om året, för hela räkenskapsåret. Välj årets sista period ovan.'))
      else if (_form == null)
        const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Välj företagsform under Inställningar, företagskortet, så visas rätt deklaration.'))
      else if (_form == CompanyForm.aktiebolag)
        ..._ink2 == null
            ? [const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())]
            : _ink2Section(_ink2!, sru)
      else if (ne != null) ...[
        HarvestReadyView([
          ('Räkenskapsåret är slut', DateTime.parse(period.yearTo).isBefore(DateTime.now())),
          ('Personnummer finns', ne.idNumber.length == 12),
          ('Postnummer och postort finns', _sender() != null),
        ], hints: const {
          'Räkenskapsåret är slut': 'Skatteverket öppnar för året i början av nästa år.',
          'Personnummer finns': 'Fyll i det under Inställningar, företagskortet.',
          'Postnummer och postort finns': 'Fyll i dem under Företagets adress, eller på företagskortet.',
        }, from: period.yearFrom, to: period.yearTo, title: period.title),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('NE, RESULTAT ${ne.from.substring(0, 4)}', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
              row('Momspliktiga intäkter (R1)', ne.r1),
              row('Momsfria intäkter (R2)', ne.r2),
              row('Varor, material och tjänster (R5)', -ne.r5),
              row('Övriga externa kostnader (R6)', -ne.r6),
              row('Anställd personal (R7)', -ne.r7),
              if (ne.r8 + ne.r9 + ne.r10 != 0) row('Ränta och avskrivningar (R8–R10)', -(ne.r8 + ne.r9 + ne.r10)),
              const Divider(),
              Row(children: [Expanded(child: Text('Bokfört resultat (R11)', style: t.titleSmall)), Text(kr(ne.result), style: t.titleSmall?.merge(moneyStyle))]),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        LedgerCard(children: [
          _SkvRow(icon: AppIcons.edit, title: 'Företagets adress', subtitle: _sender() == null ? 'Postnummer och postort saknas' : '${_sender()!.postnummer} ${_sender()!.postort}', onTap: _editPost),
          _SkvRow(
              icon: AppIcons.save,
              title: 'Spara filerna',
              subtitle: 'INFO.SRU och BLANKETTER.SRU, båda ska lämnas in',
              onTap: () => sru == null ? ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Personnummer, postnummer och postort behövs.'))) : _saveSru(sru)),
          _SkvRow(
              icon: AppIcons.mail,
              title: 'Dela filerna',
              onTap: () => sru == null ? ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Personnummer, postnummer och postort behövs.'))) : _shareSru(sru)),
        ]),
        const SizedBox(height: 12),
        Text(
            'Bilagan NE tar med årets bokförda resultat. Justeringar som egenavgifter, periodiseringsfond och avdrag, och balansen, lägger du till hos Skatteverket eller tillsammans med din redovisare. Du lämnar in filerna under Filöverföring och skriver under inkomstdeklarationen med e-legitimation.',
            style: t.bodySmall),
      ] else
        const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: CircularProgressIndicator()),
    ];
    final euSum = _eu.fold(0, (a, r) => a + r.total);
    final euChecks = _euChecks(summary);
    final checks = AgiChecks.of(
      months: [for (final a in _agi) a.agi],
      before: _before,
      periodOver: period.toDate.isBefore(DateTime.now()),
      orgOk: employerId(widget.profile.orgNumber, period.fromDate.year) != null,
      contact: _contact,
      today: DateTime.now(),
    );
    final children = switch (widget.part) {
      SkvPart.moms => <Widget>[
          ReportHero(
            color: AppTheme.compare,
            label: '${r.toPay < 0 ? 'Moms att få tillbaka' : 'Moms att betala'}, ${period.title} (beräknad)',
            value: supported && _momsPaid != null ? 'Betald' : Money.kr(r.toPay.abs()).format(),
            chips: [('Utgående moms', kr(out)), ('Ingående moms', kr(r.input))],
          ),
          const SizedBox(height: 12),
          HarvestReadyMeter(months: period.months, from: period.from, to: period.to, title: period.title), // HARVEST
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('PER SATS', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
                row('Utgående 25 %', r.outHigh),
                row('Utgående 12 %', r.outMid),
                row('Utgående 6 %', r.outLow),
                if (out - r.outHigh - r.outMid - r.outLow != 0) row('Utgående, dina egna uppgifter', out - r.outHigh - r.outMid - r.outLow),
                row('Ingående moms', -r.input),
              ]),
            ),
          ),
          const SectionTitle('Lämna in moms'),
          if (supported) ...[
            FilledButton.icon(
              style: _heroButton,
              icon: const Icon(AppIcons.cloudUpload, size: 18),
              label: const Text('Momsfil till Skatteverket'),
              onPressed: () => _open(MomsFilePage(period: period, ledger: widget.ledger, profile: widget.profile)),
            ),
            const SizedBox(height: 4),
            Text(_momsPaid == null ? 'Lämna in filen och markera betalningen.' : 'Betald ${SwedishDates.mediumDay(_momsPaid!.paidDate)}', style: t.bodySmall),
          ] else
            Text('Momsfilen görs för en månad, ett kvartal eller ett år. Välj en av dem ovan.', style: t.bodySmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(AppIcons.edit, size: 18),
            label: Text(manual.isEmpty ? 'Egna uppgifter (EU-handel m.m.)' : 'Egna uppgifter (${manual.length} rutor)'),
            onPressed: _editManual,
          ),
          const SectionTitle('Momsunderlag, rutor 05–49'),
          ExportButtons(
            onPdf: () => exportTablePdf(context, table, widget.profile),
            onExcel: () => exportTableCsv(context, table),
            onPrint: () => printTable(context, table, widget.profile),
          ),
          const SizedBox(height: 12),
          Text('Beräknad moms från det som är registrerat i Quee. Ersätter inte momsdeklarationen.', style: t.bodySmall),
        ],
      SkvPart.agi => <Widget>[
          ReportHero(
            color: AppTheme.compare,
            label: 'Arbetsgivardeklaration, ${period.title}',
            value: _agi.isEmpty ? 'Inga lönebesked' : (agiLeft == 0 ? 'Allt betalt' : Money.kr(agiLeft).format()),
            chips: [('Avdragen skatt', kr(agiTax)), ('Arbetsgivaravgifter', kr(agiFee))],
          ),
          if (_agi.isNotEmpty) const SizedBox(height: 12),
          if (_agi.isNotEmpty)
            HarvestReadyView(checks.list, hints: checks.hints, from: period.from, to: period.to, title: period.title),
          const SizedBox(height: 4),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('PER ANSTÄLLD', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
                const SizedBox(height: 6),
                if (persons.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Inga lönebesked i perioden. Skanna lönebeskeden först.'))
                else ...[
                  for (final (i, p) in persons.indexed) ...[
                    if (i > 0) Divider(height: 1, color: AppTheme.hairline),
                    _PersonBlock(name: p.name.isEmpty ? 'Utan namn' : p.name, gross: p.gross, tax: p.tax, fee: p.fee),
                  ],
                  Divider(height: 1, thickness: 1.5, color: AppTheme.fieldBorder),
                  _PersonBlock(
                    name: 'Summa',
                    gross: persons.fold(Money.zero, (a, p) => a + p.gross),
                    tax: persons.fold(Money.zero, (a, p) => a + p.tax),
                    // The same totals as the card above: each month's fee in whole kronor.
                    fee: Money.kr(agiFee),
                    strong: true,
                  ),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 10),
          const SectionTitle('Lämna in arbetsgivardeklarationen'),
          FilledButton.icon(
            style: _heroButton,
            icon: const Icon(AppIcons.cloudUpload, size: 18),
            label: const Text('Arbetsgivarfil till Skatteverket'),
            onPressed: _agi.isEmpty ? null : _openAgi,
          ),
          const SizedBox(height: 4),
          Text(
              _agi.isEmpty
                  ? 'Inga lönebesked i perioden'
                  : _agi.length == 1
                      ? (_agi.first.paid != null ? 'Betald ${SwedishDates.mediumDay(_agi.first.paid!.paidDate)}' : 'Senast ${SwedishDates.mediumDay(SwedishDates.iso(_agi.first.agi.dueDate))}')
                      : '${_agi.where((a) => a.paid != null).length} av ${_agi.length} månader betalda. En fil per månad.',
              style: t.bodySmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(AppIcons.edit, size: 18),
            label: Text(_contact.complete ? 'Kontaktperson: ${_contact.name}' : 'Kontaktperson'),
            onPressed: _editContact,
          ),
          const SizedBox(height: 4),
          Text(_contact.complete ? '${_contact.phone} · ${_contact.email}' : 'Namn, telefon och e-post. Skatteverket kräver det.', style: t.bodySmall),
          const SizedBox(height: 14),
          Text('ARBETSGIVARUNDERLAG', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          ExportButtons(
            onPdf: () => exportTablePdf(context, agiTable, widget.profile),
            onExcel: () => exportTableCsv(context, agiTable),
            onPrint: () => printTable(context, agiTable, widget.profile),
          ),
          const SizedBox(height: 12),
          Text('Förmåner, frånvaro och sjuklön ingår inte i filen. Arbetsgivaravgiften är räknad efter ålder.', style: t.bodySmall),
        ],
      SkvPart.other => <Widget>[
          ReportHero(
            color: AppTheme.compare,
            label: 'Övriga deklarationer, ${period.title}',
            value: 'Två deklarationer',
            extraChips: [
              HeroStat('Inkomstdeklaration', period.to != period.yearTo ? 'Vid årets slut' : _form == CompanyForm.aktiebolag ? 'INK2 ${period.yearTo.substring(0, 4)}' : (ne == null ? '–' : 'NE ${period.yearTo.substring(0, 4)}'), onTap: () => _scrollTo(_incomeKey)),
              HeroStat('EU-försäljning', summary == null ? 'Månad eller kvartal' : (_eu.isEmpty ? 'Ingen' : kr(euSum)), onTap: () => _scrollTo(_euKey)),
            ],
          ),
          KeyedSubtree(key: _incomeKey, child: const _Head('Inkomstdeklaration', 'Årets resultat från bokföringen, som bilaga till deklarationen. Din redovisare går igenom det.')),
          ...incomeTax,
          KeyedSubtree(key: _euKey, child: const _Head('Periodisk sammanställning', 'Behövs bara om du sålt varor eller tjänster momsfritt till företag i andra EU-länder. Dina köpare lämnas i en fil.')),
          if (summary == null)
            const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Den lämnas för en månad eller ett kalenderkvartal. Välj en av dem ovan.'))
          else ...[
            if (_eu.isNotEmpty) HarvestReadyView(euChecks.$1, hints: euChecks.$2, from: period.from, to: period.to, title: period.title),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('KÖPARE', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
                  if (_eu.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Inga köpare än.'))
                  else
                    for (final (i, r) in _eu.indexed)
                      InkWell(
                        onTap: () => _editSale(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(EuSale.clean(r.vat), style: t.titleSmall),
                                Text(
                                    [
                                      if (r.goods != 0) 'Varor ${kr(r.goods)}',
                                      if (r.triangular != 0) 'Trepartshandel ${kr(r.triangular)}',
                                      if (r.services != 0) 'Tjänster ${kr(r.services)}',
                                    ].join(' · '),
                                    style: t.bodySmall),
                              ]),
                            ),
                            Text(kr(r.total), style: t.titleSmall?.merge(moneyStyle)),
                            IconButton(tooltip: 'Ta bort', icon: const Icon(AppIcons.delete, size: 18), onPressed: () => _removeSale(i)),
                          ]),
                        ),
                      ),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            LedgerCard(children: [
              _SkvRow(icon: AppIcons.add, title: 'Lägg till köpare', subtitle: 'VAT-nummer med landskod och beloppen i kronor', onTap: _editSale),
              _SkvRow(
                icon: AppIcons.edit,
                title: _contact.complete ? 'Kontaktperson: ${_contact.name}' : 'Kontaktperson',
                subtitle: _contact.complete ? '${_contact.phone} · ${_contact.email}' : 'Namn och telefon. Skatteverket kräver det.',
                onTap: _editContact,
              ),
            ]),
            const SizedBox(height: 10),
            LedgerCard(children: [
              _SkvRow(icon: AppIcons.save, title: 'Spara filen', subtitle: summary.problem ?? 'Lämna in den hos Skatteverket, under Filöverföring', onTap: () => summary.problem == null ? _saveEuFile(summary) : ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(summary.problem!)))),
              _SkvRow(icon: AppIcons.mail, title: 'Dela filen', onTap: () => summary.problem == null ? _shareEuFile(summary) : ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(summary.problem!)))),
            ]),
            const SizedBox(height: 12),
            Text('Skatteverket kontrollerar VAT-numren när du lämnar in filen. Överföring till avropslager ingår inte. Har du sålt till samma köpare flera gånger läggs beloppen ihop.', style: t.bodySmall),
          ],
        ],
      SkvPart.payments => <Widget>[
          ReportHero(
            color: AppTheme.compare,
            label: 'Att betala till skattekontot, ${period.title}',
            value: dueItems.isEmpty ? 'Inget att betala' : Money.kr(dueTotal).format(),
            chips: [('Senast', nextDue == null ? '–' : SwedishDates.mediumDay(SwedishDates.iso(nextDue))), ('Betalt i perioden', kr(paidSum))],
          ),
          const _Head('Att betala', 'Det som är beräknat och inte markerat som betalt.'),
          if (dueItems.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Allt för perioden är betalt, eller så finns inget att betala än.'))
          else
            LedgerCard(children: [
              for (final d in dueItems)
                _SkvRow(icon: d.icon, title: d.title, subtitle: d.subtitle, amount: kr(d.amount), onTap: d.open),
            ]),
          const _Head('Betala så här', 'Betala till Skatteverkets bankgiro i din internetbank. Pengarna måste vara bokförda hos Skatteverket senast förfallodagen, så betala några bankdagar före.'),
          LedgerCard(children: [
            _CopyRow(label: 'Bankgiro', value: '5050-1055'),
            _CopyRow(label: 'OCR-nummer', value: _ocr, empty: 'Fyll i ditt OCR-nummer', onEdit: _editOcr),
            if (dueItems.isNotEmpty) _CopyRow(label: 'Belopp', value: '$dueTotal kr', copy: '$dueTotal'),
          ]),
          const SizedBox(height: 8),
          Text(
              'OCR-numret är företagets eget, 13 siffror. Du hittar det på Skatteverkets inbetalningskort och i deras e-tjänst OCR-beräkning. Quee sparar det på telefonen, så du slipper leta nästa gång.',
              style: t.bodySmall),
          const _Head('Betalt', 'Det du har markerat som betalt, efter betaldatum.'),
          if (_payments.isEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Ingen betalning till Skatteverket har markerats i perioden.'))
          else
            LedgerCard(children: [
              for (final p in _payments)
                _SkvRow(
                  icon: p.amount.isNegative ? AppIcons.download : AppIcons.checkCircle,
                  title: taxPaymentLabel(p),
                  subtitle: '${p.amount.isNegative ? 'Återbetald' : 'Betald'} ${SwedishDates.mediumDay(p.paidDate)}${p.source == 'bank' ? ' · från bankfil' : ''}',
                  amount: kr(p.amount.abs().ore ~/ 100),
                  onTap: () => _open(p.kind == TaxPayment.agi ? _agiPage(p.tag) : MomsFilePage(period: period, ledger: widget.ledger, profile: widget.profile)),
                ),
            ]),
          if (_payments.isNotEmpty) ...[
            const SizedBox(height: 10),
            ExportButtons(
              onPdf: () => exportTablePdf(context, paymentsTable, widget.profile),
              onExcel: () => exportTableCsv(context, paymentsTable),
              onPrint: () => printTable(context, paymentsTable, widget.profile),
            ),
          ],
          const _Head('Hitta betalningarna', 'Välj en bankfil, så markeras det som redan är betalt.'),
          LedgerCard(children: [
            _SkvRow(icon: AppIcons.file, title: 'Betalningar från bankfil', subtitle: 'Skatteverket, moms och dina fakturor', onTap: () => _open(const BankImportPage())),
          ]),
        ],
    };
    // Two columns on a tablet: split at the heading nearest the middle.
    var k = children.indexWhere((w) => w is _Head, children.length ~/ 2);
    if (k <= 0 && children.length >= 4) k = children.length ~/ 2;
    return AdaptiveList(left: k <= 0 ? children : children.sublist(0, k), right: k <= 0 ? const [] : children.sublist(k));
  }

  /// The aktiebolag's inkomstdeklaration: INK2, INK2S and INK2R from the bookkeeping.
  List<Widget> _ink2Section(Ink2Draft d, SruFiles? sru) {
    final t = Theme.of(context).textTheme;
    final period = widget.period;
    String kr(int v) => Money.kr(v).format(compact: true);
    Widget row(String label, int v, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [Expanded(child: Text(label, style: strong ? t.titleSmall : null)), Text(kr(v), style: (strong ? t.titleSmall : null)?.merge(moneyStyle) ?? moneyStyle)]),
        );
    int v(int code) => d.income[code] ?? 0;
    final hasTax = _yearTax != null;
    return [
      HarvestReadyView([
        ('Räkenskapsåret är slut', DateTime.parse(d.to).isBefore(DateTime.now())),
        ('Organisationsnummer finns', d.problem == null),
        ('Postnummer och postort finns', _sender() != null),
        ('Skatt på årets resultat är bokförd', hasTax || d.estimatedTax == 0),
      ], hints: const {
        'Räkenskapsåret är slut': 'Skatteverket öppnar för året i början av nästa år.',
        'Organisationsnummer finns': 'Fyll i det under Inställningar, företagskortet.',
        'Postnummer och postort finns': 'Fyll i dem under Företagets adress, eller på företagskortet.',
        'Skatt på årets resultat är bokförd': 'Tryck på Boka beräknad skatt nedan, eller låt din redovisare boka den.',
      }, from: period.yearFrom, to: period.yearTo, title: period.title),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('RESULTATRÄKNING ${d.year}', style: t.labelMedium?.copyWith(color: AppTheme.muted, letterSpacing: 0.4)),
            row('Nettoomsättning', v(7410)),
            if (v(7413) != 0) row('Övriga rörelseintäkter', v(7413)),
            row('Handelsvaror', -v(7512)),
            row('Övriga externa kostnader', -v(7513)),
            row('Personalkostnader', -v(7514)),
            if (v(7515) + v(7517) + v(7522) != 0) row('Avskrivningar och övriga kostnader', -(v(7515) + v(7517) + v(7522))),
            if (hasTax) row('Skatt på årets resultat', -v(7528)),
            const Divider(),
            row('Årets resultat', d.result, strong: true),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Skatt på årets resultat', style: t.titleSmall),
            const SizedBox(height: 4),
            Text(
                hasTax
                    ? 'Bokförd: ${kr(_yearTax!.amount.ore ~/ 100)}, ${SwedishDates.mediumDay(d.to)}. Den finns i SIE-filen och i balansen.'
                    : (d.estimatedTax == 0 ? 'Ingen skatt: resultatet före skatt är noll eller en förlust.' : 'Beräknad: ${kr(d.estimatedTax)} (20,6 % av ${kr(d.taxable)}). Quee bokför den bara om du trycker.'),
                style: t.bodySmall),
            const SizedBox(height: 10),
            if (hasTax)
              Row(children: [
                TextButton(onPressed: () => _bookTax(d), child: const Text('Ändra')),
                TextButton(onPressed: () => _removeTax(d), child: const Text('Ta bort')),
              ])
            else if (d.estimatedTax > 0)
              FilledButton.tonalIcon(icon: const Icon(AppIcons.check, size: 18), label: const Text('Boka beräknad skatt'), onPressed: () => _bookTax(d)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      LedgerCard(children: [
        _SkvRow(icon: AppIcons.edit, title: 'Företagets adress', subtitle: _sender() == null ? 'Postnummer och postort saknas' : '${_sender()!.postnummer} ${_sender()!.postort}', onTap: _editPost),
        _SkvRow(
            icon: AppIcons.save,
            title: 'Spara filerna',
            subtitle: 'INFO.SRU och BLANKETTER.SRU, båda ska lämnas in',
            onTap: () => sru == null ? ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Organisationsnummer, postnummer och postort behövs.'))) : _saveSru(sru)),
        _SkvRow(
            icon: AppIcons.mail,
            title: 'Dela filerna',
            onTap: () => sru == null ? ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Organisationsnummer, postnummer och postort behövs.'))) : _shareSru(sru)),
      ]),
      const SizedBox(height: 12),
      Text(
          '${d.balance != null ? 'Balansräkningen tas med som utkast, byggd på dina ingående balanser. Aktiekapitalet visas under fritt eget kapital: kontrollera det. ' : 'Balansräkningen tas inte med: fyll i ingående balanser under Redovisning, så tas den med när den stämmer. '}Skattemässiga justeringar, periodiseringsfond och avskrivningar lägger din redovisare till. Årsredovisningen till Bolagsverket ingår inte. Du lämnar filerna under Filöverföring och skriver under med e-legitimation.',
          style: t.bodySmall),
    ];
  }

  /// The checks before the periodisk sammanställning goes in, with hints.
  (List<(String, bool)>, Map<String, String>) _euChecks(PeriodicSummary? s) {
    final bad = [for (final r in _eu) if (EuSale.vatProblem(r.vat) != null) EuSale.clean(r.vat)];
    return (
      [
        ('Perioden är slut', widget.period.toDate.isBefore(DateTime.now())),
        ('Företagets momsregistreringsnummer finns', PeriodicSummary.vatNumberOf(widget.profile.orgNumber) != null),
        ('Kontaktperson är ifylld', _contact.name.trim().isNotEmpty && _contact.name.trim().length <= 35 && RegExp(r'^\+?[0-9\-]{3,17}\$').hasMatch(_contact.phone.replaceAll(RegExp(r'\s'), ''))),
        ('Köparnas VAT-nummer ser rätta ut', bad.isEmpty),
      ],
      {
        'Perioden är slut': 'Filen lämnas efter att perioden har gått.',
        'Företagets momsregistreringsnummer finns': 'Fyll i organisationsnumret under Inställningar, företagskortet.',
        'Kontaktperson är ifylld': 'Namn (högst 35 tecken) och telefon (siffror och bindestreck). Fyll i dem under Kontaktperson.',
        'Köparnas VAT-nummer ser rätta ut': 'Kontrollera ${bad.join(', ')}: landskod och längd.',
      },
    );
  }

  Widget _agiPage(String tag) {
    final y = int.parse(tag.substring(0, 4)), m = int.parse(tag.substring(5, 7));
    return AgiPage(period: ReportPeriod.containing(PeriodKind.month, DateTime(y, m, 1), widget.period.startMonth), profile: widget.profile);
  }
}

class _Head extends StatelessWidget {
  final String title;
  final String text;
  const _Head(this.title, this.text);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: t.titleMedium),
        Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: t.bodySmall)),
      ]),
    );
  }
}

/// A row that opens a page: icon, title, a line under it, an amount and an arrow.
class _SkvRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? amount;
  final VoidCallback onTap;
  const _SkvRow({required this.icon, required this.title, this.subtitle, this.amount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: AppTheme.compare.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 18, color: AppTheme.compare),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.titleSmall),
              if (subtitle != null) Text(subtitle!, style: t.bodySmall),
            ]),
          ),
          if (amount != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(amount!, style: t.titleSmall?.merge(moneyStyle))),
          const SizedBox(width: 6),
          Icon(AppIcons.chevronRight, size: 18, color: AppTheme.compare),
        ]),
      ),
    );
  }
}

/// One employee, or the total: name and lön on the first line, tax and fee under it.
class _PersonBlock extends StatelessWidget {
  final String name;
  final Money gross;
  final Money tax;
  final Money fee;
  final bool strong;
  const _PersonBlock({required this.name, required this.gross, required this.tax, required this.fee, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    String kr(Money m) => Money.kr(m.ore ~/ 100).format(compact: true);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
            const SizedBox(height: 3),
            // Lön is the base, not what goes to Skatteverket: quiet.
            Text('Lön ${kr(gross)}', style: t.bodySmall?.merge(moneyStyle).copyWith(color: AppTheme.muted)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Skatt ${kr(tax)}', style: t.titleSmall?.merge(moneyStyle)),
          const SizedBox(height: 3),
          Text('Avgift ${kr(fee)}', style: t.titleSmall?.merge(moneyStyle)),
        ]),
      ]),
    );
  }
}

class _Due {
  final IconData icon;
  final String title;
  final String subtitle;
  final int amount;
  final VoidCallback open;
  const _Due(this.icon, this.title, this.subtitle, this.amount, this.open);
}

/// A line to copy into the bank: label, value and a copy button. Without a value it
/// asks for one.
class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final String? copy;
  final String? empty;
  final VoidCallback? onEdit;
  const _CopyRow({required this.label, required this.value, this.copy, this.empty, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final has = value.isNotEmpty;
    return InkWell(
      onTap: has ? () => _copy(context) : onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t.bodySmall),
              Text(has ? value : (empty ?? ''), style: t.titleSmall?.copyWith(color: has ? null : AppTheme.compare)),
            ]),
          ),
          if (has && onEdit != null) IconButton(icon: const Icon(AppIcons.edit, size: 18), tooltip: 'Ändra', onPressed: onEdit),
          Icon(has ? AppIcons.copy : AppIcons.edit, size: 20, color: AppTheme.compare),
        ]),
      ),
    );
  }

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: copy ?? value));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label kopierat.')));
  }
}

/// A buyer of the periodisk sammanställning: VAT number and amounts in whole kronor.
class _SaleDialog extends StatefulWidget {
  final EuSale? current;
  const _SaleDialog({this.current});

  @override
  State<_SaleDialog> createState() => _SaleDialogState();
}

class _SaleDialogState extends State<_SaleDialog> {
  late final _vat = TextEditingController(text: widget.current?.vat ?? '');
  late final _goods = TextEditingController(text: _text(widget.current?.goods));
  late final _tri = TextEditingController(text: _text(widget.current?.triangular));
  late final _svc = TextEditingController(text: _text(widget.current?.services));
  String? _error;

  static String _text(int? v) => v == null || v == 0 ? '' : '$v';

  @override
  void dispose() {
    for (final c in [_vat, _goods, _tri, _svc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    int? read(TextEditingController c) => c.text.trim().isEmpty ? 0 : int.tryParse(c.text.replaceAll(RegExp(r'[\s\u00A0]'), ''));
    final g = read(_goods), t = read(_tri), s = read(_svc);
    final problem = EuSale.vatProblem(_vat.text);
    if (problem != null) return setState(() => _error = problem);
    if (g == null || t == null || s == null) return setState(() => _error = 'Skriv beloppen som hela kronor. Kredit med minustecken.');
    if (g == 0 && t == 0 && s == 0) return setState(() => _error = 'Skriv minst ett belopp.');
    Navigator.pop(context, EuSale(vat: EuSale.clean(_vat.text), goods: g, triangular: t, services: s));
  }

  @override
  Widget build(BuildContext context) {
    Widget amount(TextEditingController c, String label) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(controller: c, keyboardType: const TextInputType.numberWithOptions(signed: true), decoration: InputDecoration(labelText: label, suffixText: 'kr')),
        );
    return AlertDialog(
      title: const Text('Köpare'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _vat, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Köparens VAT-nummer, med landskod')),
          amount(_goods, 'Varor'),
          amount(_tri, 'Trepartshandel'),
          amount(_svc, 'Tjänster'),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: AppTheme.warning))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
        FilledButton(onPressed: _save, child: const Text('Spara')),
      ],
    );
  }
}
