import 'dart:async';

import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../update_card.dart';

import '../../app/activation_service.dart';
import '../../app/app_controller.dart';
import '../../data/activation_cloud.dart';
import '../../app/pin_lock.dart';
import '../../app/settings_keys.dart';
import '../../domain/license.dart';
import '../../domain/release_notes.dart';
import '../../app/app_update.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../../domain/tax_estimate.dart';
import '../../domain/vat.dart';
import '../../notify/reminders.dart';
import '../history_page.dart';
import '../lock/pin_screens.dart';
import '../theme.dart';
import '../widgets/ledger_parts.dart';
import 'accounting_page.dart';
import 'activation_page.dart';
import 'ai_settings_page.dart';
import 'backup_page.dart';
import 'balances_page.dart';
import 'category_editor.dart';
import 'closed_days_page.dart';
import 'cost_types_page.dart';
import 'hints_page.dart';
import 'notification_tile.dart';
import 'storage_page.dart';
import 'guide_reader.dart';
import 'whats_new_page.dart';
import 'z_fields_page.dart';
import '../widgets/blur_overlay.dart';
import '../widgets/fields.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _search = TextEditingController();

  /// The group shown instead of the home list; null = home.
  String? _openGroup;
  bool _searching = false;
  bool _loading = true;
  bool _keepImages = false;
  bool _roundExpenses = false;
  bool _updateCheck = true;
  bool _bioAvailable = false;
  bool _reminders = true;
  bool _notifAllowed = true;
  bool _notesNew = false;
  int _reminderDays = Reminders.defaultDays;

  /// Days after a day without a Z-report that the reminder comes; null is off.
  int? _zDelay = Reminders.defaultZDelay;
  BusinessProfile _profile = const BusinessProfile();
  CompanyForm? _form;
  LicenseState? _license;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final pinLock = AppScope.read(context).pinLock;
    final p = await repo.profile();
    final form = await repo.companyForm();
    final license = await repo.licenseState();
    final keep = await repo.boolSetting(SettingsKeys.keepImages);
    final roundExpenses = await repo.boolSetting(SettingsKeys.roundExpenses);
    final updateCheck = await repo.boolSetting(SettingsKeys.updateCheck, fallback: true);
    final reminders = await Reminders.enabled(repo);
    final days = await Reminders.days(repo);
    final zDelay = await Reminders.zDelay(repo);
    final bio = await pinLock?.biometricAvailable ?? false;
    final notesNew = await notesSeen(repo) < latestNoteId;
    if (!mounted) return;
    setState(() {
      _profile = p;
      _form = form;
      _license = license;
      _keepImages = keep;
      _roundExpenses = roundExpenses;
      _updateCheck = updateCheck;
      _reminders = reminders;
      _reminderDays = days;
      _zDelay = zDelay;
      _bioAvailable = bio;
      _notesNew = notesNew;
      _loading = false;
    });
  }

  Future<void> _turnOnLock(PinLock lock) async {
    final auto = AppScope.read(context).autoBackup;
    final backupOff = !((await auto?.active() ?? false) || (await auto?.driveActive() ?? false));
    if (!mounted) return;
    await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => PinSetupPage(lock: lock, backupOff: backupOff)));
  }

  Future<void> _turnOffLock(PinLock lock) async {
    if (await confirmPin(context, lock, title: 'Stäng av PIN-kod')) await lock.clear();
  }

  Future<void> _changePin(PinLock lock) async {
    if (!await confirmPin(context, lock, title: 'Byt PIN-kod') || !mounted) return;
    await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => PinSetupPage(lock: lock, backupOff: false)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pinLock = AppScope.read(context).pinLock;
    final controller = AppScope.read(context);
    final query = _search.text.trim().toLowerCase();

    Widget nav(IconData icon, String title, String subtitle, Widget Function() page, {bool reload = false}) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: subtitle.isEmpty ? null : Text(subtitle),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page()));
            if (reload) _load();
          },
        );

    final groups = <_Group>[
      _Group(AppIcons.settings, 'Utseende', 'Ljust, mörkt eller som telefonen', [
        _Entry(
          'utseende, ljust, mörkt läge, tema, färg, dark mode',
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: controller.themeMode,
              builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto), label: Text('Auto')),
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Ljust')),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Mörkt')),
                ],
                selected: {mode},
                showSelectedIcon: false,
                onSelectionChanged: (s) => controller.setThemeMode(s.first),
              ),
            ),
          ),
        ),
      ]),
      _Group(AppIcons.store, 'Företag', 'Företagsuppgifter', [
        _Entry(
          'företagsnamn, organisationsnummer, adress, bolagsform, enskild firma, aktiebolag, uppskattad skatt, skattesats i procent, preliminärskatt, F-skatt, räkenskapsår, andra företagsnamn',
          ListTile(
            leading: const Icon(AppIcons.store),
            title: const Text('Företagsuppgifter'),
            subtitle: const Text('Namn, org.nr, adress, bolagsform och preliminär skatt'),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CompanyPage()));
              _load();
            },
          ),
        ),
      ]),
      _Group(AppIcons.report, 'Redovisning', 'Redovisare och ingående balanser', [
        _Entry(
          'redovisare, revisor, redovisningsperiod, månad kvartal halvår år, e-post och sms till redovisaren',
          ListTile(
            leading: const Icon(AppIcons.mail),
            title: const Text('Redovisning'),
            subtitle: const Text('Hur ofta du lämnar underlag och vem din redovisare är'),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountingPage())),
          ),
        ),
        _Entry(
          'ingående balanser, bankkonto och saldo, tillgångar, lån och skulder, eget kapital, balansräkning',
          ListTile(
            leading: const Icon(AppIcons.report),
            title: const Text('Ingående balanser'),
            subtitle: const Text('Bank, tillgångar och lån. Behövs för balansräkningen.'),
            trailing: const Icon(AppIcons.chevronRight),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BalancesPage())),
          ),
        ),
      ]),
      _Group(AppIcons.register, 'Försäljning', 'Stängda dagar, kategorier, fält på Z-rapport', [
        _Entry('stängda dagar, helgdagar, veckodagar, semester, saknad Z-rapport',
            nav(AppIcons.calendar, 'Stängda dagar', 'Veckodagar och enstaka dagar utan Z-rapport', () => const ClosedDaysPage())),
        _Entry('försäljningskategorier, momssats per kategori, moms 6 12 25',
            nav(AppIcons.category, 'Försäljningskategorier', 'Namn och momssats per kategori', () => const CategoriesPage())),
        _Entry('rader på Z-rapporten, kort, kontant, Swish, vad en rad räknas som',
            nav(AppIcons.rules, 'Fält på Z-rapport', 'Vad varje rad på Z-rapporten registreras som', () => const ZFieldsPage())),
      ]),
      _Group(AppIcons.expenses, 'Utgifter och skanning', 'Avrunda, kostnadstyper, inlärda fält, analys online', [
        _Entry(
          'avrunda utgifter, hela kronor, ören',
          SwitchListTile(
            secondary: const Icon(AppIcons.payments),
            title: const Text('Avrunda utgifter till hela kronor'),
            subtitle: const Text(
                'Listor och rapporter visar och summerar summa och moms i hela kronor. Det sparade beloppet ändras inte.'),
            value: _roundExpenses,
            onChanged: (v) async {
              await controller.repo.setBoolSetting(SettingsKeys.roundExpenses, v);
              controller.dataChanged();
              if (mounted) setState(() => _roundExpenses = v);
            },
          ),
        ),
        _Entry('kostnadstyper, utgiftstyper, bokföringskonto, BAS-konto',
            nav(AppIcons.rules, 'Kostnadstyper', 'Lägg till egna typer för kostnader som inte passar någon standardtyp', () => const CostTypesPage())),
        _Entry('leverantörer, inlärda fält, var appen läser summa moms nummer och datum',
            nav(AppIcons.rules, 'Inlärda fält', 'Var varje leverantör skriver summa, moms, nummer och datum', () => const HintsPage())),
        _Entry('analys online, AI, API-nyckel, Google, svårlästa dokument',
            nav(AppIcons.ai, 'Förbättrad analys online', 'Av som standard. Skickar en bild till Google bara när du godkänner det.', () => const AiSettingsPage())),
      ]),
      _Group(AppIcons.notifications, 'Påminnelser', _reminders ? 'Fakturor, saknad Z-rapport · $_reminderDays dagar före' : 'Av', [
        _Entry('tillåt aviseringar, notiser, blockerade notiser', NotificationPermissionTile(onChanged: (ok) {
          if (mounted && ok != _notifAllowed) setState(() => _notifAllowed = ok);
        })),
        _Entry(
          'påminnelser om fakturor, förfallodag, att betala, notiser',
          SwitchListTile(
            secondary: const Icon(AppIcons.notifications),
            title: const Text('Påminn om fakturor som ska betalas'),
            subtitle: Text(_reminders && !_notifAllowed
                ? 'Telefonen blockerar aviseringar från Quee. Tillåt dem ovan, annars kommer ingen påminnelse.'
                : 'En avisering i telefonen före förfallodagen och på förfallodagen.'),
            value: _reminders,
            onChanged: (v) async {
              await controller.repo.setBoolSetting(Reminders.enabledKey, v);
              if (v) await controller.reminders?.requestPermission();
              controller.dataChanged();
              if (mounted) setState(() => _reminders = v);
            },
          ),
        ),
        if (_reminders)
          _Entry(
            'påminnelse om saknad Z-rapport, kväll, tidpunkt',
            ListTile(
              leading: const Icon(AppIcons.notifications, color: Colors.transparent),
              title: const Text('Påminn om saknad Z-rapport'),
              subtitle: const Text('Kl 18, om dagen inte är stängd och Z-rapporten inte är skannad.'),
              trailing: DropdownButton<int>(
                value: _zDelay ?? -1,
                items: const [
                  DropdownMenuItem(value: -1, child: Text('Av')),
                  DropdownMenuItem(value: 0, child: Text('Samma kväll')),
                  DropdownMenuItem(value: 1, child: Text('Nästa kväll')),
                  DropdownMenuItem(value: 2, child: Text('Två kvällar efter')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  await controller.repo.setSetting(Reminders.zDelayKey, v < 0 ? 'off' : '$v');
                  controller.dataChanged();
                  if (mounted) setState(() => _zDelay = v < 0 ? null : v);
                },
              ),
            ),
          ),
        if (_reminders)
          _Entry(
            'påminnelse antal dagar före förfallodagen',
            ListTile(
              leading: const Icon(AppIcons.notifications, color: Colors.transparent),
              title: const Text('Påminn dagar före förfallodagen'),
              trailing: DropdownButton<int>(
                value: _reminderDays,
                items: [
                  for (final d in const [1, 2, 3, 5, 7, 10]) DropdownMenuItem(value: d, child: Text('$d')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  await controller.repo.setSetting(Reminders.daysKey, '$v');
                  controller.dataChanged();
                  if (mounted) setState(() => _reminderDays = v);
                },
              ),
            ),
          ),
      ]),
      _Group(AppIcons.lock, 'Säkerhet', pinLock == null ? 'Integritet' : 'PIN-kod ${pinLock.enabled ? 'på' : 'av'}, fingeravtryck, integritet', [
        if (pinLock != null)
          _Entry(
            'PIN-kod, lösenord, lås appen, fingeravtryck, biometri',
            ListenableBuilder(
              listenable: pinLock,
              builder: (context, _) => Column(children: [
                SwitchListTile(
                  secondary: const Icon(AppIcons.lock),
                  title: const Text('Lås appen med PIN-kod'),
                  subtitle: const Text('PIN-koden frågas när appen öppnas och efter två minuter i bakgrunden.'),
                  value: pinLock.enabled,
                  onChanged: (v) => v ? _turnOnLock(pinLock) : _turnOffLock(pinLock),
                ),
                if (pinLock.enabled && _bioAvailable)
                  SwitchListTile(
                    secondary: const Icon(Icons.fingerprint),
                    title: const Text('Fingeravtryck'),
                    subtitle: const Text('Lås upp med fingeravtryck. PIN-koden finns kvar om det inte fungerar.'),
                    value: pinLock.biometricEnabled,
                    onChanged: (v) async {
                      final ok = await pinLock.setBiometric(v);
                      if (!ok && v && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Fingeravtrycket kunde inte bekräftas. Inget ändrades.')));
                      }
                    },
                  ),
                if (pinLock.enabled)
                  ListTile(
                    leading: const SizedBox(width: 24),
                    title: const Text('Byt PIN-kod'),
                    onTap: () => _changePin(pinLock),
                  ),
              ]),
            ),
          ),
        _Entry('integritet, personuppgifter, GDPR, vad som skickas', nav(AppIcons.lock, 'Integritet', '', () => const PrivacyPage())),
      ]),
      _Group(AppIcons.backup, 'Data', 'Säkerhetskopia, historik, originalbilder, lagring', [
        _Entry('säkerhetskopia, backup, exportera, importera, återställa, moln, byta telefon',
            nav(AppIcons.backup, 'Säkerhetskopiering', 'Exportera eller importera säkerhetskopia', () => const BackupPage())),
        _Entry('historik, alla registreringar, raderade, status',
            nav(AppIcons.history, 'Historik', 'Alla registreringar med status', () => const HistoryPage())),
        _Entry(
          'originalbilder, foton, spara bilder',
          SwitchListTile(
            secondary: const Icon(AppIcons.image),
            title: const Text('Behåll originalbilder'),
            subtitle: const Text('Av: bilden tas bort efter att du godkänt uppgifterna. Texten sparas ändå.'),
            value: _keepImages,
            onChanged: (v) async {
              await controller.repo.setBoolSetting(SettingsKeys.keepImages, v);
              setState(() => _keepImages = v);
            },
          ),
        ),
        _Entry('lagring, utrymme, plats i telefonen, frigöra, rensa',
            nav(AppIcons.backup, 'Lagring', 'Hur mycket plats appen tar och hur du frigör plats', () => const StoragePage())),
      ]),
      _Group(AppIcons.info, 'Hjälp', 'Användarguide, rundtur, nyheter, kontakt', [
        _Entry(
          'användarguide, hjälp, manual, hur gör jag, PDF',
          ListTile(
            leading: const Icon(AppIcons.text),
            title: const Text('Användarguide'),
            subtitle: const Text('Hela guiden, med innehåll du kan trycka på'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GuideReaderPage())),
          ),
        ),
        _Entry(
          'rundtur, genomgång, introduktion, kom igång',
          ListTile(
            leading: const Icon(AppIcons.info),
            title: const Text('Visa rundtur'),
            subtitle: const Text('En kort genomgång av appens delar'),
            onTap: () {
              final controller = AppScope.read(context);
              Navigator.of(context).pop();
              controller.tourRequests.value++;
            },
          ),
        ),
        _Entry(
          'nyheter, ändringar i varje version',
          ListTile(
            leading: const Icon(AppIcons.news),
            title: const Text('Nyheter'),
            subtitle: const Text('Vad som är nytt i varje version'),
            trailing: _notesNew ? Icon(Icons.circle, size: 10, color: AppTheme.pumpkin) : const Icon(AppIcons.chevronRight),
            onTap: () async {
              await markNotesSeen(controller.repo);
              if (mounted) setState(() => _notesNew = false);
              if (!context.mounted) return;
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WhatsNewPage()));
            },
          ),
        ),
        _Entry(
          'kontakt, support, e-post, felanmälan',
          ListTile(
            leading: const Icon(AppIcons.mail),
            title: const Text('Kontakt'),
            subtitle: const Text('Quee.apps@gmail.com'),
            onTap: () => launchUrl(Uri(scheme: 'mailto', path: 'Quee.apps@gmail.com', queryParameters: {'subject': 'Quee'})),
          ),
        ),
      ]),
      _Group(AppIcons.settings, 'Appen', kSelfUpdate ? 'Aktivering, uppdateringar, språk, om appen' : 'Aktivering, språk, om appen', [
        _Entry(
          'aktivering, aktiveringskod, licens, betala för appen',
          ListTile(
            leading: const Icon(AppIcons.lock),
            title: const Text('Aktivering'),
            subtitle: Text(_license == null ? '' : licenseStatusText(_license!)),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ActivationPage()));
              _load();
            },
          ),
        ),
        if (kSelfUpdate) ...[
          _Entry(
            'automatisk uppdatering, ny version',
            SwitchListTile(
              secondary: const Icon(AppIcons.download),
              title: const Text('Sök efter uppdateringar'),
              subtitle: const Text(
                  'Frågar en gång om dagen om det finns en ny version. Inget annat skickas. Appen uppdateras bara när du trycker på Uppdatera.'),
              value: _updateCheck,
              onChanged: (v) async {
                await controller.repo.setBoolSetting(SettingsKeys.updateCheck, v);
                if (mounted) setState(() => _updateCheck = v);
              },
            ),
          ),
          _Entry(
            'sök efter uppdatering nu',
            Column(children: [ListTile(
              leading: const Icon(AppIcons.refresh),
              title: const Text('Sök efter uppdatering nu'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                final r = await controller.checkForUpdate(force: true);
                messenger.showSnackBar(SnackBar(
                    content: Text(r == null
                        ? 'Det gick inte att söka just nu. Kontrollera nätverket.'
                        : r
                            ? 'En ny version finns.'
                            : 'Du har den senaste versionen.')));
              },
            ),
            const UpdateCard(plain: true),
            ]),
          ),
        ],
        const _Entry(
          'språk, svenska',
          ListTile(leading: Icon(AppIcons.language), title: Text('Språk'), subtitle: Text('Svenska')),
        ),
        const _Entry(
          'om appen, versionsnummer',
          AboutListTile(
            icon: Icon(AppIcons.info),
            applicationName: 'Quee',
            applicationVersion: kVersion,
            aboutBoxChildren: [
              Text('Lokal bokföringsassistent för småföretag i Sverige. '
                  'Beräkningarna är ett stöd och ersätter inte en fullständig bokföring eller momsdeklaration.'),
              SizedBox(height: 8),
              Text('Kontakt: Quee.apps@gmail.com'),
            ],
            child: Text('Om appen'),
          ),
        ),
      ]),
    ];

    // A long word also matches without its ending: "skatten" finds "skatt".
    final words = [for (final w in query.split(RegExp(r'\s+'))) if (w.length > 5) w.substring(0, w.length - 2) else if (w.isNotEmpty) w];
    final found = <({String group, List<String> phrases, Widget child})>[
      if (_searching && words.isNotEmpty)
        for (final g in groups)
          for (final e in g.entries)
            if (words.every('${g.title}, ${e.keywords}'.toLowerCase().contains))
              (
                group: g.title,
                phrases: [for (final k in e.keywords.split(', ')) if (words.any(k.toLowerCase().contains)) k],
                child: e.child,
              ),
    ];
    final hits = [...found.where((h) => h.phrases.isNotEmpty), ...found.where((h) => h.phrases.isEmpty)];

    const verksamheten = ['Försäljning', 'Utgifter och skanning', 'Påminnelser'];
    const trygghet = ['Säkerhet', 'Data'];
    const ovrigt = ['Hjälp', 'Appen'];
    List<_Group> pick(List<String> titles) => [for (final g in groups) if (titles.contains(g.title)) g];

    Widget section(String title, List<_Group> gs) => gs.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(title, style: t.titleMedium),
              ),
              // One card per section, its groups split by hairlines.
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (final (i, g) in gs.indexed) ...[
                    if (i > 0) Divider(height: 1, color: AppTheme.hairline),
                    _HomeRow(g,
                        open: g.title == _openGroup,
                        onTap: () => setState(() => _openGroup = g.title == _openGroup ? null : g.title)),
                    if (g.title == _openGroup) ...[
                      Divider(height: 1, color: AppTheme.hairline),
                      for (final e in g.entries) e.child,
                    ],
                  ],
                ]),
              ),
            ]),
          );

    final home = <Widget>[
      // The company and the activation at a glance; unfolds the company entries.
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppTheme.seed, Color.lerp(AppTheme.seed, Colors.black, 0.28)!]),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _openGroup = _openGroup == 'Företag' ? null : 'Företag'),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
                    child: const Icon(AppIcons.store, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_profile.name.isEmpty ? 'Företagsnamn saknas' : _profile.name,
                          style: t.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                      Text(
                        [
                          if (_form != null) _form!.label,
                          if (_profile.orgNumber.isNotEmpty) 'Org.nr ${_profile.orgNumber}',
                        ].join(' · ').ifEmpty('Tryck för att fylla i'),
                        style: t.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.88)),
                      ),
                      if (_profile.addressLine.isNotEmpty)
                        Text(_profile.addressLine, style: t.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.88))),
                    ]),
                  ),
                  Icon(_openGroup == 'Företag' ? AppIcons.collapse : AppIcons.expand, color: Colors.white),
                ]),
                if (_license != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                    child: Text(licenseStatusText(_license!), style: t.bodySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
      if (_openGroup == 'Företag')
        Card(
          margin: const EdgeInsets.only(top: 8),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [for (final g in pick(['Företag'])) for (final e in g.entries) e.child]),
        ),
      section('Verksamheten', pick(verksamheten)),
      // Its rows are shown at once: they were hidden inside the company card.
      SectionTitle('Redovisning'),
      Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [for (final g in pick(['Redovisning'])) for (final e in g.entries) e.child]),
      ),
      section('Trygghet', pick(trygghet)),
      section('Övrigt', pick(ovrigt)),
    ];

    void closeSearch() => setState(() {
          _searching = false;
          _search.clear();
        });

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeSearch();
      },
      child: Scaffold(
        appBar: AppBar(
                title: const Text('Inställningar'),
                actions: [
                  IconButton(
                      tooltip: 'Sök i inställningar',
                      icon: const Icon(AppIcons.search),
                      onPressed: () => setState(() => _searching = true)),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: controller.themeMode,
                    builder: (context, mode, _) => PopupMenuButton<ThemeMode>(
                      tooltip: 'Utseende',
                      icon: Icon(mode == ThemeMode.dark || (mode == ThemeMode.system && AppTheme.dark)
                          ? Icons.dark_mode_outlined
                          : Icons.light_mode_outlined),
                      initialValue: mode,
                      onSelected: controller.setThemeMode,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AppTheme.hairline)),
                      color: AppTheme.surface,
                      position: PopupMenuPosition.under,
                      constraints: const BoxConstraints(minWidth: 60, maxWidth: 60),
                      itemBuilder: (_) => [
                        for (final (value, label, icon, bg, fg) in [
                          (ThemeMode.system, 'Följ telefonen', Icons.brightness_auto, AppTheme.tint, AppTheme.seed),
                          (ThemeMode.light, 'Ljust', Icons.light_mode, const Color(0xFFFFE6A8), AppTheme.switchSun),
                          (ThemeMode.dark, 'Mörkt', Icons.dark_mode, const Color(0xFF26364F), AppTheme.switchMoon),
                        ])
                          PopupMenuItem(
                            value: value,
                            padding: EdgeInsets.zero,
                            child: Center(
                              child: Tooltip(
                                message: label,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(color: bg, shape: BoxShape.circle, border: value == mode ? Border.all(color: AppTheme.seed, width: 2.5) : null),
                                  child: Icon(icon, size: 21, color: fg),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Stack(children: [
                ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: home),
                if (_searching) ...[
                  Positioned.fill(child: GestureDetector(onTap: closeSearch, child: const ColoredBox(color: Colors.black45))),
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 12,
                    bottom: 24,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(22),
                        clipBehavior: Clip.antiAlias,
                        elevation: 8,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
                            child: Row(children: [
                              Expanded(
                                child: TextField(
                                  controller: _search,
                                  autofocus: true,
                                  onChanged: (_) => setState(() {}),
                                  textInputAction: TextInputAction.search,
                                  decoration: const InputDecoration(hintText: 'Vad vill du ändra?', prefixIcon: Icon(AppIcons.search), isDense: true),
                                ),
                              ),
                              IconButton(tooltip: 'Stäng sökningen', icon: const Icon(AppIcons.close), onPressed: closeSearch),
                            ]),
                          ),
                          Flexible(
                            child: ListView(
                              shrinkWrap: true,
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                              children: [
                                if (words.isEmpty)
                                  Text('Skriv med egna ord, till exempel skatt, moms, lösenord eller backup.', style: t.bodySmall)
                                else if (hits.isEmpty)
                                  Text('Inget hittades. Prova ett annat ord, till exempel skatt eller backup.', style: t.bodySmall)
                                else
                                  for (final h in hits) ...[
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                                      child: Text([h.group, if (h.phrases.isNotEmpty) h.phrases.join(', ')].join(' · '),
                                          style: t.bodySmall?.copyWith(color: AppTheme.muted)),
                                    ),
                                    Card(margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, child: h.child),
                                  ],
                              ],
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ],
              ]),
      ),
    );
  }
}

/// A row on the settings home: a tinted icon, the name, what is set now, and an arrow.
class _HomeRow extends StatelessWidget {
  final _Group group;
  final bool open;
  final VoidCallback onTap;
  const _HomeRow(this.group, {required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: open ? AppTheme.seed.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          IconTile(group.icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(group.title, style: t.titleSmall),
              Text(group.summary, style: t.bodySmall),
            ]),
          ),
          Icon(open ? AppIcons.collapse : AppIcons.expand, color: AppTheme.muted, size: 20),
        ]),
      ),
    );
  }
}

