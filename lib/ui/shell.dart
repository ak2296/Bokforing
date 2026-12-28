import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'dashboard_todo.dart';
import 'bank_match_page.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../app/app_controller.dart';
import '../app/settings_keys.dart';
import '../domain/dates.dart';
import '../domain/license.dart';
import '../domain/models.dart';
import 'app_icons.dart';
import 'dashboard_page.dart';
import 'expenses_page.dart';
import 'reports/reports_page.dart';
import 'sales_page.dart';
import 'scan/scan_flow.dart';
import 'scan_tab.dart';
import 'settings/activation_page.dart';
import 'settings/backup_page.dart';
import 'settings/whats_new_page.dart';
import 'settings/settings_page.dart';
import 'theme.dart';
import 'tour.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';
import 'widgets/blur_overlay.dart';
import '../app/activation_service.dart';
import '../app/pin_lock.dart';
import '../data/activation_cloud.dart';
import 'owner_message.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// The tab chosen in the bar: 0 Översikt, 1 Försäljning, 2 Skanna,
  /// 3 Utgifter, 4 Rapporter.
  int _index = 0;
  StreamSubscription<List<SharedMediaFile>>? _shares;
  StreamSubscription<Uri?>? _widgetTaps;
  AppLifecycleListener? _resumed;
  DateTime _messagesAsked = DateTime.now();
  bool _showingMessages = false;

  /// Swiping moves between these four; Skanna is only opened from the bar.
  static const _swipeTabs = [0, 1, 3, 4];
  static const _scanTab = 2;
  final _pages = PageController();
  final _tabKeys = List.generate(5, (_) => GlobalKey());
  final _gearKey = GlobalKey();

  /// A tap on a tab makes a soft flash on the page, above the cards and under the bar.
  final _flash = ValueNotifier<_FlashEvent?>(null);
  AppController? _app;

  static const _titles = ['Översikt', 'Försäljning', 'Skanna dokument', 'Utgifter', 'Rapporter'];

  void _go(int i) {
    if (i == _scanTab) {
      setState(() => _index = i);
      return;
    }
    final page = _swipeTabs.indexOf(i);
    final fromScan = _index == _scanTab;
    setState(() => _index = i);
    if (!_pages.hasClients) return;
    final current = (_pages.page ?? 0).round();
    if (fromScan || (current - page).abs() > 1) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    }
  }

  @override
  void initState() {
    super.initState();
    // A PDF or image shared from another app, e.g. an e-mail attachment:
    // while the app is open, and the one that started the app.
    _shares = ReceiveSharingIntent.instance.getMediaStream().listen(_open);
    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      _open(files);
      ReceiveSharingIntent.instance.reset();
    });
    // A tap on a home screen widget, the same two ways.
    if (Platform.isAndroid) {
      _widgetTaps = HomeWidget.widgetClicked.listen(_openWidget);
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_openWidget);
    }
    // The first start after the setup shows the walkthrough once.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final app = AppScope.read(context);
      // A look for a new version never blocks anything and fails quietly.
      unawaited(app.checkForUpdate());
      final repo = app.repo;
      if (await repo.boolSetting(SettingsKeys.tourPending) && mounted) {
        await repo.setBoolSetting(SettingsKeys.tourPending, false);
        // A new install has nothing "new" to tell.
        await markNotesSeen(repo);
        _startTour();
      } else if (mounted) {
        // After an update: what is new, once.
        await showWhatsNewIfNew(context, repo);
        // A code that could not be sent earlier, and the offer to existing users.
        unawaited(app.autoBackup?.syncRecovery().catchError((_) {}) ?? Future<void>.value());
        if (mounted) await offerRecoveryOnce(context);
        await _ownerMessages();
      }
    });
    // Android can keep the app open for days: ask again on return, at most hourly.
    _resumed = AppLifecycleListener(onResume: () {
      // Not at once after a start: the start asks itself, after its own dialogs.
      if (DateTime.now().difference(_messagesAsked) >= const Duration(hours: 1)) _ownerMessages();
    });
  }

  Future<void> _ownerMessages() async {
    if (!mounted || _showingMessages) return;
    _showingMessages = true;
    _messagesAsked = DateTime.now();
    try {
      await showOwnerMessages(context, ActivationService(AppScope.read(context).repo, ActivationCloud(SecureLockStore())));
    } catch (_) {
      // Never stops the app; asked again later.
    } finally {
      _showingMessages = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = AppScope.read(context);
    if (!identical(c, _app)) {
      _app?.tourRequests.removeListener(_onTourRequest);
      _app?.tabRequests.removeListener(_onTabRequest);
      _app = c
        ..tourRequests.addListener(_onTourRequest)
        ..tabRequests.addListener(_onTabRequest);
    }
  }

  void _onTabRequest() {
    final i = _app?.tabRequests.value;
    if (i == null) return;
    _app!.tabRequests.value = null;
    if (mounted && i >= 0 && i < 5) _go(i);
  }

  void _onTourRequest() => Future.delayed(const Duration(milliseconds: 450), _startTour);

  void _startTour() {
    if (!mounted) return;
    AppTour.start(context, [
      TourStep(_tabKeys[0], 'Översikt', 'Månadens siffror, kommande betalningar och sådant som behöver din uppmärksamhet samlas här.'),
      TourStep(_tabKeys[2], 'Börja här: Skanna',
          'Tryck Skanna och fotografera en faktura, ett kvitto, en Z-rapport eller ett lönebesked. Appen läser av det och du kontrollerar uppgifterna. Inget sparas förrän du godkänner.'),
      TourStep(_tabKeys[1], 'Försäljning', 'All din försäljning, dag för dag.'),
      TourStep(_tabKeys[3], 'Utgifter', 'Fakturor och kvitton, och vad som återstår att betala.'),
      TourStep(_tabKeys[4], 'Rapporter',
          'Kontroll, Period, Bokslut, SKV och Redovisning. Här ser du vad som behöver ses över, momsen och arbetsgivardeklarationen, och skickar underlaget till din redovisare.'),
      TourStep(_gearKey, 'Inställningar',
          'Slå på automatisk säkerhetskopia och PIN-kod här. Rundturen kan visas igen under Mer.'),
    ]);
  }

  @override
  void dispose() {
    _flash.dispose();
    _app?.tourRequests.removeListener(_onTourRequest);
    _resumed?.dispose();
    _shares?.cancel();
    _widgetTaps?.cancel();
    _pages.dispose();
    super.dispose();
  }

  /// quee://scan opens the camera, `quee://todo/key` the page of that "Att göra" line.
  Future<void> _openWidget(Uri? uri) async {
    if (uri == null || uri.scheme != 'quee' || !mounted) return;
    if (uri.host == 'scan') return startScan(context);
    if (uri.host != 'todo' || uri.pathSegments.isEmpty) return;
    if (!await openTodo(context, uri.pathSegments.first) && mounted) _go(0);
  }

  void _open(List<SharedMediaFile> files) {
    if (files.isEmpty || !mounted) return;
    final f = files.first;
    // A bank file goes to the bank check; everything else is scanned.
    if (RegExp(r'\.(csv|txt|xml)$', caseSensitive: false).hasMatch(f.path) || RegExp(r'csv|/xml|ms-excel').hasMatch(f.mimeType ?? '')) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => BankMatchPage(invoices: false, sharedPath: f.path)));
      return;
    }
    readSharedFile(context, f.path, pdf: (f.mimeType ?? '').contains('pdf') || f.path.toLowerCase().endsWith('.pdf'));
  }

  @override
  Widget build(BuildContext context) {
    const swipePages = [
      DashboardPage(),
      SalesPage(),
      ExpensesPage(),
      ReportsPage(),
    ];
    // A tablet has a rail on the left instead of the bar at the bottom.
    final tablet = isTablet(context);
    final content = SafeArea(
      bottom: false,
      child: Stack(children: [
        IndexedStack(
          index: _index == _scanTab ? 1 : 0,
          children: [
            PageView(
              controller: _pages,
              physics: tablet ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (p) {
                if (_index != _scanTab) setState(() => _index = _swipeTabs[p]);
              },
              children: [for (final p in swipePages) _KeepAlive(child: p)],
            ),
            const ScanTab(),
          ],
        ),
        Positioned.fill(child: IgnorePointer(child: _FlashLayer(events: _flash))),
      ]),
    );
    // The phone's back button goes to Översikt first; only from there it leaves the app.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
      extendBody: !tablet,
      appBar: AppBar(
        toolbarHeight: 64,
        title: _index == 0 ? const _CompanyTitle() : Text(_titles[_index]),
        actions: [
          // The backup status, left of the gear on the overview only.
          if (_index == 0) ...const [_ActivationAction(), _BackupAction()],
          IconButton(
            key: _gearKey,
            tooltip: 'Inställningar',
            icon: const Icon(AppIcons.settings),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: tablet
          ? Row(children: [
              _Rail(
                index: _index,
                onTap: _go,
                keys: _tabKeys,
                onFlash: (at, color) => _flash.value = _FlashEvent(at, color),
              ),
              Expanded(child: content),
            ])
          : content,
      bottomNavigationBar: tablet ? null : DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppTheme.background.withValues(alpha: 0), AppTheme.background.withValues(alpha: 0.92)],
          ),
        ),
        child: _BottomBar(
          index: _index,
          onTap: _go,
          keys: _tabKeys,
          onFlash: (at, color) => _flash.value = _FlashEvent(at, color),
        ),
      ),
    ),
    );
  }
}

