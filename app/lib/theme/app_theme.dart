/// Look of the app: the red of the Runika logo on maroon-black surfaces.
///
/// The red is used in three strengths because one value cannot do everything on
/// a dark screen:
///  * [Palette.red] (#991505, the logo itself) for big solid fills - buttons, the
///    Start button. White text on it has a contrast of 8.5.
///  * [Palette.redBright] for thin shapes that must stay visible: slider and dial
///    tracks, borders. The logo red alone is only 2.3:1 on the background.
///  * [Palette.redTint] for small text and icons (selected tab, links, labels).
library;

import 'package:flutter/material.dart';

class Palette {
  Palette._();

  // Red, measured from the Runika logo.
  static const red = Color(0xFF991505);
  static const redBright = Color(0xFFCA1C07);
  static const redTint = Color(0xFFEB5947);
  static const onRed = Color(0xFFFFF1EE);
  static const redContainer = Color(0xFF3A100B); // selected chips, nav indicator
  static const onRedContainer = Color(0xFFFFD9D2);

  // Maroon-black surfaces, from the album cover's background.
  static const background = Color(0xFF140808);
  static const navBar = Color(0xFF0C0505);
  static const card = Color(0xFF1F1011);
  static const raised = Color(0xFF2A1517);
  static const chip = Color(0xFF35191B);
  static const border = Color(0xFF46282A);
  static const outline = Color(0xFF7A6A68);

  // Text.
  static const text = Color(0xFFEFE9E2);
  static const textMuted = Color(0xFFA39896);

  // Supporting colours.
  static const teal = Color(0xFF5CC8B8); // count-in
  static const sand = Color(0xFFC9B79C);
  static const violet = Color(0xFF9C8CF0);
  static const error = Color(0xFFFFB4A8);
  static const errorContainer = Color(0xFF5A1A12);

  /// Colours for the sections of a song, in order (the first is the accent tint).
  static const sectionColors = [redTint, teal, sand, violet, Color(0xFFE0A0C0), Color(0xFF8FB8E8)];
  static Color section(int i) => sectionColors[i % sectionColors.length];
}

/// WCAG contrast ratio between two opaque colours (1 to 21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

ThemeData buildTheme(Brightness brightness) {
  if (brightness == Brightness.light) return _light();
  const cs = ColorScheme(
    brightness: Brightness.dark,
    primary: Palette.redTint,
    onPrimary: Color(0xFF2B0A05),
    primaryContainer: Palette.redContainer,
    onPrimaryContainer: Palette.onRedContainer,
    secondary: Palette.sand,
    onSecondary: Color(0xFF2C2A24),
    secondaryContainer: Palette.chip,
    onSecondaryContainer: Color(0xFFEADFD0),
    tertiary: Palette.teal,
    onTertiary: Color(0xFF04342C),
    error: Palette.error,
    onError: Color(0xFF3B0A05),
    errorContainer: Palette.errorContainer,
    onErrorContainer: Color(0xFFFFDAD3),
    surface: Palette.background,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.textMuted,
    outline: Palette.outline,
    outlineVariant: Palette.border,
    surfaceContainerLowest: Palette.navBar,
    surfaceContainerLow: Color(0xFF190C0D),
    surfaceContainer: Palette.card,
    surfaceContainerHigh: Palette.raised,
    surfaceContainerHighest: Palette.chip,
    inverseSurface: Palette.text,
    onInverseSurface: Palette.background,
    inversePrimary: Palette.red,
    shadow: Colors.black,
    scrim: Colors.black,
  );

  final stadium = const StadiumBorder();
  final base = ThemeData(useMaterial3: true, colorScheme: cs, brightness: Brightness.dark);
  final text = base.textTheme.apply(bodyColor: cs.onSurface, displayColor: cs.onSurface);

  return base.copyWith(
    scaffoldBackgroundColor: cs.surface,
    canvasColor: cs.surface,
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.2),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w500),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w500),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w500),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.2),
    ),
    dividerColor: cs.outlineVariant,
    dividerTheme: DividerThemeData(color: cs.outlineVariant, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      foregroundColor: cs.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      // a touch see-through, so the backdrop shows faintly behind cards
      color: cs.surfaceContainer.withValues(alpha: 0.9),
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.red,
        foregroundColor: Palette.onRed,
        disabledBackgroundColor: cs.surfaceContainerHigh,
        disabledForegroundColor: cs.onSurfaceVariant.withValues(alpha: 0.5),
        minimumSize: const Size(64, 48),
        shape: stadium,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Palette.red,
      foregroundColor: Palette.onRed,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      extendedTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      shape: stadium,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.redTint,
        side: const BorderSide(color: Palette.redBright),
        minimumSize: const Size(64, 44),
        shape: stadium,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Palette.redTint, shape: stadium),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: cs.onSurface),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: Palette.redBright,
      inactiveTrackColor: cs.outlineVariant,
      thumbColor: Palette.redTint,
      overlayColor: Palette.redTint.withValues(alpha: 0.16),
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      valueIndicatorColor: Palette.red,
      valueIndicatorTextStyle: const TextStyle(color: Palette.onRed),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.onRed : cs.outline),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.red : cs.surfaceContainerHigh),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.redBright : cs.outline),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: cs.surfaceContainer,
      selectedColor: Palette.redContainer,
      disabledColor: cs.surfaceContainer,
      checkmarkColor: Palette.onRedContainer,
      labelStyle: TextStyle(color: cs.onSurface),
      secondaryLabelStyle: const TextStyle(color: Palette.onRedContainer),
      side: BorderSide(color: cs.outlineVariant),
      shape: stadium,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Palette.redContainer : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Palette.onRedContainer : cs.onSurface),
        side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Palette.redContainer,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Palette.redTint : cs.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: s.contains(WidgetState.selected) ? Palette.redTint : cs.onSurfaceVariant)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: cs.surfaceContainerLowest,
      indicatorColor: Palette.redContainer,
      selectedIconTheme: const IconThemeData(color: Palette.redTint),
      unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
      selectedLabelTextStyle: const TextStyle(
          color: Palette.redTint, fontSize: 12, fontWeight: FontWeight.w500),
      unselectedLabelTextStyle: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: cs.surfaceContainer,
      showDragHandle: true,
      dragHandleColor: cs.outline,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: cs.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: cs.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Palette.redTint),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: cs.surfaceContainerHighest,
      contentTextStyle: TextStyle(color: cs.onSurface),
      behavior: SnackBarBehavior.floating,
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Palette.redTint, width: 2),
        ),
      ),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: cs.outline)),
      focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Palette.redTint, width: 2)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: TextStyle(color: cs.onSurface, fontSize: 12),
    ),
  );
}

ThemeData _light() => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: Palette.red, brightness: Brightness.light),
    );
