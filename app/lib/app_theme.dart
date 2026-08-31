import 'package:flutter/material.dart';

// The app's colour system, copy-adapted from Splendid (../sudoku-app,
// app/lib/app_theme.dart) per CLAUDE.md's reuse policy: copy-clean into THIS
// repo, never a shared package Splendid depends on.
//
// ⚠️ KNOWN GAP, DELIBERATELY NOT FIXED HERE: there is no TextTheme.
// Splendid has none either — every call site writes an inline
// TextStyle(fontSize:, fontWeight:, color: cs.xxx), taking colours from
// Theme.of(context).colorScheme and sizes as literals. That is faithfully what
// this port reproduces. Centralising typography is a real improvement and a
// real change of shape, so it is its own decision with its own commit, not a
// rider on the shell scaffold. Do not read the absence as an oversight.

/// The user's light/dark preference.
///
/// ⚠️ DELIBERATE DEVIATION FROM SPLENDID, AND IT IS A PLACEMENT CHANGE ONLY.
/// Splendid keeps this as a PRIVATE `_themeModeNotifier` in `main.dart` while
/// its wallpaper twin lives public in `app_background.dart` — an asymmetry that
/// forces anything wanting to read the theme mode (a test, a settings screen)
/// to reach through `main.dart`. Here each notifier lives with the layer it
/// drives: theme mode beside [AppTheme], wallpaper beside `AppBackground`. The
/// VALUE and its consumers are unchanged — `SudokuApp` still selects the theme
/// from exactly these two notifiers.
///
/// ⭐ SEEDED DARK, MATCHING `GameSettings.defaultDarkMode`. This seeded
/// `ThemeMode.light`, and the two must agree: this value is what stands when
/// `restoreAppearance` times out or throws, so a seed that disagreed with the
/// default would make the degraded launch look different from the normal one
/// for no reason a player could understand.
///
/// ⛔ THE SEED IS A REAL PRODUCTION PATH, NOT A PLACEHOLDER — `main.dart`'s
/// `restoreAppearance` never writes a fallback back to the store, so a wedged
/// or throwing preferences read leaves exactly this value on screen for that
/// launch.
final themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.dark);

class AppTheme {
  static ThemeData get light {
    final cs = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1A6FC4),
      brightness: Brightness.light,
    ).copyWith(
      primary: const Color(0xFF1A6FC4),
      onPrimary: Colors.white,
      surface: const Color(0xFFF0F4FF),
      onSurface: const Color(0xFF1A1A2E),
      onSurfaceVariant: const Color(0xFF555E70),
      outline: const Color(0xFFBBC4D4),
      outlineVariant: const Color(0xFFBBC4D4),
      surfaceContainerHigh: const Color(0xFFEDF1FB),
      surfaceContainerHighest: const Color(0xFFEDF1FB),
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: Colors.white,
      dividerColor: const Color(0xFFBBC4D4),
      iconTheme: const IconThemeData(color: Color(0xFF555E70)),
    );
  }

  static ThemeData get dark {
    final cs = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4A9FE4),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF4A9FE4),
      onPrimary: Colors.white,
      surface: const Color(0xFF1E2030),
      onSurface: const Color(0xFFE4E8F5),
      onSurfaceVariant: const Color(0xFF8892A8),
      outline: const Color(0xFF2E3450),
      outlineVariant: const Color(0xFF2E3450),
      surfaceContainerHigh: const Color(0xFF252840),
      surfaceContainerHighest: const Color(0xFF252840),
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: const Color(0xFF12131E),
      dividerColor: const Color(0xFF2E3450),
      iconTheme: const IconThemeData(color: Color(0xFF8892A8)),
    );
  }

  // Fixed, dark-brightness palette used whenever a wallpaper background is
  // active. Deliberately not derived from light/dark settings: it must stay
  // legible over a dark, busy photo regardless of the user's theme choice.
  //
  // ⚠️ THIS IS A THIRD MODE, NOT A VARIANT OF THE OTHER TWO. SudokuApp feeds it
  // to BOTH `theme:` and `darkTheme:` and pins `themeMode: ThemeMode.dark` when
  // a wallpaper is active, so it overrides the user's light/dark choice rather
  // than composing with it. Its surfaces are TRANSLUCENT (note the 0x26 / 0x59
  // alphas) — that is what lets the wallpaper read through a card, and it is
  // why widgets that need legibility over a photo wrap themselves in
  // FrostedPanel instead of leaning on `cs.surface` alone.
  static ThemeData get wallpaper {
    final cs = ColorScheme.fromSeed(
      seedColor: const Color(0xFF6FB1FF),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF6FB1FF),
      onPrimary: Colors.white,
      surface: const Color(0x261A1A2E),
      onSurface: Colors.white,
      onSurfaceVariant: const Color(0xFFC7CCDC),
      outline: const Color(0x59FFFFFF),
      outlineVariant: const Color(0x59FFFFFF),
      surfaceContainerHigh: const Color(0x26242A42),
      surfaceContainerHighest: const Color(0x26242A42),
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: const Color(0xFF1A1A2E),
      dividerColor: const Color(0x59FFFFFF),
      iconTheme: const IconThemeData(color: Color(0xFFC7CCDC)),
    );
  }
}