class _Group {
  final IconData icon;
  final String title;
  final String summary;
  final List<_Entry> entries;
  const _Group(this.icon, this.title, this.summary, this.entries);
}

class _Entry {
  /// What can be set here, comma separated phrases. Searched, and the matching
  /// ones are shown above a search result.
  final String keywords;
  final Widget child;
  const _Entry(this.keywords, this.child);
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class CompanyPage extends StatefulWidget {
  const CompanyPage({super.key});

  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage> {
  final _name = TextEditingController();
  final _org = TextEditingController();
  final _address = TextEditingController();
  final _postCode = TextEditingController();
  final _city = TextEditingController();
  final _email = TextEditingController();
  final _newName = TextEditingController();
  bool _loaded = false;
  CompanyForm? _form;
  TaxMode _taxMode = TaxMode.percent;
  final _taxPercent = TextEditingController();
  final _taxAmount = TextEditingController();
  int _fiscalMonth = 1;
  int _savedFiscalMonth = 1;
  List<String> _ownNames = const [];

  /// A customer's code fixes the company name and org number.
  bool _locked = false;
  bool _till = true;

  static const _months = [
    'Januari', 'Februari', 'Mars', 'April', 'Maj', 'Juni', 'Juli', 'Augusti', 'September', 'Oktober', 'November',
    'December',
  ];

  String _fiscalLabel(int start) => '${_months[start - 1]} – ${_months[(start + 10) % 12]}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final p = await repo.profile();
    final form = await repo.companyForm();
    final month = await repo.fiscalStartMonth();
    final names = await repo.ownNames();
    final license = await repo.licenseState();
    final tax = await repo.taxEstimate();
    final noTill = await repo.boolSetting(SettingsKeys.noTill);
    if (!mounted) return;
    setState(() {
      _till = !noTill;
      _taxMode = tax.mode;
      _taxPercent.text = '${tax.percentTenths ~/ 10}${tax.percentTenths % 10 == 0 ? '' : ',${tax.percentTenths % 10}'}';
      _taxAmount.text = tax.yearlyAmount.isZero ? '' : tax.yearlyAmount.toInput();
      // Locked while the activation or trial applies; after a change the fields
      // are open again so the owner can put the company back.
      _locked = license.status == LicenseStatus.active && (license.license?.locksCompany ?? false);
      _name.text = p.name;
      _org.text = p.orgNumber;
      _address.text = p.address;
      _postCode.text = p.postCode;
      _city.text = p.city;
      _email.text = p.email;
      // An address typed as one line before: split off the post code and city.
      if (p.postCode.isEmpty && p.city.isEmpty) {
        final m = RegExp(r'[\s,]*(\d{3})\s?(\d{2})\s+([^\d,;]+?)\s*$').firstMatch(p.address);
        if (m != null) {
          _postCode.text = '${m.group(1)} ${m.group(2)}';
          _city.text = m.group(3)!;
          _address.text = p.address.substring(0, m.start).trim();
        }
      }
      _form = form;
      _fiscalMonth = month;
      _savedFiscalMonth = month;
      _ownNames = names;
    });
  }

  Future<void> _addName() async {
    final repo = AppScope.read(context).repo;
    await repo.addOwnName(_newName.text);
    final names = await repo.ownNames();
    if (!mounted) return;
    setState(() {
      _newName.clear();
      _ownNames = names;
    });
  }

  Future<void> _removeName(String name) async {
    final repo = AppScope.read(context).repo;
    await repo.removeOwnName(name);
    final names = await repo.ownNames();
    if (mounted) setState(() => _ownNames = names);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Företag')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _formCard(context, 'Företag och adress', [
            TextField(controller: _name, enabled: !_locked, decoration: const InputDecoration(labelText: 'Företagsnamn')),
            const SizedBox(height: 12),
            TextField(
                controller: _org,
                enabled: !_locked,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Organisationsnummer (10 siffror)')),
            const SizedBox(height: 12),
            TextField(
                controller: _address,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Gatuadress', hintText: 'Storgatan 1')),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 120,
                child: TextField(
                    controller: _postCode,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Postnummer', hintText: '123 45')),
              ),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: _city, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Postort'))),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-post (frivilligt)', hintText: 'namn@foretag.se'),
            ),
            ]),
            const SizedBox(height: 10),
            _formCard(context, 'Verksamhet', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Jag har kassaregister'),
              subtitle: Text(_till ? 'Appen väntar en Z-rapport för varje öppen dag.' : 'Inga Z-rapporter väntas.'),
              value: _till,
              onChanged: (v) => setState(() => _till = v),
            ),
            const SizedBox(height: 16),
            const Text('Företagsform'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final f in CompanyForm.values)
                  ChoiceChip(label: Text(f.label), selected: _form == f, onSelected: (_) => setState(() => _form = f)),
              ],
            ),
            if (_form == CompanyForm.aktiebolag) ...[
              const SizedBox(height: 8),
              Text('Under Resultat visas 20,6 % bolagsskatt som en uppskattning att lägga undan.',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            if (_form == CompanyForm.enskildFirma) ...[
              const SizedBox(height: 16),
              const Text('Uppskattad skatt'),
              const SizedBox(height: 4),
              Text('Visas som "Att lägga undan" under Resultat på Månad och År. Det är din egen uppskattning, ingen skatteberäkning.',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              SegmentedButton<TaxMode>(
                segments: const [
                  ButtonSegment(value: TaxMode.percent, label: Text('Procent')),
                  ButtonSegment(value: TaxMode.amount, label: Text('Belopp per år')),
                ],
                selected: {_taxMode},
                onSelectionChanged: (s) => setState(() => _taxMode = s.first),
              ),
              const SizedBox(height: 8),
              if (_taxMode == TaxMode.percent)
                TextField(
                  controller: _taxPercent,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Procent av resultatet', suffixText: '%', hintText: 't.ex. 30'),
                )
              else
                TextField(
                  controller: _taxAmount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Preliminär skatt per år', suffixText: 'kr', hintText: 't.ex. 36000'),
                ),
            ],
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _fiscalMonth,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Räkenskapsår'),
              items: [
                for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(_fiscalLabel(m))),
              ],
              onChanged: (v) => setState(() => _fiscalMonth = v ?? 1),
            ),
            if (_fiscalMonth != _savedFiscalMonth)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Årsrapporter kommer att grupperas annorlunda. Sparade dokument ändras inte.',
                    style: TextStyle(color: AppTheme.warning)),
              ),
            ]),
            const SizedBox(height: 10),
            _formCard(context, 'Mina företagsnamn', [
            Text('Andra namn som ditt företag har på dokumenten. De blir aldrig leverantör.',
                style: Theme.of(context).textTheme.bodySmall),
            if (_ownNames.isNotEmpty) const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final n in _ownNames) InputChip(label: Text(n), onDeleted: () => _removeName(n)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newName,
                    decoration: const InputDecoration(labelText: 'Lägg till namn', isDense: true),
                  ),
                ),
                IconButton(tooltip: 'Lägg till namn', icon: const Icon(AppIcons.add), onPressed: _addName),
              ],
            ),
            ]),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () async {
                final controller = AppScope.read(context);
                await controller.repo.saveProfile(
                    BusinessProfile(name: _name.text, orgNumber: _org.text, address: _address.text, postCode: _postCode.text, city: _city.text, email: _email.text));
                unawaited(ActivationService(controller.repo, ActivationCloud(SecureLockStore())).syncAddress());
                unawaited(controller.autoBackup?.syncRecovery().catchError((_) {}) ?? Future<void>.value());
                if (_form != null) await controller.repo.setCompanyForm(_form!);
                await controller.repo.setBoolSetting(SettingsKeys.noTill, !_till);
                final pct = double.tryParse(_taxPercent.text.trim().replaceAll(',', '.'));
                await controller.repo.setTaxEstimate(
                    _taxMode,
                    pct == null ? 300 : (pct * 10).round().clamp(0, 1000).toInt(),
                    Money.parse(_taxAmount.text) ?? Money.zero);
                await controller.repo.setFiscalStartMonth(_fiscalMonth);
                controller.dataChanged();
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Spara'),
            ),
          ],
        ),
      );
}

