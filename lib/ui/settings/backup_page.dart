import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';

import '../../data/activation_cloud.dart';
import '../../app/pin_lock.dart';
import '../../app/activation_service.dart';
import '../app_icons.dart';

import '../../app/app_controller.dart';
import '../../domain/dates.dart';
import '../../export/auto_backup.dart';
import '../../export/recovery_code.dart';
import '../../export/backup.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/blur_overlay.dart';

/// Automatic backup to a folder the user picked, a copy through the share
/// menu, and manual export and import. Every file is encrypted with the
/// user's password. Nothing is uploaded by the app itself.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;

  /// Folder name, last backup, error; null while loading.
  ({bool active, String? folder, String name, DateTime? last, String? error})? _auto;

  /// The Drive card's state.
  ({bool active, DateTime? last, String? error})? _drive;

  ({bool on, bool sent})? _recovery;

  AutoBackup _service(BuildContext context) {
    final c = AppScope.read(context);
    return c.autoBackup ?? AutoBackup(c.repo);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_auto == null) _loadAuto();
  }

  Future<void> _loadAuto() async {
    final a = _service(context);
    final state = (
      active: await a.active(),
      folder: await a.folder(),
      name: await a.folderName(),
      last: await a.last(),
      error: await a.lastError(),
    );
    final drive = (active: await a.driveActive(), last: await a.driveLast(), error: await a.driveError());
    final code = await a.recoveryCode() != null;
    final sent = code && await a.recoverySent();
    if (mounted) {
      setState(() {
        _auto = state;
        _drive = drive;
        _recovery = (on: code, sent: sent);
      });
    }
  }

  /// Asks for the consent and turns recovery on; [asked] is true when the user
  /// pressed the button for it, so a missing e-mail is explained.
  /// [asked] is true when the user pressed the button for it, so missing
  /// company details are explained.
  Future<void> _turnOnRecovery({bool asked = true}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final done = await offerRecovery(context, _service(context));
      if (done == null && asked) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Fyll först i företagsnamn och organisationsnummer under Inställningar → Företagsuppgifter.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _loadAuto();
    }
  }

  Widget _recoveryCard() {
    final t = Theme.of(context).textTheme;
    final r = _recovery;
    if (r == null) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Glömt lösenordet?', style: t.titleSmall),
          const SizedBox(height: 4),
          Text(
            !r.on
                ? 'Slå på återställning, så kan du få en kod till din e-post om du glömmer lösenordet.'
                : (r.sent
                    ? 'Återställning är på. Behöver du koden trycker du på Glömt lösenordet? när du återställer.'
                    : 'Återställning är på men inte klar. Kontrollera nätet och e-posten under Företagsuppgifter.'),
            style: t.bodySmall,
          ),
          if (!r.on) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _busy ? null : _turnOnRecovery, child: const Text('Slå på återställning')),
          ],
        ]),
      ),
    );
  }

  Future<void> _turnOnDrive() async {
    final a = _service(context);
    final messenger = ScaffoldMessenger.of(context);
    String? password;
    if (!await a.hasPassword()) {
      if (!mounted) return;
      password = await _askPassword(confirm: true);
      if (password == null) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      if (await a.turnOnDrive(password)) {
        await a.runDrive();
        messenger.showSnackBar(const SnackBar(content: Text('Google Drive är kopplat. Första kopian finns i mappen Quee.')));
        if (mounted) await _turnOnRecovery(asked: false);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Det gick inte att spara på Google Drive: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _loadAuto();
    }
  }

  Future<void> _runDrive() async {
    final messenger = ScaffoldMessenger.of(context);
    final a = _service(context);
    setState(() => _busy = true);
    try {
      await a.runDrive();
      messenger.showSnackBar(const SnackBar(content: Text('Sparad på Google Drive.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Det gick inte att spara på Google Drive: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _loadAuto();
    }
  }

  Future<void> _turnOffDrive() async {
    final a = _service(context);
    final ok = await confirmDialog(context,
        title: 'Koppla från Google Drive?',
        message: 'Kopiorna som redan finns på din Drive ligger kvar. Appen sparar inga nya.',
        confirm: 'Koppla från');
    if (!ok) return;
    await a.turnOffDrive();
    await _loadAuto();
  }

  Future<void> _turnOn() async {
    final a = _service(context);
    final messenger = ScaffoldMessenger.of(context);
    final dir = await a.pickFolder();
    if (dir == null || !mounted) return;
    // One password for both copies: only asked when none is saved.
    String? password;
    if (!await a.hasPassword()) {
      if (!mounted) return;
      password = await _askPassword(confirm: true);
      if (password == null) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await a.turnOn(dir.uri, dir.name, password);
      await a.runNow();
      final where = await a.folderName();
      messenger.showSnackBar(SnackBar(content: Text('Automatisk säkerhetskopia är på. Första kopian finns i $where.')));
      if (mounted) await _turnOnRecovery(asked: false);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Det gick inte att spara i mappen: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _loadAuto();
    }
  }

  Future<void> _runNow() async {
    final messenger = ScaffoldMessenger.of(context);
    final a = _service(context);
    setState(() => _busy = true);
    try {
      final name = await a.runNow();
      messenger.showSnackBar(SnackBar(content: Text('Sparad som $name.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Det gick inte att spara: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _loadAuto();
    }
  }

  Future<void> _turnOff() async {
    final a = _service(context);
    final ok = await confirmDialog(context,
        title: 'Stänga av automatisk säkerhetskopia?',
        message: 'Kopiorna som redan finns i mappen ligger kvar. Appen sparar inga nya.',
        confirm: 'Stäng av');
    if (!ok) return;
    await a.turnOff();
    await _loadAuto();
  }

  Future<void> _share() async {
    final a = _service(context);
    final messenger = ScaffoldMessenger.of(context);
    String? password;
    if (!(_auto?.active ?? false)) {
      password = await _askPassword(confirm: true);
      if (password == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await a.share(password: password);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Kopian kunde inte skapas: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassword({required bool confirm}) => askBackupPassword(context, confirm: confirm);

  Future<void> _export() async {
    final controller = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final password = await _askPassword(confirm: true);
    if (password == null) return;
    setState(() => _busy = true);
    try {
      final data = await Backup.collect(controller.repo.db);
      if (!mounted) return;
      final bytes = await Backup.encrypt(data, password, code: await _service(context).recoveryCode());
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Spara säkerhetskopia',
        fileName: 'quee_sakerhetskopia_${SwedishDates.iso(DateTime.now())}.bkp',
        bytes: bytes,
      );
      if (uri != null) {
        await controller.repo.setSetting('last_backup', DateTime.now().toIso8601String());
        messenger.showSnackBar(const SnackBar(content: Text('Säkerhetskopian har sparats.')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Säkerhetskopian kunde inte sparas: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      await restoreBackupFromFile(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _autoCard() {
    final t = Theme.of(context).textTheme;
    final a = _auto;
    if (a == null) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
    final lost = !a.active && a.folder != null;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconTile(a.active ? AppIcons.checkCircle : AppIcons.backup,
                background: a.active ? AppTheme.tint : AppTheme.hairline, color: a.active ? AppTheme.seed : AppTheme.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Automatisk säkerhetskopia', style: t.titleSmall),
                Text(a.active ? 'På · mapp: ${a.name}' : (lost ? 'Mappen behöver väljas igen' : 'Av'), style: t.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          if (a.active) ...[
            Text(a.last == null ? 'Ingen kopia sparad ännu.' : 'Senaste kopian: ${when(a.last!)}', style: t.bodyMedium),
            if (a.error != null) ...[
              const SizedBox(height: 6),
              Text('Senaste försöket misslyckades: ${a.error}', style: t.bodySmall?.copyWith(color: AppTheme.warning)),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(AppIcons.save, size: 18),
                  label: const Text('Spara nu'),
                  onPressed: _busy ? null : _runNow,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(AppIcons.files, size: 18),
                  label: const Text('Byt mapp'),
                  onPressed: _busy ? null : _turnOn,
                ),
              ),
            ]),
            TextButton(onPressed: _busy ? null : _turnOff, child: const Text('Stäng av')),
          ] else ...[
            Text(
              lost
                  ? 'Appen får inte längre spara i den valda mappen, t.ex. efter en återställning. Välj mappen igen.'
                  : 'Appen sparar en krypterad kopia i en mapp du väljer, efter varje ändring (högst en fil per dag). '
                      'De $keepText senaste behålls. Kopiorna finns kvar även om appens data rensas eller appen tas bort.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(AppIcons.files),
              label: Text(lost ? 'Välj mappen igen' : 'Välj mapp och slå på'),
              onPressed: _busy ? null : _turnOn,
            ),
          ],
        ]),
      ),
    );
  }

  static const keepText = '${AutoBackup.keep}';

  static String when(DateTime d) {
    final local = d.toLocal();
    return '${SwedishDates.iso(local)} kl. ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _driveCard() {
    final t = Theme.of(context).textTheme;
    final d = _drive;
    if (d == null) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconTile(d.active ? AppIcons.checkCircle : AppIcons.cloudUpload,
                background: d.active ? AppTheme.tint : AppTheme.hairline, color: d.active ? AppTheme.seed : AppTheme.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Kopia i Google Drive', style: t.titleSmall),
                Text(d.active ? 'På · Min enhet/Quee' : 'Av', style: t.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          if (d.active) ...[
            Text(d.last == null ? 'Ingen kopia sparad ännu.' : 'Senaste kopian: ${when(d.last!)}', style: t.bodyMedium),
            if (d.error != null) ...[
              const SizedBox(height: 6),
              Text('Senaste försöket misslyckades: ${d.error}', style: t.bodySmall?.copyWith(color: AppTheme.warning)),
            ],
            const SizedBox(height: 12),
            // Access was taken away: only Google's own screens give it back.
            if (d.error?.contains('Koppla Google Drive igen') ?? false) ...[
              FilledButton(onPressed: _busy ? null : _turnOnDrive, child: const Text('Koppla igen')),
              const SizedBox(height: 8),
            ],
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(AppIcons.save, size: 18),
                  label: const Text('Spara nu'),
                  onPressed: _busy ? null : _runDrive,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: _busy ? null : _turnOffDrive, child: const Text('Koppla från'))),
            ]),
          ] else ...[
            Text(
              'Appen sparar en krypterad kopia i mappen Quee på din Drive efter varje ändring (högst en fil per dag). '
              'De $keepText senaste behålls. Går telefonen sönder finns dina uppgifter kvar.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(AppIcons.cloudUpload),
              label: const Text('Koppla Google Drive'),
              onPressed: _busy ? null : _turnOnDrive,
            ),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Säkerhetskopiering')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _autoCard(),
          const SizedBox(height: 8),
          Text(
            'Välj gärna Dokument; appen skapar mappen Quee där. Ligger mappen på telefonen försvinner den '
            'med telefonen, så ha en kopia i molnet också.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 12),
          _driveCard(),
          const SizedBox(height: 8),
          _recoveryCard(),
          const SizedBox(height: 20),
          if (_busy) ...[const LinearProgressIndicator(), const SizedBox(height: 8)],
          Text('Skicka en kopia', style: t.titleSmall),
          const SizedBox(height: 4),
          Text('Skicka en kopia till OneDrive, Box, e-post eller annat via telefonens delningsmeny.',
              style: t.bodySmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(AppIcons.cloudUpload),
            label: const Text('Skicka kopia'),
            onPressed: _busy ? null : _share,
          ),
          const SizedBox(height: 20),
          Text('Spara eller återställ själv', style: t.titleSmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(AppIcons.save),
            label: const Text('Exportera säkerhetskopia'),
            onPressed: _busy ? null : _export,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(AppIcons.restore),
            label: const Text('Importera säkerhetskopia'),
            onPressed: _busy ? null : _import,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(14)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(AppIcons.lock, size: 20, color: AppTheme.seed),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Spara ditt lösenord', style: t.titleSmall),
                  Text(
                    'Utan lösenordet går en kopia inte att öppna, om du inte slagit på återställning. Kopiorna är krypterade med det och packade, så de tar lite plats. '
                    'Bilder och API-nyckel följer inte med. Vid import går det bra med både .bkp-filen och en ZIP-fil som innehåller den.',
                    style: t.bodySmall,
                  ),
                ]),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Asks for consent and the e-mail, then makes the recovery code and leaves it
/// with Quee. Null when the company has no name or number yet, false when the
/// user said no or already has a code.
Future<bool?> offerRecovery(BuildContext context, AutoBackup a) async {
  final repo = AppScope.read(context).repo;
  final messenger = ScaffoldMessenger.of(context);
  if (await a.recoveryCode() != null) return false;
  final profile = await repo.profile();
  if (profile.name.trim().isEmpty || profile.orgNumber.trim().isEmpty) return null;
  if (!context.mounted) return false;
  final email = await _askConsent(context, profile.email);
  if (email == null) return false;
  if (email != profile.email.trim()) {
    await repo.saveProfile(profile.copyWith(email: email));
    unawaited(ActivationService(repo, ActivationCloud(SecureLockStore())).syncAddress());
  }
  await a.setRecoveryCode();
  try {
    await a.syncRecovery();
    // The copies made from now on open with the code too.
    if (await a.active()) await a.runNow();
    if (await a.driveActive()) await a.runDrive();
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Kopian kunde inte sparas: $e')));
  }
  return true;
}

/// Once, for a phone that had backup on before recovery came.
Future<void> offerRecoveryOnce(BuildContext context) async {
  final app = AppScope.read(context);
  final a = app.autoBackup;
  const asked = 'recovery_asked';
  if (a == null || await app.repo.boolSetting(asked)) return;
  if (await a.recoveryCode() != null || !(await a.active() || await a.driveActive())) return;
  final profile = await app.repo.profile();
  if (profile.name.trim().isEmpty || profile.orgNumber.trim().isEmpty || !context.mounted) return;
  await app.repo.setBoolSetting(asked, true);
  if (context.mounted) await offerRecovery(context, a);
}

/// The e-mail to send a code to, or null for "Inte nu".
Future<String?> _askConsent(BuildContext context, String current) {
  final email = TextEditingController(text: current);
  var agreed = false;
  return showBlurDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Återställning om du glömmer lösenordet'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Glömmer du lösenordet kan du få en återställningskod till din e-post.'),
            const SizedBox(height: 16),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'E-post'),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: agreed,
              onChanged: (v) => setState(() => agreed = v ?? false),
              title: const Text('Jag godkänner att Quee sparar min återställningskod, e-post och företagets uppgifter.'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Inte nu')),
          FilledButton(
              onPressed: agreed && email.text.contains('@') ? () => Navigator.pop(c, email.text.trim()) : null,
              child: const Text('Slå på')),
        ],
      ),
    ),
  );
}

/// Writes the e-mail that asks Quee for the recovery code. After a new install
/// the app knows nothing yet, so the user fills in the three details.
Future<void> askForRecoveryCode(BuildContext context) async {
  final repo = AppScope.read(context).repo;
  final messenger = ScaffoldMessenger.of(context);
  final profile = await repo.profile();
  if (!context.mounted) return;
  final name = TextEditingController(text: profile.name);
  final org = TextEditingController(text: profile.orgNumber);
  final email = TextEditingController(text: profile.email);
  String? error;
  final send = await showBlurDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Få återställningskod'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Skicka ett mejl till Quee. Koden kommer till din e-post.'),
          const SizedBox(height: 16),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Företagsnamn')),
          const SizedBox(height: 12),
          TextField(controller: org, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Organisationsnummer')),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-post')),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty || org.text.trim().isEmpty || !email.text.contains('@')) {
                setState(() => error = 'Fyll i alla tre.');
              } else {
                Navigator.pop(c, true);
              }
            },
            child: const Text('Skriv mejlet'),
          ),
        ],
      ),
    ),
  );
  if (send != true) return;
  try {
    await FlutterEmailSender.send(Email(
      recipients: const ['quee.apps@gmail.com'],
      subject: 'Återställningskod',
      body: 'Jag har glömt lösenordet till min säkerhetskopia.\n\n'
          'Företagsnamn: ${name.text.trim()}\nOrganisationsnummer: ${org.text.trim()}\nE-post: ${email.text.trim()}\n',
    ));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Ingen e-postapp hittades. Mejla quee.apps@gmail.com.')));
  }
}