/// The tablet's navigation: a rail on the left. Skanna is the pumpkin button on top,
/// then the four pages. Same tabs, keys and flash as the bar on a phone.
class _Rail extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<GlobalKey> keys;
  final void Function(Offset at, Color color) onFlash;
  const _Rail({required this.index, required this.onTap, required this.keys, required this.onFlash});

  @override
  Widget build(BuildContext context) {
    Widget item(int i) {
      final scan = i == 2;
      final selected = i == index;
      final label = _BottomBar._items[i].$1;
      final color = scan ? AppTheme.pumpkinText : (selected ? AppTheme.seed : AppTheme.muted);
      final light = scan ? const Color(0xFF2FD08F) : AppTheme.pumpkin;
      return KeyedSubtree(
        key: keys[i],
        child: InkResponse(
          onTap: () => onTap(i),
          onTapDown: (d) => onFlash(d.globalPosition, light),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          child: Semantics(
            selected: selected,
            button: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 56,
                  height: scan ? 56 : 32,
                  decoration: BoxDecoration(
                    color: scan ? AppTheme.pumpkin : (selected ? AppTheme.tint : Colors.transparent),
                    borderRadius: BorderRadius.circular(scan ? 18 : 16),
                    border: scan && selected ? Border.all(color: AppTheme.pumpkinText, width: 3) : null,
                  ),
                  child: Icon(_BottomBar._items[i].$2, size: scan ? 24 : 22, color: scan ? Colors.white : color),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(fontSize: 11, fontWeight: selected || scan ? FontWeight.w600 : FontWeight.w500, color: color),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      right: false,
      child: SizedBox(
        width: 96,
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            const SizedBox(height: 12),
            item(2),
            const SizedBox(height: 14),
            for (final i in const [0, 1, 3, 4]) ...[item(i), const SizedBox(height: 2)],
          ]),
        ),
      ),
    );
  }
}

