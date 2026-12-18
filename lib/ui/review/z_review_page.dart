import 'package:flutter/material.dart';

import '../app_icons.dart';

import '../../app/app_controller.dart';
import '../../data/repository.dart';
import '../../domain/dates.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/text_patterns.dart';
import '../../domain/validation.dart';
import '../../domain/z_field_name.dart';
import '../../domain/z_report_parser.dart';
import '../record_details.dart';
import '../scan/scan_context.dart';
import '../scan/scan_flow.dart';
import '../theme.dart';
import '../widgets/fields.dart';
import 'ai_assist.dart';
import '../settings/activation_page.dart';
import 'review_common.dart';
import '../widgets/blur_overlay.dart';
import '../harvest.dart'; // HARVEST

/// One editable row: a line from the report (or a category for manual entry)
/// and the category it counts towards. A null category means "not counted".
class _Row {
  /// The name shown and saved; the owner may pick one of their categories in place
  /// of what was read.
  String label;
  /// The name as read from the report. Only this is ever learned as a rule.
  final String read;
  final bool fromReport;
  final TextEditingController amount;
  int? categoryId;
  final int? suggestedId;
  final MatchKind match;
  final String? warning;
  bool remember = true;
  bool userAssigned = false;

  _Row({
    required this.label,
    required this.fromReport,
    required String amount,
    this.categoryId,
    this.suggestedId,
    this.match = MatchKind.none,
    this.warning,
  })  : read = label,
        amount = TextEditingController(text: amount);
}

/// "Kontrollera uppgifterna" for a Z-report: business date, category rows,
/// reported daily total and the reconciliation. The app never changes an
/// amount to make the totals agree.
class ZReviewPage extends StatefulWidget {
  final ZReportDraft? draft;
  final ScanContext? scan;
  final DailySales? existing;
  final bool fromAi;
  const ZReviewPage({super.key, this.draft, this.scan, this.existing, this.fromAi = false});

  @override
  State<ZReviewPage> createState() => _ZReviewPageState();
}

class _ZReviewPageState extends State<ZReviewPage> {
  final _form = GlobalKey<FormState>();
  final _dateKey = GlobalKey();
  final _reportedKey = GlobalKey();
  late final TextEditingController _date, _zNumber, _reported, _note;
  late final TextEditingController _card, _cash;
  List<Category>? _categories;

  /// The owner's own rows under Fält på Z-rapport: the names offered for a row.
  List<({String name, int? categoryId})> _fields = const [];
  final List<_Row> _rows = [];
  late bool _editing;
  bool _edited = false;
  bool _saving = false;

  ZReportDraft? get _d => widget.draft;

