import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_theme.dart';
import 'package:killer_app/main.dart';

// The shell-skeleton gate. Two subjects: that SudokuApp builds at all, and that
// the two root notifiers select the theme the way the three-mode design says
// they do.
//
// ⚠️ THIS IS THE ONLY TEST THAT IMPORTS main.dart, WHICH MAKES IT THE ONLY ONE
// THAT LINKS THE PLUGINS — CLAUDE.md's testing rule. A green `flutter analyze`
// is not evidence the app links; this is. Run it before any commit that touches
// dependencies, not only when its own subject changed.
//
// ⭐ AND IT PUMPS SudokuApp DIRECTLY, WHICH SPLENDID'S EQUIVALENT CANNOT.
// Splendid's widget_test pumps SelectionScreen inside a bare MaterialApp and
// says why in a comment: its SudokuApp.home is AuthGate, so a real launch test
// would have to fake both Firebase Auth and a Firestore profile read. Killer's
// skeleton has no auth root yet, so the honest launch test is available — and
// it will stop being available the moment AuthGate lands. Expect this file to
// need Splendid's workaround then; that is a known future cost, not a
// regression.
void main() {
  // ⛔ THE NOTIFIERS ARE GLOBAL, SO EVERY TEST THAT MOVES ONE MUST PUT IT BACK.
  // Without this a wallpaper set in one test silently selects the wallpaper
  // theme in the next, and the failure reads as a theme-selection bug rather
  // than as test bleed. Reset both, not just the one a given test touched.
  tearDown(() {
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
  });

  MaterialApp materialApp(WidgetTester tester) =>
      tester.widget<MaterialApp>(find.byType(MaterialApp));

  testWidgets('the skeleton builds and renders its placeholder', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SudokuApp());
    expect(find.text('Shell scaffold is up.'), findsOneWidget);
  });

  testWidgets('no wallpaper: light and dark occupy their own slots', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SudokuApp());

    final app = materialApp(tester);
    // Asserted on the palette rather than on ThemeData identity: the three
    // primaries are distinct by construction (light 0xFF1A6FC4, dark
    // 0xFF4A9FE4, wallpaper 0xFF6FB1FF), so this names WHICH mode was selected
    // and says so when it fails.
    expect(app.theme?.colorScheme.primary, AppTheme.light.colorScheme.primary);
    expect(
      app.darkTheme?.colorScheme.primary,
      AppTheme.dark.colorScheme.primary,
    );
    expect(app.themeMode, ThemeMode.light);
  });

  testWidgets('no wallpaper: themeMode follows themeModeNotifier', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SudokuApp());
    expect(materialApp(tester).themeMode, ThemeMode.light);

    themeModeNotifier.value = ThemeMode.dark;
    await tester.pump();

    final app = materialApp(tester);
    expect(app.themeMode, ThemeMode.dark);
    // The two slots are UNCHANGED by the user's choice — Flutter picks between
    // them from themeMode. A test that only checked themeMode would pass even
    // if the slots had been swapped.
    expect(app.theme?.colorScheme.primary, AppTheme.light.colorScheme.primary);
    expect(
      app.darkTheme?.colorScheme.primary,
      AppTheme.dark.colorScheme.primary,
    );
  });

  testWidgets(
    'an active wallpaper fills BOTH slots and pins themeMode dark',
    (WidgetTester tester) async {
      await tester.pumpWidget(const SudokuApp());

      appWallpaperNotifier.value = AppWallpaper.beachSunset;
      await tester.pump();

      final app = materialApp(tester);
      final wallpaperPrimary = AppTheme.wallpaper.colorScheme.primary;
      // All three assertions are load-bearing and none implies another.
      // `theme` alone would leave a dark-mode user on AppTheme.dark over a
      // photo; `darkTheme` alone would leave a light-mode user on AppTheme
      // .light; and without the pinned themeMode, platform brightness could
      // still resolve to a slot the wallpaper palette never filled.
      expect(app.theme?.colorScheme.primary, wallpaperPrimary);
      expect(app.darkTheme?.colorScheme.primary, wallpaperPrimary);
      expect(app.themeMode, ThemeMode.dark);
    },
  );

  testWidgets('the wallpaper override ignores the light/dark preference', (
    WidgetTester tester,
  ) async {
    // The override is only meaningful if it beats an EXPLICIT contrary choice.
    // themeModeNotifier says light; the wallpaper must still win.
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.beachSunset;
    await tester.pumpWidget(const SudokuApp());

    final app = materialApp(tester);
    expect(app.themeMode, ThemeMode.dark);
    expect(
      app.theme?.colorScheme.primary,
      AppTheme.wallpaper.colorScheme.primary,
    );
  });

  testWidgets('clearing the wallpaper restores light/dark selection', (
    WidgetTester tester,
  ) async {
    appWallpaperNotifier.value = AppWallpaper.beachSunset;
    await tester.pumpWidget(const SudokuApp());
    expect(materialApp(tester).themeMode, ThemeMode.dark);

    // The override must be reversible, not sticky — a one-way transition would
    // pass every test above and strand the player in wallpaper mode.
    appWallpaperNotifier.value = AppWallpaper.none;
    await tester.pump();

    final app = materialApp(tester);
    expect(app.themeMode, ThemeMode.light);
    expect(app.theme?.colorScheme.primary, AppTheme.light.colorScheme.primary);
  });
}
