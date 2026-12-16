import 'package:flutter/material.dart';
import 'widgets/adaptive.dart';

class AppTheme {
  const AppTheme._();

  /// Set from the app's resolved brightness before each frame; the colours
  /// below follow it, so they cannot be used in const expressions.
  static bool dark = false;

  static Color get seed => dark ? const Color(0xFF2FA07A) : const Color(0xFF0B6B4E);
  /// Slate blue for the Försäljning page (hero and accents): a cool third colour
  /// next to the green of the overview and the pumpkin of the costs. Mid
  /// saturation like the green, so white text keeps its contrast in both themes.
  /// A deeper green, to set a band apart from buttons in [seed].
  static Color get seedDeep => dark ? const Color(0xFF1F7A5B) : const Color(0xFF064B36);
  static Color get sales => dark ? const Color(0xFF4A6FA8) : const Color(0xFF3A5A8C);

  /// The Utseende switch: track, idle icon, sun, moon and the dark knob.
  static Color switchTrack(bool darkMode) => darkMode ? const Color(0xFF26364F) : const Color(0xFFFFE6A8);
  static const Color switchSun = Color(0xFFB36B00);
  static const Color switchMoon = Color(0xFFBFD0F2);
  static const Color switchKnobDark = Color(0xFF5B7FD1);
  static const Color switchIdle = Color(0x61808080);

  /// The light fill for the Försäljning page's small badges (the day on each Z-report).
  static Color get salesTint => dark ? const Color(0xFF1F2F48) : const Color(0xFFE2EAF4);
  static Color get ink => dark ? const Color(0xFFE6EEEA) : const Color(0xFF10201B);
  static Color get muted => dark ? const Color(0xFF9AA8A1) : const Color(0xFF62706A);
  static Color get background => dark ? const Color(0xFF111917) : const Color(0xFFF5F7F4);
  /// The outline of an entry field: clearly stronger than a card's hairline.
  static Color get fieldBorder => dark ? const Color(0xFF55655E) : const Color(0xFFB4BFB9);
  static Color get hairline => dark ? const Color(0xFF2B3833) : const Color(0xFFE8ECE6);
  static Color get tint => dark ? const Color(0xFF1D3A30) : const Color(0xFFE4F2EC);

  /// Cards, sheets and fields: white in the light theme.
  static Color get surface => dark ? const Color(0xFF1A2420) : Colors.white;
  static Color get warning => dark ? const Color(0xFFE7B15C) : const Color(0xFF8A5300);
  static Color get warningTint => dark ? const Color(0xFF2B2616) : const Color(0xFFFFF6E5);
  static Color get warningBorder => dark ? const Color(0xFF4D4224) : const Color(0xFFF4E2BC);
  /// Overdue and errors.
  static Color get danger => dark ? const Color(0xFFF2928A) : const Color(0xFFB3261E);
  static Color get dangerTint => dark ? const Color(0xFF3A1E1C) : const Color(0xFFFDECEA);
  static Color get dangerBorder => dark ? const Color(0xFF5A302C) : const Color(0xFFF5C6C2);
  static Color get ok => seed;
  /// Pumpkin orange, the second brand colour: expenses and "Osäker" readings.
  static const pumpkin = Color(0xFFE2600D);
  static const pumpkinLight = Color(0xFFF2832E);
  static const pumpkinPale = Color(0xFFF9B27A);
  static const pumpkinTint = Color(0xFFFDE6D3);
  static const pumpkinBorder = Color(0xFFF8C29A);
  static const pumpkinText = Color(0xFFB04A0A);

  /// "Osäker" readings: a stronger orange field than the yellow "Kontrollera".
  static Color get unsure => dark ? const Color(0xFFF2A064) : const Color(0xFF873605);
  static Color get unsureTint => dark ? const Color(0xFF3B2514) : const Color(0xFFF9C08E);

  /// Invoices missing data the reports need ("Fyll i"); red stays for overdue.
  static Color get fix => dark ? const Color(0xFFB9B4F2) : const Color(0xFF3C3489);
  static Color get fixTint => dark ? const Color(0xFF262440) : const Color(0xFFEEEDFE);
  static Color get fixBorder => dark ? const Color(0xFF3F3C6B) : const Color(0xFFCECBF6);
  static Color get online => dark ? const Color(0xFFE8A878) : const Color(0xFF7E3D12);
  static Color get onlineTint => dark ? const Color(0xFF35241A) : const Color(0xFFFCEBDD);