/// Keeps a page and its state (chosen month, scroll) while it is swiped away.
class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _CompanyTitle extends StatelessWidget {
  const _CompanyTitle();

  @override
  Widget build(BuildContext context) => Reloading<BusinessProfile>(
        loader: (c) => c.repo.profile(),
        builder: (context, p) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(p.name.isEmpty ? 'Översikt' : p.name.toUpperCase()),
            Text(YearMonth.now().title, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}

/// Bottom navigation: a floating pill, the same in both themes (white in the
/// light theme, dark in the dark theme). The chosen tab is lit by a spotlight
/// from a short glowing stretch of the pill's top edge; its light is as wide as the lamp.
class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final List<GlobalKey> keys;
  final void Function(Offset at, Color color) onFlash;
  const _BottomBar({required this.index, required this.onTap, required this.keys, required this.onFlash});

  static const _items = [
    ('Översikt', AppIcons.dashboard),
    ('Försäljning', AppIcons.register),
    ('Skanna', AppIcons.scan),
    ('Utgifter', AppIcons.expenses),
    ('Rapporter', AppIcons.report),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.dark;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF0B100E) : AppTheme.surface,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: AppTheme.hairline),
            boxShadow: dark ? null : const [BoxShadow(color: Color(0x1A000000), blurRadius: 16, offset: Offset(0, 4))],
          ),
          clipBehavior: Clip.antiAlias,
          // The tap splash is painted on the nearest Material. Without one here that is the
          // page's, behind the cards, so the splash was hidden. This one sits on the pill.
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                for (var i = 0; i < _items.length; i++)
                  Expanded(
                    child: KeyedSubtree(
                      key: keys[i],
                      child: _Tab(
                        label: _items[i].$1,
                        icon: _items[i].$2,
                        selected: i == index,
                        scan: i == 2,
                        dark: dark,
                        onTap: () => onTap(i),
                      onFlash: onFlash,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;

  /// Skanna: green when idle, pumpkin text under a green light when chosen.
  final bool scan;
  final bool dark;
  final VoidCallback onTap;
  final void Function(Offset at, Color color) onFlash;
  const _Tab(
      {required this.label,
      required this.icon,
      required this.selected,
      required this.scan,
      required this.dark,
      required this.onTap,
      required this.onFlash});

  @override
  Widget build(BuildContext context) {
    final idle = scan ? AppTheme.seed : AppTheme.muted;
    final color = selected ? AppTheme.pumpkin : idle;
    final light = scan ? const Color(0xFF2FD08F) : AppTheme.pumpkin;
    return InkResponse(
      onTap: onTap,
      onTapDown: (d) => onFlash(d.globalPosition, light),
      // The feedback is the flash on the page; no splash on the pill or behind the cards.
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      child: Semantics(
        selected: selected,
        button: true,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: selected ? 1 : 0,
                child: CustomPaint(painter: _ConePainter(light, dark)),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: color),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: selected || scan ? FontWeight.w500 : FontWeight.w400,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The lamp is a short glowing stretch of the pill's top edge. The light it
/// casts is exactly as wide as the lamp where it starts, widens only a little
/// (enough to light the label) and fades out quickly.
class _ConePainter extends CustomPainter {
  static const lampWidth = 34.0;
  final Color color;
  final bool dark;
  _ConePainter(this.color, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const top = lampWidth / 2;
    final bottom = top + 13;
    final reach = size.height * 0.72;
    final path = Path()
      ..moveTo(cx - top, 0)
      ..lineTo(cx + top, 0)
      ..lineTo(cx + bottom, reach)
      ..lineTo(cx - bottom, reach)
      ..close();
    final cone = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: dark ? 0.6 : 0.42),
          color.withValues(alpha: dark ? 0.18 : 0.12),
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(Rect.fromLTWH(0, 0, size.width, reach))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    canvas.drawPath(path, cone);
    final lamp = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - top, 0, lampWidth, 2.5), const Radius.circular(2));
    canvas.drawRRect(
        lamp, Paint()..color = color.withValues(alpha: 0.9)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawRRect(lamp, Paint()..color = Color.lerp(color, Colors.white, 0.35)!);
  }

  @override
  bool shouldRepaint(_ConePainter old) => old.color != color || old.dark != dark;
}

class _FlashEvent {
  final Offset global;
  final Color color;
  const _FlashEvent(this.global, this.color);
}

/// A soft round flash that opens where a tab was tapped and fades out. It is
/// drawn over the page, so it shows on top of cards, and under the bar.
class _FlashLayer extends StatefulWidget {
  final ValueNotifier<_FlashEvent?> events;
  const _FlashLayer({required this.events});

  @override
  State<_FlashLayer> createState() => _FlashLayerState();
}

class _FlashLayerState extends State<_FlashLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  Offset? _at;
  Color _color = Colors.transparent;

  @override
  void initState() {
    super.initState();
    widget.events.addListener(_start);
  }

  void _start() {
    final e = widget.events.value;
    final box = context.findRenderObject();
    if (e == null || box is! RenderBox || !box.attached) return;
    _at = box.globalToLocal(e.global);
    _color = e.color;
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    widget.events.removeListener(_start);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _anim,
        builder: (context, _) => CustomPaint(painter: _FlashPainter(_at, _color, _anim.value)),
      );
}

class _FlashPainter extends CustomPainter {
  final Offset? at;
  final Color color;
  final double t;
  const _FlashPainter(this.at, this.color, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = at;
    if (c == null || t <= 0 || t >= 1) return;
    final r = 30 + 90 * Curves.easeOut.transform(t);
    final a = (1 - t) * 0.34;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: a), color.withValues(alpha: a * 0.6), color.withValues(alpha: 0)],
          stops: const [0, 0.6, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(_FlashPainter old) => old.at != at || old.color != color || old.t != t;
}

/// The backup as an icon left of the settings icon: green when the automatic
/// backup is on, red when it is off. A tap opens a small dialog with what the
/// backup card used to show.
class _BackupAction extends StatefulWidget {
  const _BackupAction();

  @override
  State<_BackupAction> createState() => _BackupActionState();
}

class _BackupActionState extends State<_BackupAction> {
  bool? _on;
  bool _cloud = false;
  DateTime? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Loaded again after a data change and when the overview is shown again.
    AppScope.of(context);
    ModalRoute.of(context);
    _load();
  }

  Future<void> _load() async {
    final c = AppScope.read(context);
    final local = await c.autoBackup?.active() ?? false;
    final drive = await c.autoBackup?.driveActive() ?? false;
    final on = local || drive;
    final times = [await c.autoBackup?.last(), await c.autoBackup?.driveLast()].nonNulls.toList()..sort();
    final last = times.lastOrNull;
    // A connection Google has taken back is no connection.
    final lost = drive && ((await c.autoBackup?.driveError())?.contains('Koppla Google Drive igen') ?? false);
    if (mounted) {
      setState(() {
        _cloud = drive && !lost;
        _on = on;
        _last = last;
      });
    }
  }

  String get _lastText => _last == null
      ? 'Ingen ännu'
      : '${SwedishDates.iso(_last!)} ${_last!.hour.toString().padLeft(2, '0')}:${_last!.minute.toString().padLeft(2, '0')}';

  Future<void> _open() async {
    await _load();
    if (!mounted) return;
    final on = _on ?? false;
    final c = AppScope.read(context);
    final places = [
      if (await c.autoBackup?.active() ?? false) await c.autoBackup!.folderName(),
      if (await c.autoBackup?.driveActive() ?? false) 'Google Drive/Quee',
    ];
    final folder = places.join('\n');
    if (!mounted) return;
    final settings = await showBlurDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(on ? AppIcons.checkCircle : AppIcons.crossCircle, color: on ? AppTheme.seed : AppTheme.danger, size: 32),
        title: const Text('Säkerhetskopia'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(on ? 'Automatisk säkerhetskopia är på.' : 'Automatisk säkerhetskopia är av. Utan kopia försvinner uppgifterna om telefonen går förlorad.'),
          const SizedBox(height: 12),
          Text('Senaste kopia', style: Theme.of(context).textTheme.bodySmall),
          Text(_lastText),
          if (folder.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Mapp', style: Theme.of(context).textTheme.bodySmall),
            Text(folder),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stäng')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(on ? 'Inställningar' : 'Slå på')),
        ],
      ),
    );
    if (settings == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupPage()));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = _on;
    if (on == null) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (_cloud) IconButton(visualDensity: VisualDensity.compact, tooltip: 'Kopplad till Google Drive', icon: Icon(AppIcons.cloud, color: AppTheme.seed), onPressed: _open),
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: on ? 'Säkerhetskopia: på' : 'Säkerhetskopia: av',
        icon: Icon(AppIcons.backup, color: on ? AppTheme.seed : AppTheme.danger),
        onPressed: _open,
      ),
    ]);
  }
}

