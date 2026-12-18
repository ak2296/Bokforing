import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../app_icons.dart';
import '../harvest.dart'; // HARVEST
import '../theme.dart';
import '../widgets/common.dart';

/// "Inlärda fält": where each supplier prints a field, learned from the
/// user's corrections. Each can be removed; the app then reads that field
/// with the normal rules again.
class HintsPage extends StatelessWidget {
  const HintsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Inlärda fält')),
        body: Reloading(
          loader: (c) async => (
            await c.repo.allHints(),
            await c.repo.zLabelRules(learned: true),
            await c.repo.categories(includeInactive: true),
          ),
          builder: (context, data) {
            final (hints, rows, cats) = data;
            final t = Theme.of(context).textTheme;
            if (hints.isEmpty && rows.isEmpty) {
              return ListView(padding: const EdgeInsets.all(16), children: const [
                Card(
                  child: EmptyState(
                    icon: AppIcons.rules,
                    text: 'Inget inlärt ännu. När du rättar ett fält efter en skanning, och rätt värde står på pappret, '
                        'lär sig appen var just den leverantören skriver det.',
                  ),
                ),
              ]);
            }
            String? last;
            String? name(int? id) => id == null ? null : cats.where((c) => c.id == id).firstOrNull?.name;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                HarvestLearned(hints.length + rows.length), // HARVEST
                if (hints.isNotEmpty)
                  Text('Appen läser fältet efter de här orden på leverantörens dokument först. Ett värde som hittas så '
                      'markeras "Kontrollera".', style: t.bodySmall),
                const SizedBox(height: 8),
                for (final h in hints) ...[
                  if (h.supplier != last) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                      child: Text(last = h.supplier, style: t.titleSmall),
                    ),
                  ],
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      title: Text(h.field.label),
                      subtitle: Text('Efter "${h.label}"${h.hits > 1 ? ' · stämt ${h.hits} gånger' : ''}'),
                      trailing: IconButton(
                        tooltip: 'Glöm',
                        icon: Icon(AppIcons.delete, color: AppTheme.muted),
                        onPressed: () async {
                          final c = AppScope.read(context);
                          await c.repo.forgetHint(h.key, h.field);
                          c.dataChanged();
                        },
                      ),
                    ),
                  ),
                ],
                if (rows.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                    child: Text('Z-rapportens rader', style: t.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text('Rader som du valde kategori för och som kom tillbaka på en senare rapport. '
                        'Dina egna fält finns under Fält på Z-rapport.', style: t.bodySmall),
                  ),
                  for (final r in rows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        title: Text('"${r.label}"'),
                        subtitle: Text(r.categoryId == null ? 'Räknas inte med' : 'Registreras som: ${name(r.categoryId) ?? 'okänd kategori'}'),
                        trailing: IconButton(
                          tooltip: 'Glöm',
                          icon: Icon(AppIcons.delete, color: AppTheme.muted),
                          onPressed: () async {
                            final c = AppScope.read(context);
                            await c.repo.deleteZLabelRule(r.label);
                            c.dataChanged();
                          },
                        ),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      );
}
