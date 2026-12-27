import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/pay_method.dart';
import '../../domain/payslip_parser.dart';
import '../../domain/payslip_people.dart';
import '../../domain/payslip_rates.dart';
import '../../domain/text_patterns.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../settings/activation_page.dart';
import '../app_icons.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/pay_method_choice.dart';
import 'payslip_output.dart';
import 'review_common.dart';

/// "Kontrollera uppgifterna" for a lönebesked: scan, manual entry or editing a
/// saved one. The cost is bruttolön plus arbetsgivaravgift, on the payout
/// date. Preliminär skatt is kept for the report to Skatteverket. A lönebesked
/// has no moms, so there is no moms field and no "Ingen moms" switch.
class PayslipReviewPage extends StatefulWidget {
  final PayslipDraft? draft;
  final ScanContext? scan;
  final Payslip? existing;
  const PayslipReviewPage({super.key, this.draft, this.scan, this.existing});

  @override
  State<PayslipReviewPage> createState() => _PayslipReviewPageState();
}

class _PayslipReviewPageState extends State<PayslipReviewPage> {
  final _form = GlobalKey<FormState>();
  final _dateKey = GlobalKey();
  final _grossKey = GlobalKey();
  final _feeKey = GlobalKey();
  final _taxKey = GlobalKey();
  late final TextEditingController _name, _pnr, _from, _to, _payout, _gross, _fee, _tax;
  bool _edited = false;
  bool _saving = false;

  /// True while the fee is the app's own figure: new, typed by hand, not overwritten.
  late bool _feeAuto = widget.existing == null && widget.draft == null;

  /// The tax is typed as a percentage or as an amount; a paper or a saved one has the amount.
  late bool _byPercent = widget.existing == null && widget.draft == null;

  /// The age group the user picked; until then it follows the personnummer.
  FeeAge? _age;
  FeeAge get _feeAge => _age ?? feeAgeFor(_pnr.text, _payout.text.trim());
  late final Map<String, TextEditingController> _more = {
    for (final k in Payslip.detailLabels.keys) k: TextEditingController(),
  };
  PayMethod _payMethod = PayMethod.bank;

