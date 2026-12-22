import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../app/app_update.dart';
import '../notify/reminders.dart';
import 'app_icons.dart';
import '../app/app_controller.dart';
import 'theme.dart';

/// The one download and install, shared by every [UpdateCard] and kept while no
/// card is on screen.
class UpdateFlow extends ChangeNotifier with WidgetsBindingObserver {
  double? progress;
  String? problem;

  /// Downloaded while the owner was in another app: the installer opens on return.
  File? _ready;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final file = _ready;
    if (state != AppLifecycleState.resumed || file == null) return;
    _ready = null;
    WidgetsBinding.instance.removeObserver(this);
    _open(file);
  }

  Future<void> install(UpdateInfo info, Reminders? reminders) async {
    if (progress != null) return;
    _set(0, null);
    File file;
    try {
      // For the progress notification; the download runs even when refused.
      await reminders?.requestPermission();
      file = await AppUpdater.download(info, (v) => _set(v, null));
    } catch (e) {
      _set(null, 'Hämtningen misslyckades: ${AppUpdater.failureReason(e)}. Försök igen.');
      return;
    }
    // Android does not let an app in the background open the installer.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) {
      _ready = file;
      WidgetsBinding.instance.addObserver(this);
      return;
    }
    await _open(file);
  }

  // The file is whole here; a failure from now on is the installer's, not the network's.
  Future<void> _open(File file) async {
    try {
      final r = await AppUpdater.install(file);
      _set(null, r.type == ResultType.done ? null : 'Android släppte inte igenom installationen (${r.type.name}: ${r.message}). Tillåt att Quee installerar appar i telefonens inställningar och försök igen.');
    } catch (e) {
      _set(null, 'Filen är hämtad men installationen kunde inte startas: ${AppUpdater.failureReason(e)}.');
    }
  }

  void _set(double? p, String? why) {
    progress = p;
    problem = why;
    notifyListeners();
  }
}

final updateFlow = UpdateFlow();

/// A newer version exists: one tap downloads it and hands it to Android's
/// installer. The old app is replaced and all data stays.
class UpdateCard extends StatelessWidget {
  /// In Inställningar: only the button and the bar, no card around them.
  final bool plain;
  const UpdateCard({super.key, this.plain = false});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.read(context);
    return ValueListenableBuilder<UpdateInfo?>(
      valueListenable: controller.updateAvailable,
      builder: (context, info, _) => ListenableBuilder(listenable: updateFlow, builder: (context, _) {
        if (info == null) return const SizedBox.shrink();
        if (plain) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (updateFlow.progress != null) ...[
                LinearProgressIndicator(value: updateFlow.progress),
                const SizedBox(height: 4),
                Text('${info.name}, ${(updateFlow.progress! * 100).round()} %${info.size > 0 ? ' av ${(info.size / 1048576).round()} MB' : ''}', style: Theme.of(context).textTheme.bodySmall),
              ] else ...[
                FilledButton(onPressed: () => updateFlow.install(info, AppScope.read(context).reminders), child: const Text('Uppdatera')),
                Text('${info.name}${info.size > 0 ? ', ${(info.size / 1048576).round()} MB' : ''}', style: Theme.of(context).textTheme.bodySmall),
              ],
              // A failed download must not look like nothing happened.
              if (updateFlow.problem != null) Text(updateFlow.problem!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.danger)),
            ]),
          );
        }
        final t = Theme.of(context).textTheme;
        final mb = info.size > 0 ? ', ${(info.size / 1048576).round()} MB' : '';
        return Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 12),
          child: Card(
            margin: EdgeInsets.zero,
            color: AppTheme.tint,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AppTheme.seed)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(AppIcons.download, color: AppTheme.seed),
                  const SizedBox(width: 10),
                  Expanded(child: Text(updateFlow.progress != null ? 'Uppdatering …' : 'Ny version finns', style: t.titleSmall)),
                ]),
                const SizedBox(height: 4),
                Text('${info.name}$mb. Dina uppgifter finns kvar.', style: t.bodySmall),
                if (updateFlow.progress != null) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(value: updateFlow.progress),
                  const SizedBox(height: 4),
                  Text('Hämtar … ${(updateFlow.progress! * 100).round()} %', style: t.bodySmall),
                ] else ...[
                  const SizedBox(height: 10),
                  FilledButton(onPressed: () => updateFlow.install(info, AppScope.read(context).reminders), child: const Text('Uppdatera')),
                  const SizedBox(height: 6),
                  Text('Första gången frågar Android om Quee får installera appar.', style: t.bodySmall),
                ],
                if (updateFlow.problem != null) ...[
                  const SizedBox(height: 6),
                  Text(updateFlow.problem!, style: t.bodySmall?.copyWith(color: AppTheme.danger)),
                ],
              ]),
            ),
          ),
        );
      }),
    );
  }
}