Widget _formCard(BuildContext context, String title, List<Widget> children) => Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  List<CategoryDraft>? _drafts;
  List<VatRate> _rates = const [];
  bool _dirty = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drafts == null) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final cats = await repo.categories();
    final rates = await repo.vatRates();
    if (!mounted) return;
    setState(() {
      _drafts = cats.map(CategoryDraft.from).toList();
      _rates = rates;
    });
  }

  Future<void> _save() async {
    final controller = AppScope.read(context);
    final drafts = _drafts!;
    await controller.repo.saveCategories([for (var i = 0; i < drafts.length; i++) drafts[i].toCategory(i)]);
    controller.dataChanged();
    if (!mounted) return;
    setState(() => _dirty = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kategorierna har sparats.')));
  }

  @override
  Widget build(BuildContext context) {
    final drafts = _drafts;
    final missingVat = drafts?.any((d) => d.vat == null) ?? false;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showBlurDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Osparade ändringar'),
            content: const Text('Vill du lämna utan att spara?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stanna')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lämna')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Försäljningskategorier')),
        body: drafts == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Kategorierna styr kolumnerna i månadsrapporten. Ändringar påverkar inte redan sparade dagar.'),
                  const SizedBox(height: 12),
                  const VatGuidanceCard(),
                  const SizedBox(height: 8),
                  CategoryListEditor(
                    drafts: drafts,
                    rates: _rates,
                    onChanged: () => setState(() => _dirty = true),
                    onAddRate: (r) async {
                      await AppScope.read(context).repo.addVatRate(r);
                      setState(() => _rates = {..._rates, r}.toList()..sort());
                    },
                  ),
                  const SizedBox(height: 20),
                  if (missingVat) const Text('Välj momssats för alla kategorier innan du sparar.'),
                  FilledButton(
                    onPressed: _dirty && !missingVat ? _save : null,
                    child: const Text('Spara'),
                  ),
                ],
              ),
      ),
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Integritet')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FormCard('Dina uppgifter stannar i telefonen.', const [
            Text('• Fakturor, försäljning och bokföringsuppgifter sparas bara i appens lokala databas.\n'
                '• Texten i dokumenten läses av direkt i telefonen. Inga bilder eller uppgifter skickas till någon server.\n'
                '• Appen innehåller ingen reklam, ingen statistikinsamling och inga spårningsverktyg.\n'
                '• Säkerhetskopior skapas bara när du själv väljer det, och du väljer var filen sparas. Kopplar du Google Drive sparas den krypterade kopian på din egen Drive. Slår du på återställning sparar Quee din återställningskod, e-post och företagets uppgifter.'),
          ]),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppTheme.tint, borderRadius: BorderRadius.circular(14)),
            child: const Text('Undantag som du själv väljer: "Förbättrad analys online" är avstängd tills du aktiverar den och klistrar in en egen API-nyckel. '
                'Även då frågar appen varje gång innan en bild skickas till Google, och bara den bilden skickas.'),
          ),
        ]),
      );
}
