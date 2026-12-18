import 'package:flutter/material.dart';

import '../../domain/cost_types.dart';
import '../app_icons.dart';
import '../widgets/common.dart';
import '../widgets/ledger_parts.dart';
import '../widgets/cost_type_dialog.dart';
import '../widgets/fields.dart';
import '../theme.dart';

/// "Egna kostnadstyper": types the owner added for costs that no standard type
/// covers, and the standard ones for reference.
class CostTypesPage extends StatefulWidget {
  const CostTypesPage({super.key});

  @override
  State<CostTypesPage> createState() => _CostTypesPageState();
}

class _CostTypesPageState extends State<CostTypesPage> {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Kostnadstyper')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
            'Kostnadstyperna delar upp utgifterna i resultatrapporten och SIE-filen. Saknas en som passar, lägg till en egen. '
            'Du kan också göra det när du kontrollerar en faktura.',
            style: t.bodySmall),
        const SizedBox(height: 12),
        FormCard('Dina egna', [
        if (CostType.custom.isEmpty)
          const EmptyState(icon: AppIcons.rules, text: 'Du har inte lagt till några egna kostnadstyper.')
        else
          for (final c in CostType.custom)
            Card(
              child: ListTile(
                title: Text(c.label),
                subtitle: Text('BAS-konto ${c.account}'),
                trailing: IconButton(
                  icon: const Icon(AppIcons.delete),
                  tooltip: 'Ta bort',
                  onPressed: () async {
                    final ok = await confirmDialog(context,
                        title: 'Ta bort kostnadstypen?',
                        message: 'Fakturor som använder den visas som "Ej vald kostnadstyp" tills du väljer en ny.',
                        confirm: 'Ta bort');
                    if (!ok || !context.mounted) return;
                    await removeCostType(context, c);
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(AppIcons.add),
          label: const Text('Ny kostnadstyp'),
          onPressed: () async {
            await addCostTypeDialog(context);
            if (mounted) setState(() {});
          },
        ),
        ]),
        FormCard('Standardtyper', [
          Row(children: [
            Expanded(child: Text('Kostnadstyp', style: t.labelMedium?.copyWith(color: AppTheme.muted))),
            Text('BAS-konto', style: t.labelMedium?.copyWith(color: AppTheme.muted)),
          ]),
          const SizedBox(height: 4),
          for (final c in CostType.all) ...[
            Divider(height: 1, color: AppTheme.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(child: Text(c.label, style: t.bodyMedium)),
                const SizedBox(width: 8),
                StatusChip('${c.account}', color: AppTheme.seed, background: AppTheme.tint),
              ]),
            ),
          ],
        ]),
      ]),
    );
  }
}
