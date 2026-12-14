import 'package:flutter/material.dart';

import '../app_icons.dart';

import '../../app/app_controller.dart';
import '../../app/month_data.dart';
import 'blur_overlay.dart';
import 'period_sheet.dart';

// The month's data lives in app; exported here so existing imports keep working.
export '../../app/month_data.dart' show MonthData, YearMonth;

class MonthSwitcher extends StatelessWidget {
  final YearMonth value;
  final ValueChanged<YearMonth> onChanged;
  const MonthSwitcher({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
              tooltip: 'Föregående månad',
              icon: const Icon(AppIcons.chevronLeft),
              onPressed: () => onChanged(value.previous)),
          Builder(builder: (at) => TextButton.icon(
              onPressed: () async {
                final p = await pickMonth(at, value.year, value.month);
                if (p != null) onChanged(YearMonth(p.$1, p.$2));
              },
              iconAlignment: IconAlignment.end,
              icon: const Icon(AppIcons.expand, size: 16),
              label: Text(value.title, style: Theme.of(context).textTheme.titleMedium))),
          IconButton(
              tooltip: 'Nästa månad',
              icon: const Icon(AppIcons.chevronRight),
              onPressed: () => onChanged(value.next)),
        ],
      );
}

/// Reloads [loader] whenever app data changes or [deps] change.
class Reloading<T> extends StatefulWidget {
  final Future<T> Function(AppController c) loader;
  final Widget Function(BuildContext context, T data) builder;
  final Object? deps;
  const Reloading({super.key, required this.loader, required this.builder, this.deps});

  @override
  State<Reloading<T>> createState() => _ReloadingState<T>();
}

class _ReloadingState<T> extends State<Reloading<T>> {
  Future<T>? _future;
  int? _revision;
  Object? _deps;

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    if (_future == null || _revision != c.revision || _deps != widget.deps) {
      _revision = c.revision;
      _deps = widget.deps;
      _future = widget.loader(c);
    }
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Något gick fel när uppgifterna lästes in.\n${snap.error}')));
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return widget.builder(context, snap.data as T);
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      );
}

Future<bool> confirmDialog(BuildContext context,
    {required String title, required String message, required String confirm}) async {
  final ok = await showBlurDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
      ],
    ),
  );
  return ok == true;
}