  @override
  void initState() {
    super.initState();
    final d = _d;
    final e = widget.existing;
    _date = TextEditingController(
        text: e?.businessDate ?? d?.date.value ?? (d == null ? SwedishDates.iso(DateTime.now()) : ''));
    _zNumber = TextEditingController(text: e?.zNumber ?? d?.zNumber.value ?? '');
    _reported = TextEditingController(text: (e?.reportedTotal ?? d?.total.value)?.toInput() ?? '');
    _note = TextEditingController(text: e?.note ?? '');
    String text(Money? m) => m?.toInput() ?? '';
    final z = d?.cash;
    _card = TextEditingController(text: text(e?.card ?? z?.card.value));
    _cash = TextEditingController(text: text(e?.cash ?? z?.cash.value));
    // Every field can be changed straight away; no "Redigera" step.
    _editing = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_categories == null) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final cats = await repo.categories();
    final fields = await repo.zLabelRules(learned: false);
    if (!mounted) return;
    final d = _d;
    final e = widget.existing;
    setState(() {
      _categories = cats;
      _fields = [
        for (final f in fields)
          if (f.label.isNotEmpty) (name: f.label[0].toUpperCase() + f.label.substring(1), categoryId: f.categoryId),
      ];
      if (e != null) {
        for (final i in e.items) {
          _rows.add(_Row(
              label: i.sourceLabel ?? i.categoryName,
              fromReport: false,
              amount: i.amount.toInput(),
              categoryId: cats.any((c) => c.id == i.categoryId) ? i.categoryId : null));
        }
      } else if (d != null) {
        for (final l in d.lines) {
          _rows.add(_Row(
            label: zFieldName(l.label, l.categoryId, _fields) ?? l.label,
            fromReport: true,
            amount: l.amount.toInput(),
            categoryId: l.categoryId,
            suggestedId: l.suggestedCategoryId,
            match: l.match,
            warning: l.warning,
          ));
        }
        // Categories the reader did not find get an empty row so the amount
        // can be typed in from the report.
        final covered = {for (final l in d.lines) ...[?l.categoryId, ?l.suggestedCategoryId]};
        for (final c in cats) {
          if (!covered.contains(c.id)) {
            _rows.add(_Row(label: c.name, fromReport: false, amount: '0,00', categoryId: c.id));
          }
        }
      } else {
        for (final c in cats) {
          _rows.add(_Row(label: c.name, fromReport: false, amount: '', categoryId: c.id));
        }
      }
    });
  }

  /// Why the offline reading is not good enough; empty when it is.
  late final List<String> _aiReasons = _computeAiReasons();

  List<String> _computeAiReasons() {
    final d = _d;
    if (d == null) return const [];
    final unmatched = d.lines.where((l) => l.categoryId == null && l.match != MatchKind.ignored).length;
    final total = d.total.value;
    return [
      if (total == null) 'Dagsförsäljningen hittades inte',
      if (!d.date.hasValue) 'Datum hittades inte' else if (d.date.confidence == Confidence.low) 'Datumet är osäkert',
      if (d.lines.isEmpty) 'Inga försäljningsrader hittades',
      if (unmatched > 0) '$unmatched rader kunde inte kopplas till en kategori',
      if (total != null && d.lines.isNotEmpty && d.sumWith(const {}) != total) 'Raderna stämmer inte med dagsförsäljningen',
    ];
  }

  void _changed([String? _]) => setState(() => _edited = true);

  Category? _cat(int? id) => _categories?.where((c) => c.id == id).firstOrNull;

  List<SalesItem> _items() {
    final byCat = <int, (Money, List<String>)>{};
    for (final r in _rows) {
      final id = r.categoryId;
      final v = Money.parse(r.amount.text);
      if (id == null || v == null) continue;
      final prev = byCat[id];
      byCat[id] = ((prev?.$1 ?? Money.zero) + v, [...?prev?.$2, if (r.fromReport) r.label]);
    }
    final cats = _categories ?? const <Category>[];
    return [
      for (final c in cats)
        if (byCat.containsKey(c.id))
          SalesItem(
            categoryId: c.id,
            categoryName: c.name,
            vat: c.vat,
            amount: byCat[c.id]!.$1,
            sourceLabel: byCat[c.id]!.$2.isEmpty ? null : byCat[c.id]!.$2.join(', '),
          ),
    ];
  }

  Future<void> _save() async {
    if (!await requireLicense(context) || !mounted) return;
    final valid = _form.currentState?.validate() ?? false;
    if (!valid) {
      setState(() => _editing = true);
      if (!SwedishDates.isValidIso(_date.text.trim())) {
        showBlocked(context, 'Fyll i försäljningsdagen innan du sparar.', _dateKey);
      } else if (Money.parse(_reported.text) == null) {
        showBlocked(context, 'Fyll i dagsförsäljningen innan du sparar.', _reportedKey);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Rätta det som är rödmarkerat innan du sparar.')));
      }
      return;
    }
    final reported = Money.parse(_reported.text);
    if (reported == null) return;
    final controller = AppScope.read(context);
    final items = _items();
    if (items.every((i) => i.amount.isZero)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Koppla minst en rad till en kategori innan du sparar.')));
      return;
    }
    final day = DailySales(
      id: widget.existing?.id,
      businessDate: _date.text.trim(),
      zNumber: _zNumber.text.trim().isEmpty ? null : _zNumber.text.trim(),
      reportedTotal: reported,
      items: items,
      note: _note.text.trim(),
      card: Money.parse(_card.text),
      cash: Money.parse(_cash.text),
      meta: RecordMeta(
        source: widget.existing?.meta.source ?? (widget.fromAi ? RecordSource.ai : widget.scan == null ? RecordSource.manual : RecordSource.ocr),
        manuallyEdited: _edited || (widget.existing?.meta.manuallyEdited ?? false),
        scanId: widget.existing?.meta.scanId,
      ),
    );
    // The category rows are what gets recorded; the printed daily total is
    // only a check. A difference is shown, never corrected by the app.
    if (day.hasDifference) {
      final choice = await showBlurDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Summan av raderna stämmer inte'),
          content: Text('Summa av raderna: ${day.detailedTotal.format()}\n'
              'Dagsförsäljning på rapporten: ${day.reportedTotal.format()}\n'
              'Skillnad: ${day.difference.format()}\n\n'
              'Om du sparar registreras summan av raderna (${day.detailedTotal.format()}). '
              'Dagsförsäljningen på rapporten används bara som kontroll.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, 'edit'), child: const Text('Ändra belopp')),
            if (widget.scan != null)
              TextButton(onPressed: () => Navigator.pop(c, 'rescan'), child: const Text('Skanna igen')),
            FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Spara ändå')),
          ],
        ),
      );
      if (!mounted) return;
      if (choice == 'rescan') {
        await _rescan(context);
        return;
      }
      if (choice != 'save') {
        setState(() => _editing = true);
        return;
      }
    }
    final dupes = await controller.repo.findDuplicateDailySales(day);
    if (dupes.isNotEmpty && mounted) {
      final choice = await duplicateDialog(context,
          title: 'Den här Z-rapporten kan redan vara registrerad.',
          lines: [
            for (final d in dupes)
              '${d.businessDate}${(d.zNumber ?? '').isEmpty ? '' : ' · Z-nr ${d.zNumber}'} · ${d.reportedTotal.format()}',
          ]);
      if (!mounted) return;
      if (choice == DuplicateChoice.showExisting) {
        await openRecord(context, 'z', dupes.first.id!);
        return;
      }
      if (choice != DuplicateChoice.saveAnyway) return;
    }
    setState(() => _saving = true);
    try {
      for (final r in _rows) {
        final c = _cat(r.categoryId);
        if (r.fromReport && r.userAssigned && r.remember && r.label == r.read && r.label != ZLine.unnamed &&
            ZReportParser.worthRemembering(r.label, _categories ?? const []) &&
            await controller.repo.zLabelSeenBefore(r.label)) {
          if (c == null) {
            await controller.repo.learnZLabelRule(r.label, null);
          } else if (Repository.normalizeLabel(r.label) != Repository.normalizeLabel(c.name)) {
            await controller.repo.learnZLabelRule(r.label, c.id);
          }
        }
      }
      final scanId = await widget.scan?.persist(controller);
      await controller.repo.saveDailySales(scanId == null
          ? day
          : DailySales(
              businessDate: day.businessDate,
              zNumber: day.zNumber,
              reportedTotal: day.reportedTotal,
              items: day.items,
              note: day.note,
              card: day.card,
              cash: day.cash,
              meta: day.meta.copyWith(scanId: scanId),
            ));
      controller.dataChanged();
      final extra = await harvestSavedLine(controller, day.businessDate); // HARVEST
      if (!mounted) return;
      showSaved(context, date: day.businessDate, extra: extra); // HARVEST: extra
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = _categories;
    final d = _d;
    Confidence? conf(Extracted<Object?>? e) =>
        widget.scan == null || e == null ? null : (e.hasValue ? e.confidence : Confidence.low);
    final items = _items();
    final detailed = Money.sum(items.map((i) => i.amount));
    final reported = Money.parse(_reported.text);
    final check = reported == null
        ? null
        : const AccountingValidationEngine().reconcileZReport(items.map((i) => i.amount), reported);
    final ignored = _rows.where((r) => r.categoryId == null && (Money.parse(r.amount.text)?.ore ?? 0) != 0).length;

    return ReviewScaffold(
      title: widget.existing != null ? 'Redigera Z-rapport' : 'Kontrollera uppgifterna',
      scan: widget.scan,
      editing: _editing,
      saving: _saving,
      onSave: _save,
      onRescan: widget.scan == null ? null : () => _rescan(context),
      child: cats == null
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const DocTypeHeader(label: 'Z-rapport'),
                  if (widget.scan != null && !widget.fromAi) AiOfferCard(scan: widget.scan!, reasons: _aiReasons),
                  if (cats.isEmpty)
                    const NoteCard('Du har inga försäljningskategorier. Lägg till dem under Inställningar → Försäljningskategorier.'),
                  if (d != null)
                    for (final n in d.notes) NoteCard(n),
                  FormCard('Rapportuppgifter', [
                  KeyedSubtree(
                    key: _dateKey,
                    child: DateField(controller: _date, label: 'Datum (försäljningsdag)', confidence: conf(d?.date), enabled: _editing, onChanged: _changed),
                  ),
                  if (d != null && d.otherDates.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(d.date.note ?? 'Andra datum på rapporten:'),
                        for (final o in d.otherDates)
                          ActionChip(
                            label: Text(o),
                            onPressed: !_editing ? null : () => setState(() {
                              _date.text = o;
                              _edited = true;
                            }),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  PlainField(controller: _zNumber, label: 'Z-nummer', confidence: conf(d?.zNumber), enabled: _editing, onChanged: _changed),
                  ]),
                  FormCard('Försäljning per kategori', [
                  for (final r in _rows) _rowCard(r, cats),
                  if (_editing)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(AppIcons.add),
                        label: const Text('Lägg till rad'),
                        onPressed: cats.isEmpty
                            ? null
                            : () => setState(() {
                                  _rows.add(_Row(label: cats.first.name, fromReport: false, amount: '', categoryId: cats.first.id));
                                  _edited = true;
                                }),
                      ),
                    ),
                  ]),
                  FormCard('Försäljningsbelopp', [
                  KeyedSubtree(
                    key: _reportedKey,
                    child: MoneyField(controller: _reported, label: 'Dagsförsäljning (enligt rapporten)', confidence: conf(d?.total), enabled: _editing, onChanged: _changed),
                  ),
                  _cashSection(d, reported, conf),
                  ]),
                  _summary(detailed, reported, check, ignored),
                  const SizedBox(height: 12),
                  _vatSummary(items),
                  const SizedBox(height: 12),
                  PlainField(controller: _note, label: 'Anteckning (valfri)', enabled: _editing, onChanged: _changed),
                ],
              ),
            ),
    );
  }

  Widget _rowCard(_Row r, List<Category> cats) {
    final suggested = _cat(r.suggestedId);
    final assigned = _cat(r.categoryId);
    // A saved row is named by its category; a read row keeps its own name.
    final shown = r.fromReport ? r.label : (assigned?.name ?? r.label);
    // The names under Fält på Z-rapport; the categories when there are none.
    final offered = _fields.isEmpty ? [for (final c in cats) (name: c.name, categoryId: c.id)] : _fields;
    final names = {if (r.fromReport || shown == r.read) r.read, for (final f in offered) f.name, shown};
    bool isRead(String n) => n == r.read && !offered.any((f) => f.name == n);
    final needsConfirm = r.categoryId == null && suggested != null && !r.userAssigned;
    // A line that is not counted can always be assigned, without "Redigera".
    final unassigned = r.categoryId == null && !r.userAssigned && r.match != MatchKind.ignored;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: unassigned ? AppTheme.warning.withValues(alpha: 0.08) : null,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: r.fromReport || widget.existing != null
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              isDense: true,
                              isExpanded: true,
                              style: Theme.of(context).textTheme.bodyLarge,
                              value: shown,
                              // Picking a name also counts the row as that category.
                              items: [
                                for (final n in names)
                                  DropdownMenuItem(
                                    value: n,
                                    child: Text(isRead(n) ? '$n (avläst)' : n,
                                        style: isRead(n) ? const TextStyle(fontStyle: FontStyle.italic) : null),
                                  ),
                              ],
                              selectedItemBuilder: (_) => [
                                for (final n in names)
                                  Align(alignment: Alignment.centerLeft, child: Text(n, overflow: TextOverflow.ellipsis)),
                              ],
                              onChanged: (v) => setState(() {
                                r.label = v!;
                                final f = offered.where((f) => f.name == v).firstOrNull;
                                if (f != null) r.categoryId = f.categoryId;
                                r.userAssigned = true;
                                _edited = true;
                              }),
                            ),
                          ),
                        )
                      : Text(shown, style: Theme.of(context).textTheme.bodyLarge),
                ),
                if (_editing)
                  SizedBox(
                    width: 130,
                    child: TextFormField(
                      controller: r.amount,
                      textAlign: TextAlign.right,
                      style: moneyStyle,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      decoration: const InputDecoration(suffixText: 'kr', isDense: true),
                      validator: (v) => (v ?? '').trim().isEmpty || Money.parse(v!) != null ? null : 'Fel belopp',
                      onChanged: _changed,
                    ),
                  )
                else
                  Text(Money.parse(r.amount.text)?.format() ?? '–',
                      style: moneyStyle.copyWith(fontWeight: FontWeight.w500)),
              ],
            ),
            Row(
              children: [
                if (r.categoryId != null) Text('Räknas som ', style: Theme.of(context).textTheme.bodySmall),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isExpanded: true,
                      isDense: true,
                      style: Theme.of(context).textTheme.bodySmall,
                      value: r.categoryId ?? -1,
                      // One line: a long name ends in dots, and the rate stays in view.
                      selectedItemBuilder: (_) => [
                        for (final c in cats)
                          Row(children: [
                            Flexible(child: Text(c.name, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                            Text(' · ${c.vat.label}'),
                          ]),
                        const Align(alignment: Alignment.centerLeft, child: Text('Räknas inte med')),
                      ],
                      items: [
                        for (final c in cats) DropdownMenuItem(value: c.id, child: Text('${c.name} · ${c.vat.label}')),
                        const DropdownMenuItem(value: -1, child: Text('Räknas inte med')),
                      ],
                      onChanged: !_editing && r.categoryId != null && !r.userAssigned
                          ? null
                          : (v) => setState(() {
                                r.categoryId = v == -1 ? null : v;
                                r.userAssigned = true;
                                _edited = true;
                              }),
                    ),
                  ),
                ),
                if (_editing && !r.fromReport)
                  IconButton(
                    tooltip: 'Ta bort raden',
                    icon: const Icon(AppIcons.close),
                    onPressed: () => setState(() {
                      _rows.remove(r);
                      _edited = true;
                    }),
                  ),
              ],
            ),
            if (needsConfirm) ...[
              Text('Vi hittade en möjlig matchning: ${suggested.name}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (r.warning != null) Text(r.warning!, style: TextStyle(color: AppTheme.warning)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    r.categoryId = suggested.id;
                    r.userAssigned = true;
                    _edited = true;
                  }),
                  child: Text('Använd ${suggested.name}'),
                ),
              ),
            ] else if (r.warning != null)
              Text(r.warning!, style: TextStyle(color: AppTheme.warning)),
            if (unassigned && !needsConfirm) ...[
              Text('Finns inte i din lista. Välj en kategori ovan, eller:', style: Theme.of(context).textTheme.bodySmall),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    r.userAssigned = true;
                    _edited = true;
                  }),
                  child: const Text('Räkna inte med raden'),
                ),
              ),
            ],
            if (r.fromReport && r.userAssigned && r.label == r.read && r.label != ZLine.unnamed &&
                (assigned == null || Repository.normalizeLabel(r.label) != Repository.normalizeLabel(assigned.name)))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: r.remember,
                title: Text(assigned == null
                    ? 'Kom ihåg: "${r.label}" räknas aldrig med'
                    : 'Kom ihåg: "${r.label}" räknas som ${assigned.name}'),
                onChanged: (v) => setState(() => r.remember = v ?? false),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summary(Money detailed, Money? reported, ValidationResult? check, int ignored) {
    final ok = check?.isOk ?? false;
    return Card(
      color: check == null ? null : (ok ? AppTheme.ok : AppTheme.warning).withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _line('Dagsförsäljning på rapporten (kontroll)', reported?.format() ?? '–'),
            _line('Summa av raderna (registreras)', detailed.format()),
            _line('Skillnad', reported == null ? '–' : (detailed - reported).format()),
            const SizedBox(height: 6),
            if (check != null)
              Text(ok ? 'Uppgifterna stämmer' : 'Varning: differens ${(detailed - reported!).format()}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: ok ? AppTheme.ok : AppTheme.warning)),
            if (check != null) Text(check.message),
            if (ignored > 0) ...[
              const SizedBox(height: 6),
              Text('Räknas inte med:', style: Theme.of(context).textTheme.bodySmall),
              for (final r in _rows.where((r) => r.categoryId == null && (Money.parse(r.amount.text)?.ore ?? 0) != 0))
                Text('• ${r.label}: ${Money.parse(r.amount.text)!.format()}',
                    style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  /// Card and cash under the day's sales, as the report states them. Yellow
  /// ("Kontrollera") when unsure, calculated or missing; the owner can change them.
  Widget _cashSection(ZReportDraft? d, Money? reported, Confidence? Function(Extracted<Object?>? e) conf) {
    final t = Theme.of(context).textTheme;
    final z = d?.cash;
    final card = Money.parse(_card.text);
    final cash = Money.parse(_cash.text);
    final both = card != null && cash != null && reported != null;
    final fits = both && (card + cash - reported).abs() < Money.ignoredDifference;
    Widget field(TextEditingController c, String label, Extracted<Money>? e) =>
        MoneyField(controller: c, label: label, hint: '1250,50', confidence: widget.scan == null ? null : conf(e), enabled: _editing, required: false, onChanged: _changed);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        fieldPair(context, field(_card, 'Varav kort/Swish', z?.card), field(_cash, 'Varav kontant', z?.cash), side: widget.scan == null),
        if (both)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              fits ? 'Stämmer: kort och kontant är lika med dagsförsäljningen.' : 'Kort och kontant skiljer ${(card + cash - reported).format()} mot dagsförsäljningen.',
              style: t.bodySmall?.copyWith(color: fits ? AppTheme.seed : AppTheme.warning),
            ),
          ),
      ]),
    );
  }

  Widget _vatSummary(List<SalesItem> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    final vat = Money.sum(items.map((i) => i.vatAmount));
    final total = Money.sum(items.map((i) => i.amount));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Beräknad moms', style: Theme.of(context).textTheme.titleSmall),
            for (final i in items) _line('${i.categoryName} ${i.vat.label}', i.vatAmount.format()),
            const Divider(),
            _line('Försäljning inkl. moms', total.format()),
            _line('Moms', vat.format()),
            _line('Försäljning exkl. moms', (total - vat).format()),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Expanded(child: Text(label)), Text(value, style: moneyStyle)]),
      );

  Future<void> _rescan(BuildContext context) async {
    final navigator = Navigator.of(context);
    await widget.scan?.discardImages();
    navigator.pop();
    if (!navigator.mounted) return;
    await startScan(navigator.context);
  }
}
