import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_email_sender/flutter_email_sender.dart';

import '../app_icons.dart';


import '../../app/app_controller.dart';
import '../../app/app_update.dart';
import '../../domain/classifier.dart';
import '../../domain/dates.dart';
import '../../export/scan_debug_file.dart';
import '../scan/scan_context.dart';
import '../theme.dart';
import '../widgets/blur_overlay.dart';
import '../widgets/calculator.dart';

enum DuplicateChoice { showExisting, saveAnyway, cancel }

Future<DuplicateChoice> duplicateDialog(BuildContext context,
    {required String title, required List<String> lines, bool showExistingAvailable = true}) async {
  final choice = await showBlurDialog<DuplicateChoice>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Redan registrerat:'),
          const SizedBox(height: 6),
          for (final l in lines) Text('• $l'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, DuplicateChoice.cancel), child: const Text('Avbryt')),
        if (showExistingAvailable)
          TextButton(onPressed: () => Navigator.pop(c, DuplicateChoice.showExisting), child: const Text('Visa befintlig')),
        FilledButton(onPressed: () => Navigator.pop(c, DuplicateChoice.saveAnyway), child: const Text('Registrera ändå')),
      ],
    ),
  );
  return choice ?? DuplicateChoice.cancel;
}

/// Confirms the save to the user and returns to the main screen.
/// Saving was blocked: says why and shows the field that needs filling in.
void showBlocked(BuildContext context, String message, GlobalKey field) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  final target = field.currentContext;
  if (target != null) {
    Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250), alignment: 0.2);
  }
}

/// Says which month the document was filed under, since that is where it
/// shows up in Försäljning, Utgifter and Rapporter (not always this month).
void showSaved(BuildContext context, {required String date, String extra = ''}) {
  final messenger = ScaffoldMessenger.of(context);
  Navigator.of(context).popUntil((r) => r.isFirst);
  final d = SwedishDates.parseIso(date);
  final month = d == null ? '' : ' under ${SwedishDates.months[d.month - 1]} ${d.year}';
  messenger.showSnackBar(SnackBar(
    duration: const Duration(seconds: 6),
    content: Text('Registreringen har sparats$month.$extra'), // HARVEST: extra
  ));
}

class DocTypeHeader extends StatelessWidget {
  final String label;
  const DocTypeHeader({super.key, required this.label});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(10)),
            child: Text('Dokumenttyp: $label', style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppTheme.seed)),
          ),
        ),
      );
}

class NoteCard extends StatelessWidget {
  final String text;
  const NoteCard(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Card(
        color: AppTheme.warning.withValues(alpha: 0.1),
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: Icon(AppIcons.info, color: AppTheme.warning),
          title: Text(text),
        ),
      );
}

/// Layout shared by the review screens: document preview, the form, and the
/// buttons "Godkänn och spara / Skanna igen / Avbryt" (and Redigera when a
/// screen still locks its fields).
class ReviewScaffold extends StatelessWidget {
  final String title;
  final ScanContext? scan;
  final bool editing;
  final bool saving;
  final VoidCallback onSave;
  /// Null when the fields are always editable: no Redigera button.
  final VoidCallback? onEdit;
  final VoidCallback? onRescan;
  final Widget child;

  const ReviewScaffold({
    super.key,
    required this.title,
    required this.scan,
    required this.editing,
    required this.saving,
    required this.onSave,
    this.onEdit,
    required this.onRescan,
    required this.child,
  });

  Future<void> _cancel(BuildContext context) async {
    final leave = await showBlurDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Avbryt?'),
        content: const Text('Uppgifterna sparas inte.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Fortsätt granska')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Avbryt utan att spara')),
        ],
      ),
    );
    if (leave == true) {
      await scan?.discardImages();
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = scan;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel(context);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title), actions: const [CalculatorButton()]),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (s != null) _Preview(scan: s),
                    if (s == null || !editing)
                      const SizedBox.shrink()
                    else
                      const SizedBox(height: 4),
                    child,
                  ],
                ),
              ),
              Material(
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        icon: saving
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(AppIcons.check),
                        label: const Text('Godkänn och spara'),
                        onPressed: saving ? null : onSave,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (onEdit != null)
                            Expanded(
                              child: TextButton(
                                  onPressed: saving ? null : onEdit,
                                  child: Text(editing ? 'Klar med ändringar' : 'Redigera')),
                            ),
                          if (onRescan != null)
                            Expanded(child: TextButton(onPressed: saving ? null : onRescan, child: const Text('Skanna igen'))),
                          Expanded(
                            child: TextButton(
                                onPressed: saving ? null : () => _cancel(context), child: const Text('Avbryt')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final ScanContext scan;
  const _Preview({required this.scan});

  Future<void> _mailDebugFile(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final now = DateTime.now();
      final repo = AppScope.read(context).repo;
      final settings = scan.type != DocumentType.zReport
          ? null
          : {
              'kategorier': [for (final c in await repo.categories()) {'namn': c.name, 'moms': c.vat.label}],
              'regler': [for (final r in await repo.zLabelRules()) {'text': r.label, 'kategori': r.categoryId}],
              'kategoriId': {for (final c in await repo.categories()) '${c.id}': c.name},
            };
      final bytes = buildScanDebugZip(
        settings: settings,
        images: {
          for (final (i, p) in scan.imagePaths.indexed) 'bild-${i + 1}.jpg': await File(p).readAsBytes(),
          for (final (i, p) in scan.originalPaths.indexed)
            if (await File(p).exists()) 'original-${i + 1}.jpg': await File(p).readAsBytes(),
        },
        ocrText: scan.ocrText,
        ocrJson: scan.ocrJson,
        kind: scan.type.name,
        build: kBuildNumber,
        created: now,
      );
      final stamp = '${SwedishDates.iso(now)}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final dir = await getTemporaryDirectory();
      for (final f in dir.listSync()) {
        if (f is File && p.basename(f.path).startsWith('quee-felsokning-')) f.deleteSync();
      }
      final file = await File(p.join(dir.path, 'quee-felsokning-${scan.type.name}-$stamp.zip')).writeAsBytes(bytes);
      const subject = 'Quee: felsökningsfil';
      const body = 'Appen läste fel på det här pappret:\n\n(skriv vad som blev fel)\n';
      try {
        await FlutterEmailSender.send(Email(recipients: ['Quee.apps@gmail.com'], subject: subject, body: body, attachmentPaths: [file.path]));
      } catch (_) {
        // No mail app: the share menu still lists the apps that can send the file.
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: subject, text: 'Till Quee.apps@gmail.com'));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Filen kunde inte skickas: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.only(bottom: 16),
        child: ExpansionTile(
          leading: const Icon(AppIcons.image),
          title: const Text('Skannat dokument'),
          subtitle: const Text('Tryck för att jämföra med bilden'),
          children: [
            for (final path in scan.imagePaths)
              GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Skannat dokument')),
                          body: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(File(path)))),
                        ))),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: Image.file(File(path), fit: BoxFit.contain),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(AppIcons.mail),
                  label: const Text('Mejla felsökningsfil'),
                  onPressed: () => _mailDebugFile(context),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Läser appen fel? Ett mejl till oss öppnas med bilden och den avlästa texten bifogade. Inget skickas förrän du trycker Skicka.',
                  style: TextStyle(fontSize: 12)),
            ),
            ExpansionTile(
              title: const Text('Avläst text'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(scan.ocrText, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      );
}
