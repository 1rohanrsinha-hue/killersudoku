// The pre-`runApp` appearance restore — the keystone of the appearance rung.
//
// ⛔ THESE TEST `restoreAppearance` DIRECTLY, NEVER `main()`. `widget_test.dart`
// pumps `SudokuApp` and never calls `main()`, so nothing in the suite can reach
// a `main()` body — which is the whole reason the restore is an extracted
// top-level function rather than three lines inside it.
//
// ⭐ THE TWO FAILURE PATHS USE THE `load` SEAM; THE HAPPY PATH USES THE REAL
// STORE. A wedged channel and a throwing one are not reachable on demand, so
// the seam is the only way to exercise the bound at all. The round-trip
// deliberately does NOT use it — it goes through the real `GameSettingsStore`
// over `setMockInitialValues`, so the production path is what is asserted.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_theme.dart';
import 'package:killer_app/main.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ⛔ BOTH NOTIFIERS ARE MODULE-LEVEL GLOBALS, so a test that leaves one set
  // reads as a restore bug in the next. Reset to the DECLARATION SEEDS, which
  // are also the values every fallback assertion below expects — stated here
  // once rather than re-derived per test.
  setUp(() {
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  // ══════════════════════════════════════════════════════════════════════════
  // R1 — the happy path, through the real store
  // ══════════════════════════════════════════════════════════════════════════
  group('R1 — the round-trip', () {
    test('⭐ a stored appearance reaches BOTH notifiers', () async {
      await GameSettingsStore().save(
        const GameSettings(darkMode: true, wallpaper: 'starry_lake'),
      );

      // ⚠️ NO `load:` — this is the production path end to end: the real store,
      // the real keys, the real `fromStorageKey` conversion.
      await restoreAppearance();

      expect(themeModeNotifier.value, ThemeMode.dark);
      expect(appWallpaperNotifier.value, AppWallpaper.starryLake);
    });

    test('⭐ nothing stored: theme keeps its seed, wallpaper takes the DEFAULT',
        () async {
      await restoreAppearance();

      expect(themeModeNotifier.value, ThemeMode.light,
          reason: 'defaultDarkMode is false, which equals the seed');
      // ⭐ THIS ASSERTED `AppWallpaper.none` UNTIL P6, under the name "nothing
      // stored leaves both at their seeds" — TRUE ONLY WHILE THE DEFAULT WAS
      // `'none'` AND THEREFORE EQUAL TO THE NOTIFIER'S DECLARATION SEED. P6
      // moved the default to charcoal ribbon, so the two diverge and this test
      // now measures something it could not before: that the restore is really
      // reading the STORE rather than coincidentally agreeing with the seed.
      //
      // ⛔ IT IS ALSO THE ONLY END-TO-END PROOF THAT P6 REACHES THE LIVE APP.
      // `game_settings_store_test` pins the constant; this drives the real
      // `restoreAppearance` through the real store to the real notifier, which
      // is the path a fresh install actually takes before `runApp`.
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon);
    });

    test('an unrecognised wallpaper key resolves to none, not a throw',
        () async {
      // ⭐ THE FIELD'S OWN CLAIM, EXERCISED: `_string` type-checks and does not
      // validate membership, because `AppWallpaper.fromStorageKey` is total.
      // A retired or corrupt key must cost a plain background.
      await GameSettingsStore().save(
        const GameSettings(darkMode: true, wallpaper: 'retired_in_v2'),
      );

      await restoreAppearance();

      expect(appWallpaperNotifier.value, AppWallpaper.none);
      // ⛔ AND THE SIBLING FIELD SURVIVES IT — one bad value costs one setting.
      expect(themeModeNotifier.value, ThemeMode.dark);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // R2 — the THROW half of the bound
  // ══════════════════════════════════════════════════════════════════════════
  group('R2 — when the store throws', () {
    test('⛔ both notifiers fall back to the seeds', () async {
      await restoreAppearance(
        load: () async => throw StateError('the store is broken'),
      );

      expect(themeModeNotifier.value, ThemeMode.light);
      expect(appWallpaperNotifier.value, AppWallpaper.none);
    });

    test('⛔ NEGATIVE — the fallback is NOT written back to the store',
        () async {
      await restoreAppearance(
        load: () async => throw StateError('the store is broken'),
      );

      // ⛔ THE ASSERTION IS AN ABSENCE, AND IT IS THE POINT OF THE BOUND: a
      // failed read must cost ONE LAUNCH, never the stored preference. A
      // `save()` on the catch branch would turn a slow disk into permanent
      // data loss, and every other assertion in this file would still pass.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // R3 — the NEVER-RESOLVES half of the bound
  //
  // ⛔ THIS IS THE HALF A `catch` CANNOT COVER, and the reason the timeout
  // exists at all: SELECTION_SCREEN_DESIGN.md §12 item 10 measured that a
  // wedged `getInstance()` neither resolves nor throws. A `Completer` never
  // completed is that condition, deterministically.
  //
  // ⚠️ `testWidgets`, NOT `test`, because the elapsed time has to be FAKE — the
  // bound is 2 real seconds and no suite should wait them.
  // ══════════════════════════════════════════════════════════════════════════
  group('R3 — when the store never answers', () {
    testWidgets('⛔ the timeout fires and both notifiers fall back',
        (tester) async {
      final never = Completer<GameSettings>();
      final restore = restoreAppearance(load: () => never.future);

      await tester.pump(kAppearanceRestoreTimeout + const Duration(seconds: 1));
      await restore;

      expect(themeModeNotifier.value, ThemeMode.light);
      expect(appWallpaperNotifier.value, AppWallpaper.none);
    });

    testWidgets('⛔ NEGATIVE — the timeout fallback is NOT written back',
        (tester) async {
      final never = Completer<GameSettings>();
      final restore = restoreAppearance(load: () => never.future);

      await tester.pump(kAppearanceRestoreTimeout + const Duration(seconds: 1));
      await restore;

      // Same absence as R2's, on the other half of the bound.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });

    testWidgets('⚠️ and it does NOT resolve before the bound elapses',
        (tester) async {
      // ⭐ WITHOUT THIS, R3's first test passes for a restore with NO TIMEOUT AT
      // ALL — a never-completing read would simply leave the seeds in place and
      // the assertions would hold. Pumping BELOW the bound and finding the
      // future still pending is what shows the timeout is what completed it.
      final never = Completer<GameSettings>();
      var completed = false;
      final restore = restoreAppearance(load: () => never.future)
          .then((_) => completed = true);

      await tester.pump(kAppearanceRestoreTimeout - const Duration(seconds: 1));
      expect(completed, isFalse);

      await tester.pump(const Duration(seconds: 2));
      await restore;
      expect(completed, isTrue);
    });
  });
}
