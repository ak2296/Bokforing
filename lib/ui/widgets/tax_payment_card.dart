import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../app_icons.dart';
import '../theme.dart';

/// "Betald": what was paid to skattekontot for one period, and the way to say so.
/// The amounts are filled in from what the app calculated, but the owner can type
/// what was really paid, also when the payment was made some other way.
/// Saving books the payment from the bank, so the bank balance and the debts follow.
class TaxPaymentCard extends StatefulWidget {
  /// [TaxPayment.agi] or [TaxPayment.moms].
  final String kind;
  final String tag;

  /// What the app calculated: the AGI total or the moms to pay (negative: to get back).
  final Money expected;

  /// For AGI: the part that is withheld tax.
  final Money expectedTax;
  const TaxPaymentCard({super.key, required this.kind, required this.tag, required this.expected, this.expectedTax = Money.zero});

  @override
  State<TaxPaymentCard> createState() => _TaxPaymentCardState();
}

class _TaxPaymentCardState extends State<TaxPaymentCard> {
  TaxPayment? _paid;
  bool _loaded = false;

  bool get _agi => widget.kind == TaxPayment.agi;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final p = await AppScope.read(context).repo.taxPayment(widget.kind, widget.tag);
    if (mounted) setState(() => _paid = p);
  }

  Future<void> _edit() async {
    final result = await showDialog<TaxPayment>(
      context: context,
      builder: (_) => _PaymentDialog(kind: widget.kind, tag: widget.tag, current: _paid, expected: widget.expected, expectedTax: widget.expectedTax),
    );
    if (result == null || !mounted) return;
    final c = AppScope.read(context);
    await c.repo.saveTaxPayment(result);
    c.dataChanged();
    if (mounted) setState(() => _paid = result);
  }

  Future<void> _undo() async {
    final p = _paid;
    if (p == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ta bort betalningen?'),
        content: Text(
            'Betalningen på ${p.amount.abs().format()} den ${SwedishDates.mediumDay(p.paidDate)} tas bort ur bokföringen. Banksaldot och skulderna ändras tillbaka. Är du osäker, välj Ändra i stället.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Behåll')),
          TextButton(style: TextButton.styleFrom(foregroundColor: AppTheme.danger), onPressed: () => Navigator.pop(c, true), child: const Text('Ta bort')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final c = AppScope.read(context);
    await c.repo.deleteTaxPayment(widget.kind, widget.tag);
    c.dataChanged();
    if (mounted) setState(() => _paid = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = _paid;
    final refund = p != null && p.amount.isNegative;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (p == null) ...[
            Text('Betalning till skattekontot', style: t.titleSmall),
            const SizedBox(height: 4),
            Text(
                'Har du betalat det här från företagets bankkonto? Markera det, så stämmer banksaldot och skulderna. Du kan skriva in belopp och datum själv, också om du betalade på annat sätt än med appens fil.',
                style: t.bodySmall),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(icon: const Icon(AppIcons.check, size: 18), label: const Text('Markera som betald'), onPressed: _edit),
          ] else ...[
            Row(children: [
              Icon(AppIcons.checkCircle, color: AppTheme.accountingInk),
              const SizedBox(width: 8),
              Expanded(child: Text('${refund ? 'Återbetald' : 'Betald'} ${SwedishDates.mediumDay(p.paidDate)}', style: t.titleSmall)),
              Text(p.amount.abs().format(), style: t.titleSmall?.merge(moneyStyle)),
            ]),
            if (_agi) ...[
              const SizedBox(height: 4),
              Text('Skatt ${p.tax.format()} · arbetsgivaravgift ${(p.amount - p.tax).format()}', style: t.bodySmall),
            ],
            if (p.source == 'bank') Text('Hittad i bankfilen.', style: t.bodySmall),
            const SizedBox(height: 6),
            Text('Bokförd från banken ${SwedishDates.mediumDay(p.paidDate)}. Den ingår i SIE-filen.', style: t.bodySmall),
            const SizedBox(height: 8),
            Row(children: [
              TextButton(onPressed: _edit, child: const Text('Ändra')),
              TextButton(onPressed: _undo, child: const Text('Ta bort')),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _PaymentDialog extends StatefulWidget {
  final String kind;
  final String tag;
  final TaxPayment? current;
  final Money expected;
  final Money expectedTax;
  const _PaymentDialog({required this.kind, required this.tag, required this.current, required this.expected, required this.expectedTax});

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  late DateTime _date = SwedishDates.parseIso(widget.current?.paidDate ?? '') ?? DateTime.now();
  late final TextEditingController _tax;
  late final TextEditingController _fee;
  late final TextEditingController _amount;
  late bool _refund;
  String? _error;

  bool get _agi => widget.kind == TaxPayment.agi;

  static String _text(Money m) => m.isZero ? '' : m.abs().format(unit: false);

  @override
  void initState() {
    super.initState();
    final p = widget.current;
    final total = p?.amount ?? widget.expected;
    final tax = p?.tax ?? widget.expectedTax;
    _tax = TextEditingController(text: _text(tax));
    _fee = TextEditingController(text: _text(total - tax));
    _amount = TextEditingController(text: _text(total));
    _refund = total.isNegative;
  }

  @override
  void dispose() {
    _tax.dispose();
    _fee.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
      helpText: 'Betaldatum',
    );
    if (d != null) setState(() => _date = d);
  }

  void _save() {
    Money? read(TextEditingController c) => c.text.trim().isEmpty ? Money.zero : Money.parse(c.text);
    final Money amount;
    var tax = Money.zero;
    if (_agi) {
      final a = read(_tax), b = read(_fee);
      if (a == null || b == null) return setState(() => _error = 'Skriv beloppen som siffror.');
      tax = a.abs();
      amount = tax + b.abs();
    } else {
      final a = read(_amount);
      if (a == null) return setState(() => _error = 'Skriv beloppet som siffror.');
      amount = _refund ? -a.abs() : a.abs();
    }
    if (amount.isZero) return setState(() => _error = 'Beloppet är 0. Skriv det du betalade.');
    Navigator.pop(context, TaxPayment(kind: widget.kind, tag: widget.tag, paidDate: SwedishDates.iso(_date), amount: amount, tax: tax, source: widget.current?.source ?? 'manual'));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Betalning till skattekontot'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OutlinedButton.icon(icon: const Icon(AppIcons.calendar, size: 18), label: Text('Betalad ${SwedishDates.mediumDay(SwedishDates.iso(_date))}'), onPressed: _pickDate),
            const SizedBox(height: 12),
            if (_agi) ...[
              TextField(controller: _tax, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Avdragen skatt', suffixText: 'kr')),
              const SizedBox(height: 8),
              TextField(controller: _fee, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Arbetsgivaravgifter', suffixText: 'kr')),
            ] else ...[
              TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Belopp', suffixText: 'kr')),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Pengarna kom tillbaka'), value: _refund, onChanged: (v) => setState(() => _refund = v)),
            ],
            const SizedBox(height: 8),
            Text('Skriv det du faktiskt betalade. Beloppet bokförs från företagets bankkonto på betaldatumet.', style: Theme.of(context).textTheme.bodySmall),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: AppTheme.warning))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
          FilledButton(onPressed: _save, child: const Text('Spara')),
        ],
      );
}