  /// Online sales on Försäljning: the amount and the "Online" chip, a teal next
  /// to the slate blue of the page so they stand out from the Z-reports.
  static Color get onlineAmount => dark ? const Color(0xFF5CC6C2) : const Color(0xFF0B7C7C);
  static Color get onlineChip => dark ? const Color(0xFF14302F) : const Color(0xFFDDF1F0);
  static Color get onlineChipText => dark ? const Color(0xFF7FD9D5) : const Color(0xFF0B6E6E);

  /// The heroes of the report tabs: Månad seed green, År [sales] blue, Jämför
  /// violet, Bokslut pumpkin (Resultat) and graphite (Balans), Redovisning petrol.
  static Color get compare => dark ? const Color(0xFF8A6FF0) : const Color(0xFF7C5CFF);
  /// Balans: a bright blue, apart from the darker blue of the year views.
  static Color get balance => dark ? const Color(0xFF2F6FD0) : const Color(0xFF1565C0);
  /// The Kontroll tab and its hero: an amber deep enough for white text (about 5:1 in light
  /// mode, 4.7:1 in dark mode), where [warning] is a pale amber in dark mode.
  static Color get control => dark ? const Color(0xFFA3660A) : const Color(0xFF946000);
  static Color get accounting => const Color(0xFF8E2F6B);

  /// [accounting] as text and icons: lighter on dark surfaces.
  static Color get accountingInk => dark ? const Color(0xFFE08BC0) : accounting;

  static ThemeData light() => _build(false);
  static ThemeData darkTheme() => _build(true);

  static ThemeData _build(bool isDark) {
    // The getters read [dark], so set it while this theme is built.
    final before = dark;
    dark = isDark;
    try {
      return _theme(isDark);
    } finally {
      dark = before;
    }
  }

  static ThemeData _theme(bool isDark) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF0B6B4E), brightness: isDark ? Brightness.dark : Brightness.light).copyWith(
      primary: seed,
      onSurface: ink,
      onSurfaceVariant: muted,
      surface: background,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: tint,
      outlineVariant: hairline,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Inter', brightness: isDark ? Brightness.dark : Brightness.light);
    final text = base.textTheme;
    final radius12 = BorderRadius.circular(14);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: TabletPageTransitions()}),
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontSize: 26, fontWeight: FontWeight.w500, color: ink),
        headlineSmall: text.headlineSmall?.copyWith(fontSize: 21, fontWeight: FontWeight.w500, color: ink),
        titleLarge: text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w500, color: ink),
        titleMedium: text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w500, color: ink),
        titleSmall: text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w500, color: ink),
        bodyLarge: text.bodyLarge?.copyWith(fontSize: 14.5, color: ink),
        bodyMedium: text.bodyMedium?.copyWith(fontSize: 13.5, color: ink),
        bodySmall: text.bodySmall?.copyWith(fontSize: 12, color: muted),
        labelLarge: text.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w500, color: ink),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: hairline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        border: OutlineInputBorder(borderRadius: radius12, borderSide: BorderSide(color: fieldBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: radius12, borderSide: BorderSide(color: fieldBorder)),
        disabledBorder: OutlineInputBorder(borderRadius: radius12, borderSide: BorderSide(color: hairline)),
        focusedBorder: OutlineInputBorder(borderRadius: radius12, borderSide: BorderSide(color: seed, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14.5, fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: surface,
          side: BorderSide(color: hairline),
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: seed, textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w500)),
      ),
      dividerTheme: DividerThemeData(color: hairline, space: 1, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2B3833) : ink,
        contentTextStyle: TextStyle(fontFamily: 'Inter', color: isDark ? const Color(0xFFE6EEEA) : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface, surfaceTintColor: Colors.transparent),
      tabBarTheme: const TabBarThemeData(dividerColor: Colors.transparent),
    );
  }
}

/// Right-aligned tabular figures for money columns.
const moneyStyle = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// A small rounded icon tile, as in the lists on the overview.
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color? _background;
  final Color? _color;
  const IconTile(this.icon, {super.key, Color? background, Color? color})
      : _background = background,
        _color = color;

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(color: _background ?? AppTheme.tint, borderRadius: BorderRadius.circular(11)),
        child: Icon(icon, size: 18, color: _color ?? AppTheme.seed),
      );
}