/// Asks for the backup password; [confirm] asks twice for a new one.
Future<String?> askBackupPassword(BuildContext context, {required bool confirm}) async {
  final p1 = TextEditingController();
  final p2 = TextEditingController();
  String? error;
  return showBlurDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(confirm ? 'Välj lösenord för säkerhetskopian' : 'Öppna säkerhetskopian'),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (confirm) ...[
              const Text('Utan lösenordet går säkerhetskopian inte att öppna. Skriv upp det på ett säkert ställe.'),
              const SizedBox(height: 16),
            ],
            TextField(
                controller: p1,
                obscureText: true,
                decoration: InputDecoration(labelText: confirm ? 'Lösenord' : 'Lösenord eller återställningskod')),
            if (!confirm)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => askForRecoveryCode(c), child: const Text('Glömt lösenordet?'))),
            if (confirm) ...[
              const SizedBox(height: 12),
              TextField(controller: p2, obscureText: true, decoration: const InputDecoration(labelText: 'Upprepa lösenord')),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
            ],
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Avbryt')),
          FilledButton(
            onPressed: () {
              if (p1.text.length < 8) {
                setState(() => error = 'Minst 8 tecken.');
              } else if (confirm && p1.text != p2.text) {
                setState(() => error = 'Lösenorden är inte lika.');
              } else {
                Navigator.pop(c, p1.text);
              }
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}


/// Lets the user pick a backup file (.bkp or a ZIP with one), asks for its
/// password, shows what it holds and replaces all data after a yes. Returns
/// true when the data was restored.
Future<bool> restoreBackupFromFile(BuildContext context) async {
  final controller = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty || !context.mounted) return false;
  final password = await askBackupPassword(context, confirm: false);
  if (password == null || !context.mounted) return false;
  try {
    final bytes = await files.first.readAsBytes();
    final backup = await Backup.decrypt(bytes, password);
    if (!context.mounted) return false;
    final ok = await confirmDialog(context,
        title: 'Ersätta all data?',
        message: '${Backup.summary(backup)}\n\nAll data som finns i appen nu ersätts med säkerhetskopian. '
            'Exportera gärna en säkerhetskopia av nuvarande data först.',
        confirm: 'Ersätt');
    if (!ok) return false;
    final auto = controller.autoBackup ?? AutoBackup(controller.repo);
    await auto.restore(backup);
    final code = backup['recovery_code'] as String?;
    controller.dataChanged();
    messenger.showSnackBar(const SnackBar(content: Text('Säkerhetskopian har återställts.')));
    // Opened with the code: the forgotten password is replaced.
    if (code != null && RecoveryCode.normalize(password) == code && context.mounted) {
      final fresh = await askBackupPassword(context, confirm: true);
      if (fresh != null) await auto.setPassword(fresh);
    }
    return true;
  } on BackupException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Säkerhetskopian kunde inte läsas: $e')));
  }
  return false;
}