  /// Employees on earlier lönebesked, offered on a new one typed by hand.
  List<Payslip> _people = const [];
  final _nameFocus = FocusNode();
  List<PaymentPart> _split = [];

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    final e = widget.existing;
    String money(Money? m) => m?.toInput() ?? '';
    _name = TextEditingController(text: e?.employeeName ?? d?.employeeName.value ?? '');
    _pnr = TextEditingController(text: e?.personnummer ?? d?.personnummer.value ?? '');
    _from = TextEditingController(text: e?.periodFrom ?? d?.periodFrom.value ?? '');
    _to = TextEditingController(text: e?.periodTo ?? d?.periodTo.value ?? '');
    _payout = TextEditingController(
        text: e?.payoutDate ?? d?.payoutDate.value ?? (d == null ? SwedishDates.iso(DateTime.now()) : ''));
    _gross = TextEditingController(text: money(e?.gross ?? d?.gross.value));
    _fee = TextEditingController(text: money(e?.employerFee ?? d?.employerFee.value));
    _tax = TextEditingController(text: money(e?.tax ?? d?.tax.value));
    for (final entry in e?.details.entries ?? const <MapEntry<String, String>>[]) {
      _more[entry.key]?.text = entry.value;
    }
    // A saved percentage keeps calculating the tax when the bruttolön is changed.
    if (_more['skattesats']!.text.isNotEmpty) _byPercent = true;
    _payMethod = e?.payMethod ?? PayMethod.bank;
    if (e != null && e.paymentSplit.length > 1) _split = [...e.paymentSplit];
    if (e == null && d == null) _loadPeople();
  }

  Future<void> _loadPeople() async {
    final repo = context.getInheritedWidgetOfExactType<AppScope>()?.notifier?.repo;
    if (repo == null) return;
    final people = payslipPeople(await repo.payslipsBetween('0000-01-01', '9999-12-31'));
    if (mounted) setState(() => _people = people);
  }

  /// Fills the form as that person's latest payslip; the dates stay.
  void _pick(Payslip p) {
    for (final entry in _more.entries) {
      entry.value.text = p.details[entry.key] ?? '';
    }
    _name.text = p.employeeName;
    _pnr.text = p.personnummer;
    _gross.text = p.gross.toInput();
    _tax.text = p.tax.toInput();
    _byPercent = p.details.containsKey('skattesats');
    _age = null;
    _feeAuto = true;
    _payMethod = p.payMethod;
    _split = [];
    _recalculate();
  }

  /// What is paid out, bruttolön minus preliminär skatt, or null while unclear.
  Money? get _net {
    final g = Money.parse(_gross.text);
    final t = Money.parse(_tax.text);
    return g == null || t == null ? null : g - t;
  }

  /// The split with the last part as the rest, so the parts always add up to the net pay.
  List<PaymentPart> _splitOf(Money net) {
    if (_split.length < 2) return const [];
    var rest = net;
    final out = <PaymentPart>[];
    for (var i = 0; i < _split.length; i++) {
      final amount = i == _split.length - 1 ? rest : _split[i].amount;
      rest -= amount;
      out.add(PaymentPart(_split[i].method, amount));
    }
    // A split with a zero part or a wrong sum is saved as one way.
    return PaymentPart.valid(out, net) ? out : const [];
  }

  @override
  void dispose() {
    for (final c in [_name, _pnr, _from, _to, _payout, _gross, _fee, _tax, ..._more.values]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  void _changed([String? _]) => setState(() => _edited = true);

  /// Fills the fee and, with a skattesats, the tax from the bruttolön.
  void _recalculate([String? _]) {
    final gross = Money.parse(_gross.text);
    if (_feeAuto) {
      _fee.text = gross == null ? '' : employerFee(gross, _feeAge, _payout.text.trim()).toInput();
    }
    if (_byPercent) _tax.text = (gross == null ? null : taxFor(gross, _more['skattesats']!.text))?.toInput() ?? '';
    _changed();
  }

  Map<String, String> get _details => {
        for (final e in _more.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      };

  /// The form as it stands, for the paper; null (and says why) while an amount is missing.
  Payslip? _current() {
    final gross = Money.parse(_gross.text);
    final fee = Money.parse(_fee.text);
    final tax = Money.parse(_tax.text);
    if (!SwedishDates.isValidIso(_payout.text.trim()) || gross == null || gross.isZero || fee == null || tax == null) {
      _blocked('Fyll i utbetalningsdatum, bruttolön, avgift och skatt först.', _grossKey);
      return null;
    }
    return Payslip(
      id: widget.existing?.id ?? _savedId,
      employeeName: _name.text.trim(),
      personnummer: _pnr.text.trim(),
      periodFrom: _validDate(_from),
      periodTo: _validDate(_to),
      payoutDate: _payout.text.trim(),
      gross: gross,
      employerFee: fee,
      tax: tax,
      payMethod: _payMethod,
      paymentSplit: _splitOf(gross - tax),
      details: _details,
      meta: const RecordMeta(source: RecordSource.manual),
    );
  }

  Future<void> _paper(PayslipPaper way) async {
    // One act: the paper goes out and the payslip is booked.
    // A second print, PDF or mail updates the same payslip; nothing is added twice.
    if (_current() == null) return;
    final first = widget.existing == null && _savedId == null;
    if (await _store() == null || !mounted) return;
    if (first) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lönebeskedet är sparat i bokföringen.')));
    // Read again: it now has its id, so the year so far does not count it twice.
    final p = _current()!;
    final repo = AppScope.read(context).repo;
    final company = await repo.profile();
    final earlier = await repo.payslipsBetween('${p.payoutDate.substring(0, 4)}-01-01', p.payoutDate);
    if (!mounted) return;
    await outputPayslip(context, p, way, company: company, earlier: earlier);
  }

  String? _validDate(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : (SwedishDates.isValidIso(t) ? t : null);
  }

  /// Set once this form has been booked, so printing and then approving updates it.
  int? _savedId, _savedScan;
  bool _storing = false;

  /// Whose payslip, and for which day, was saved: (name, personnummer, payout date).
  (String, String, String)? _savedFor;
  (String, String, String) get _who => (_name.text.trim(), _pnr.text.trim(), _payout.text.trim());

  Future<void> _save() async {
    final date = await _store();
    if (date != null && mounted) showSaved(context, date: date);
  }

  /// Books the payslip as the form stands. Returns its date, or null when something
  /// is missing, the user stopped, or it could not be saved.
  Future<String?> _store() async {
    if (_storing) return null; // a second tap while the first is still saving
    _storing = true;
    try {
      return await _book();
    } finally {
      _storing = false;
    }
  }

  Future<String?> _book() async {
    if (!await requireLicense(context) || !mounted) return null;
    final payout = _payout.text.trim();
    if (!SwedishDates.isValidIso(payout)) {
      _blocked('Fyll i utbetalningsdatum innan du sparar.', _dateKey);
      return null;
    }
    final gross = Money.parse(_gross.text);
    if (gross == null || gross.isZero) {
      _blocked('Fyll i bruttolönen innan du sparar.', _grossKey);
      return null;
    }
    final fee = Money.parse(_fee.text);
    if (fee == null) {
      _blocked('Fyll i arbetsgivaravgiften, eller 0 om den saknas.', _feeKey);
      return null;
    }
    final tax = Money.parse(_tax.text);
    if (tax == null) {
      _blocked('Fyll i preliminär skatt, eller 0 om den saknas.', _taxKey);
      return null;
    }
    // The form may have been reused for someone else after a print or save.
    if (_savedId != null && _savedFor != _who) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Nytt lönebesked?'),
          content: Text('Du har redan sparat ett för ${_savedFor!.$1} (${_savedFor!.$3}). Ska det ändras, eller är detta ett nytt?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ändra det sparade')),
            FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nytt')),
          ],
        ),
      );
      if (replace == null || !mounted) return null;
      if (!replace) _savedId = null;
    }
    if (!mounted) return null;
    final controller = AppScope.read(context);
    final payslip = Payslip(
      id: widget.existing?.id ?? _savedId,
      employeeName: _name.text.trim(),
      personnummer: _pnr.text.trim(),
      periodFrom: _validDate(_from),
      periodTo: _validDate(_to),
      payoutDate: payout,
      gross: gross,
      employerFee: fee,
      tax: tax,
      payMethod: _payMethod,
      paymentSplit: _splitOf(gross - tax),
      details: _details,
      meta: RecordMeta(
        source: widget.existing?.meta.source ?? (widget.scan == null ? RecordSource.manual : RecordSource.ocr),
        manuallyEdited: _edited,
        scanId: widget.existing?.meta.scanId,
      ),
    );
    final dupes = await controller.repo.findDuplicatePayslips(payslip);
    if (dupes.isNotEmpty && mounted) {
      final choice = await duplicateDialog(context,
          title: 'Det här lönebeskedet kan redan vara registrerat.',
          showExistingAvailable: false,
          lines: [for (final p in dupes) '${p.payoutDate} · ${p.employeeName} · ${p.gross.format()}']);
      if (choice != DuplicateChoice.saveAnyway || !mounted) return null;
    }
    setState(() => _saving = true);
    try {
      final scanId = _savedScan ??= await widget.scan?.persist(controller);
      final id = await controller.repo.savePayslip(Payslip(
        id: payslip.id,
        employeeName: payslip.employeeName,
        personnummer: payslip.personnummer,
        periodFrom: payslip.periodFrom,
        periodTo: payslip.periodTo,
        payoutDate: payslip.payoutDate,
        gross: payslip.gross,
        employerFee: payslip.employerFee,
        tax: payslip.tax,
        payMethod: payslip.payMethod,
        paymentSplit: payslip.paymentSplit,
        details: payslip.details,
        meta: scanId == null ? payslip.meta : payslip.meta.copyWith(scanId: scanId),
      ));
      _savedId = payslip.id ?? id;
      _savedFor = _who;
      controller.dataChanged();
      if (mounted) setState(() => _saving = false);
      return payout;
    } catch (e) {
      if (!mounted) return null;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
      return null;
    }
  }

  Future<void> _delete() async {
    final controller = AppScope.read(context);
    final navigator = Navigator.of(context);
    final ok = await confirmDialog(context,
        title: 'Ta bort lönebeskedet?',
        message: 'Det tas bort från utgifterna och rapporterna. Borttagningen sparas i ändringshistoriken.',
        confirm: 'Ta bort');
    if (!ok) return;
    await controller.repo.deletePayslip(widget.existing!.id!);
    controller.dataChanged();
    navigator.pop();
  }

  void _blocked(String message, GlobalKey key) {
    _form.currentState?.validate();
    showBlocked(context, message, key);
  }

  /// "Anställd", with the earlier employees listed as the name is typed.
  Widget _nameSearch(Confidence? confidence) => LayoutBuilder(
        builder: (context, box) => RawAutocomplete<Payslip>(
          textEditingController: _name,
          focusNode: _nameFocus,
          displayStringForOption: (p) => p.employeeName,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            return _people.where((p) => p.employeeName.toLowerCase().contains(q));
          },
          onSelected: _pick,
          fieldViewBuilder: (context, controller, focus, _) => PlainField(
              controller: controller, focusNode: focus, label: 'Anställd', confidence: confidence, onChanged: _changed),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth, maxHeight: 240),
                child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                  for (final p in options) ListTile(title: Text(p.employeeName), onTap: () => onSelected(p)),
                ]),
              ),
            ),
          ),
        ),
      );

  /// "Preliminär skatt" with the % / kr switch on the same row.
  Widget _taxInput(PayslipDraft? d, Confidence? confidence) {
    final t = Theme.of(context).textTheme;
    final tax = Money.parse(_tax.text);
    Widget side(bool percent, String text, String label) {
      final on = _byPercent == percent;
      return Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        // The pill is small; the tap area around it stays 44 high.
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {
            _byPercent = percent;
            // A percentage left over would be printed beside a typed amount.
            if (percent && _more['skattesats']!.text.isEmpty) _tax.clear();
            _recalculate();
          },
          child: SizedBox(
            width: 40,
            height: 44,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: on ? AppTheme.seed : null, shape: BoxShape.circle),
                child: Text(text,
                    style: t.labelLarge?.copyWith(color: on ? Colors.white : AppTheme.muted, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Preliminär skatt', style: t.labelLarge?.copyWith(fontWeight: FontWeight.w600))),
        Stack(alignment: Alignment.center, children: [
          Positioned(
            left: 0,
            right: 0,
            height: 32,
            child: DecoratedBox(decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(16))),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [side(true, '%', 'Procent'), side(false, 'kr', 'Kronor')]),
        ]),
      ]),
      if (_byPercent) ...[
        Semantics(
          label: 'Preliminär skatt i procent',
          child: TextFormField(
            key: const ValueKey('skattesats'),
            controller: _more['skattesats'],
            style: moneyStyle,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: 't.ex. 30', suffixText: '%'),
            onChanged: _recalculate,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(tax == null ? 'Skriv procenten så räknas skatten ut.' : 'Skatt: ${tax.format()}', style: t.bodyMedium),
        ),
      ] else
        Semantics(
          label: 'Preliminär skatt i kronor',
          child: TextFormField(
            key: const ValueKey('skattebelopp'),
            controller: _tax,
            style: moneyStyle,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 't.ex. 5604',
              suffixText: 'kr',
              filled: confidence != null && confidence != Confidence.high,
              fillColor: AppTheme.unsureTint,
            ),
            onChanged: (_) {
              _more['skattesats']!.clear();
              _changed();
            },
          ),
        ),
    ]);
  }

  Widget _summary(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final gross = Money.parse(_gross.text);
    final fee = Money.parse(_fee.text);
    final tax = Money.parse(_tax.text);
    Widget row(String label, Money? v, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: strong ? t.titleSmall : t.bodyMedium)),
            Text(v == null ? '–' : v.format(), style: moneyStyle.copyWith(fontWeight: strong ? FontWeight.bold : null)),
          ]),
        );
    final printedNet = widget.draft?.net.value;
    // Live from the first digit: with no tax typed yet the whole bruttolön is paid out.
    final net = gross == null ? null : gross - (tax ?? Money.zero);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row('Kostnad för företaget (utgift)', gross != null && fee != null ? gross + fee : null, strong: true),
          Text('Bruttolön plus arbetsgivaravgift, utan moms. Läggs i Utgifter som Löner och Sociala avgifter.',
              style: t.bodySmall),
          const Divider(height: 20),
          row('Betalas ut till den anställde', net),
          row('Preliminär skatt att redovisa till Skatteverket', tax),
          row('Arbetsgivaravgift att betala till Skatteverket', fee),
          if (printedNet != null && net != null && printedNet != net)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Nettolönen på pappret är ${printedNet.format()}, inte bruttolön minus skatt. Jämför med bilden.',
                  style: t.bodySmall?.copyWith(color: AppTheme.warning)),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final suggestion = d?.periodToSuggestion;
    Confidence? conf(Extracted<Object?>? e) =>
        widget.scan == null || e == null ? null : (e.hasValue ? e.confidence : Confidence.low);
    return ReviewScaffold(
      title: widget.existing != null ? 'Redigera lönebesked' : 'Kontrollera uppgifterna',
      scan: widget.scan,
      editing: true,
      saving: _saving,
      onSave: _save,
      onRescan: widget.scan == null ? null : () => _rescan(context),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DocTypeHeader(label: 'Lönebesked'),
            if (d != null)
              for (final n in d.notes) NoteCard(n),
            FormCard('Anställd och löneperiod', [
            _nameSearch(conf(d?.employeeName)),
            const SizedBox(height: 12),
            PlainField(
                controller: _pnr,
                label: 'Personnummer',
                confidence: conf(d?.personnummer),
                keyboardType: TextInputType.number,
                onChanged: _recalculate),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _dateKey,
              child: DateField(
                  controller: _payout,
                  label: 'Utbetalningsdatum',
                  confidence: conf(d?.payoutDate),
                  onChanged: _recalculate),
            ),
            const SizedBox(height: 12),
            DateField(
                controller: _from,
                label: 'Löneperiod från',
                confidence: conf(d?.periodFrom),
                required: false,
                onChanged: _changed),
            const SizedBox(height: 12),
            DateField(
                controller: _to,
                label: 'Löneperiod till',
                confidence: conf(d?.periodTo),
                required: false,
                onChanged: _changed),
            if (suggestion != null && _to.text.trim() != suggestion)
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  label: Text('Använd $suggestion'),
                  onPressed: () => setState(() {
                    _to.text = suggestion;
                    _edited = true;
                  }),
                ),
              ),
            ]),
            FormCard('Lönebelopp', [
            KeyedSubtree(
              key: _grossKey,
              child: MoneyField(
                  controller: _gross,
                  label: 'Bruttolön',
                  confidence: conf(d?.gross),
                  onChanged: _recalculate),
            ),
            const SizedBox(height: 12),
            LabeledField(
              'Den anställdes ålder',
              DropdownButtonFormField<FeeAge>(
                key: ValueKey(_feeAge),
                initialValue: _feeAge,
                isExpanded: true,
                items: [for (final a in FeeAge.values) DropdownMenuItem(value: a, child: Text(a.label))],
                onChanged: (a) {
                  _age = a;
                  _feeAuto = true;
                  _recalculate();
                },
              ),
            ),
            const SizedBox(height: 12),
            KeyedSubtree(
              key: _feeKey,
              child: MoneyField(
                  controller: _fee,
                  label: d?.feeRate == null
                      ? 'Arbetsgivaravgift'
                      : 'Arbetsgivaravgift (${d!.feeRate!.toStringAsFixed(2).replaceAll('.', ',')} % på pappret)',
                  confidence: conf(d?.employerFee),
                  onChanged: (_) {
                    _feeAuto = false;
                    _changed();
                  }),
            ),
            const SizedBox(height: 12),
            KeyedSubtree(key: _taxKey, child: _taxInput(d, conf(d?.tax))),
            const SizedBox(height: 8),
            Text(
                'Avgiften räknas ut från åldern och bruttolönen, och du kan ändra den. 20,81 % gäller lön utbetald '
                'april 2026 – september 2027. Skatten beror på den anställdes '
                'skattetabell: välj % eller kr. Skatten under Inställningar är din egen, inte den anställdes.',
                style: Theme.of(context).textTheme.bodySmall),
            ]),
            _summary(context),
            const SizedBox(height: 12),
            FormCard('Betalning', [
            PayMethodChoice(
              value: _payMethod,
              total: _net,
              split: _split,
              onSplit: (p) => setState(() {
                _split = p;
                _edited = true;
              }),
              onChanged: (m) => setState(() {
                _payMethod = m;
                _edited = true;
              }),
            ),
            const SizedBox(height: 4),
            Text('Betalar du lönen kontant betalas den i hela kronor: kontantdelen avrundas utan ören.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Text('Ett lönebesked har ingen moms.', style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 16),
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('För utskrift / fil (frivilligt)', style: Theme.of(context).textTheme.titleMedium),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('Skriv ut, PDF och Mejla sparar också lönebeskedet i bokföringen.',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              for (final e in Payslip.detailLabels.entries)
                if (e.key != 'skattesats')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PlainField(controller: _more[e.key]!, label: e.value),
                  ),
              Row(children: [
                for (final (way, icon, label) in const [
                  (PayslipPaper.print, AppIcons.print, 'Skriv ut'),
                  (PayslipPaper.pdf, AppIcons.save, 'PDF'),
                  (PayslipPaper.mail, AppIcons.mail, 'Mejla'),
                ]) ...[
                  if (way != PayslipPaper.print) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                        icon: Icon(icon),
                        label: Text(label, maxLines: 1),
                        onPressed: () => _paper(way)),
                  ),
                ],
              ]),
                ],
              ),
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _delete, child: const Text('Ta bort lönebeskedet')),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _rescan(BuildContext context) async {
    final navigator = Navigator.of(context);
    await widget.scan?.discardImages();
    navigator.pop();
    if (!navigator.mounted) return;
    await startScan(navigator.context);
  }
}
