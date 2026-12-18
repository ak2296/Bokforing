import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/balances_store.dart';
import '../../domain/balances.dart';
import '../../domain/dates.dart';
import '../../domain/money.dart';
import '../app_icons.dart';
import '../theme.dart';
import '../widgets/fields.dart';

/// Cash carried to the bank: moves it from Kassa to the bank account.
class CashDepositPage extends StatefulWidget {
  const CashDepositPage({super.key});

  @override
  State<CashDepositPage> createState() => _CashDepositPageState();
}

class _CashDepositPageState extends State<CashDepositPage> {
  final _amount = TextEditingController();
  String _date = SwedishDates.iso(DateTime.now());
  String? _error;
  List<CashDeposit> _all = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _loaded = true;
    final all = await loadDeposits(AppScope.read(context).repo);
    if (mounted) setState(() => _all = all);
  }

  Future<void> _store(List<CashDeposit> all) async {
    final c = AppScope.read(context);
    all.sort((a, b) => b.date.compareTo(a.date));
    await saveDeposits(c.repo, all);
    c.dataChanged();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _date = SwedishDates.iso(d));
  }

  Future<void> _save() async {
    final amount = Money.parse(_amount.text.trim());
    if (amount == null || amount.ore <= 0) {
      setState(() => _error = 'Skriv ett belopp i kronor.');
      return;
    }
    await _store([..._all, CashDeposit(_date, amount)]);
    if (!mounted) return;
    _amount.clear();
    setState(() => _error = null);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Insättningen är sparad.')));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Insättning på banken')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text('Kontanter från kassan som du satt in på företagets konto. Beloppet flyttas från Kassa till Bank.', style: t.bodyMedium),
        const SizedBox(height: 12),
        FormCard('Insättningsuppgifter', [
        LabeledField('Belopp (kr)', TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(errorText: _error),
        )),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(AppIcons.calendar),
            title: const Text('Datum'),
            subtitle: Text(_date),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: _pickDate,
          ),
        ),
        ]),
        FilledButton(onPressed: _save, child: const Text('Spara')),
        if (_all.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            margin: EdgeInsets.zero,
            child: Column(children: [
              for (final (i, d) in _all.indexed)
                ListTile(
                  title: Text(d.amount.format(), style: moneyStyle.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(d.date),
                  trailing: TextButton(
                    onPressed: () => _store([..._all]..removeAt(i)),
                    child: Text('Ta bort', style: TextStyle(color: AppTheme.danger)),
                  ),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}