/// The activation as an icon on the overview, like the backup: green while the
/// activation is valid, red when it has ended, was ended, is missing or ends
/// within 10 days. A tap opens a small dialog with the date and a button to the
/// activation page.
class _ActivationAction extends StatefulWidget {
  const _ActivationAction();

  @override
  State<_ActivationAction> createState() => _ActivationActionState();
}

class _ActivationActionState extends State<_ActivationAction> {
  LicenseState? _state;
  bool _collected = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
    if (!_collected) {
      _collected = true;
      // A code the owner has sent for an order activates the app by itself.
      collectActivation(context).then((activated) {
        if (activated && mounted) {
          _load();
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Din aktivering har kommit. Appen är aktiverad.')));
        }
      });
    }
  }

  Future<void> _load() async {
    final s = await AppScope.read(context).repo.licenseState();
    if (mounted) setState(() => _state = s);
  }

  int? get _daysLeft {
    final until = _state?.license?.until;
    if (until == null) return null;
    final d = SwedishDates.parseIso(until);
    if (d == null) return null;
    final today = DateTime.now();
    return d.difference(DateTime(today.year, today.month, today.day)).inDays;
  }

  bool get _good => _state?.status == LicenseStatus.active && (_daysLeft == null || _daysLeft! > 10);

  Future<void> _open() async {
    await _load();
    final s = _state;
    if (s == null || !mounted) return;
    final days = _daysLeft;
    final active = s.status == LicenseStatus.active;
    final go = await showBlurDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(_good ? AppIcons.checkCircle : AppIcons.crossCircle, color: _good ? AppTheme.seed : AppTheme.danger, size: 32),
        title: const Text('Aktivering'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(licenseStatusText(s)),
          if (active && days != null) ...[
            const SizedBox(height: 8),
            Text(days < 0 ? 'Koden har gått ut.' : days == 0 ? 'Koden går ut idag.' : 'Det är $days dagar kvar.'),
          ],
          if (!active) ...[
            const SizedBox(height: 8),
            const Text('Utan aktivering kan du titta på allt, se rapporter och göra säkerhetskopior, men inte skanna eller spara nya dokument.'),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stäng')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(!active || (days != null && days <= 10) ? 'Ange ny kod' : 'Aktivering'),
          ),
        ],
      ),
    );
    if (go == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ActivationPage()));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_state == null) return const SizedBox.shrink();
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: _good ? 'Aktivering: giltig' : 'Aktivering: kontrollera',
      icon: Icon(AppIcons.lock, color: _good ? AppTheme.seed : AppTheme.danger),
      onPressed: _open,
    );
  }
}
