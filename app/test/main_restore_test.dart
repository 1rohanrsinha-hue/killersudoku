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
import 'package:killer_app/auth/feature_gate.dart';
import 'package:killer_app/main.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ⛔ BOTH NOTIFIERS ARE MODULE-LEVEL GLOBALS, so a test that leaves one set
  // reads as a restore bug in the next.
  //
  // ⭐ THESE ARE DELIBERATELY *NOT* THE DECLARATION SEEDS ANY MORE, AND THAT IS
  // WHAT KEEPS R1's NO-STORED-VALUE BAR REAL. This block reset to the seeds
  // (`ThemeMode.light` / `AppWallpaper.none`) and said they "are also the values
  // every fallback assertion below expects". Once the defaults became dark and
  // none, seeding the seeds would make R1's second test VACUOUS on BOTH halves:
  // the notifier would already hold the asserted value, so "restore ran" and
  // "restore did nothing" would be indistinguishable.
  //
  // ⛔ SO EACH IS SEEDED TO A VALUE THE RESTORE MUST CHANGE. Theme seeds LIGHT
  // and the default is dark; wallpaper seeds STARRY LAKE and the default is
  // none. Every assertion below therefore observes a real assignment.
  //
  // ⭐ AND IT STRENGTHENS R2/R3 RATHER THAN COSTING THEM ANYTHING. Those groups
  // assert the FAILURE paths leave the notifiers untouched — `restoreAppearance`
  // assigns nothing on a throw or a timeout. With the seeds in place, a broken
  // restore that explicitly assigned the default values would have passed them;
  // with non-seed values it cannot. What those tests assert is now "unchanged",
  // which is the mechanism, rather than "fell back to the seed", which was only
  // ever the mechanism's production consequence.
  // ⛔ THE FEATURE GATE IS PINNED OPEN FOR THIS WHOLE FILE, AND THAT IS A
  // SEPARATION OF CONCERNS RATHER THAN A CONVENIENCE. `restoreAppearance` now
  // runs the stored wallpaper through `displayableWallpaper`, which answers
  // `none` for a guest — and under `flutter_test` every user is a guest,
  // because `FirebaseAuth.instance` is unreachable. Left alone, every wallpaper
  // assertion in this file would pass or fail on the GATE rather than on the
  // RESTORE, which is what these tests are about.
  //
  // ⚠️ THE GATE ITSELF IS TESTED IN `wallpaper_gate_test.dart`, against all
  // three states and both apply sites. Overriding here does not leave it
  // uncovered; it keeps the two subjects from being asserted through each
  // other.
  setUp(() {
    debugFeatureAccessOverride = () => FeatureAccess.allowed;
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.starryLake;
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  // ⛔ MODULE-LEVEL STATE, SO IT MUST BE PUT BACK — the same rule the two
  // notifiers above already follow. A file that left this set would make every
  // later file's guest-path test silently assert the allowed path.
  tearDown(() {
    debugFeatureAccessOverride = null;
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

    test('⭐ nothing stored: BOTH notifiers take the fresh-install DEFAULTS',
        () async {
      await restoreAppearance();

      // ⛔ BOTH ASSERTIONS DIFFER FROM WHAT setUp PUT THERE, AND THAT IS THE
      // ONLY REASON EITHER MEANS ANYTHING. The seed is light and the default is
      // dark; the seed is starry lake and the default is mountain lake. So each
      // line proves the restore actually READ THE STORE and assigned, rather
      // than coincidentally agreeing with a value already in place. See the
      // setUp block for why the seeds were moved off the declaration values.
      //
      // ⚠️ THE WALLPAPER EXPECTATION READ `AppWallpaper.none` AND THE DEFAULT
      // IS NOW `mountainLake`. ⭐ THE NON-COINCIDENCE PROPERTY SURVIVES THE
      // CHANGE, AND IT IS WORTH CHECKING RATHER THAN ASSUMING: the seed is
      // `starryLake`, the new default is `mountainLake`, and those are two
      // DIFFERENT photo wallpapers — so this line still fails if `restore`
      // never runs. Had the default been changed to `starryLake` this test
      // would have gone vacuous while staying green.
      expect(themeModeNotifier.value, ThemeMode.dark,
          reason: 'seed is light and defaultDarkMode is now true, so dark here '
              'proves restore executed rather than leaving the seed alone');
      expect(appWallpaperNotifier.value, AppWallpaper.mountainLake,
          reason: 'seed is starryLake and defaultWallpaper is now '
              'mountain_lake, so mountainLake here proves restore executed');

      // ⛔ THIS IS THE ONLY END-TO-END PROOF THAT THE FRESH-INSTALL APPEARANCE
      // REACHES THE LIVE APP. `game_settings_store_test` pins the two
      // constants; this drives the real `restoreAppearance` through the real
      // store to the real notifiers, which is the path a fresh install actually
      // takes before `runApp`.
    });

    test('⛔ AN EXISTING PLAYER IS UNAFFECTED BY BOTH DEFAULT FLIPS', () async {
      // ⭐ THE EXISTING-USERS-UNAFFECTED PROOF, END TO END. Both halves are
      // stored at the value the new default would OVERRIDE if the fresh-install
      // guard were wrong: darkMode false against a true default, and
      // charcoal_ribbon — the PREVIOUS default, i.e. what actually sits in prefs
      // on every device that installed during P6 — against a none default.
      //
      // ⛔ IT IS A SEPARATE TEST FROM `game_settings_store_test`'s TWO, NOT A
      // DUPLICATE OF THEM. Those pin the STORE: that `load()` returns what was
      // written. This drives the real `restoreAppearance` all the way to the two
      // NOTIFIERS, which is the path a returning player's launch takes. A
      // restore that read the store correctly and then assigned a default anyway
      // would pass both of those and fail only here.
      await GameSettingsStore().save(
        const GameSettings(darkMode: false, wallpaper: 'charcoal_ribbon'),
      );

      await restoreAppearance();

      // ⚠️ BOTH ASSERTIONS DIFFER FROM THE FRESH-INSTALL DEFAULTS *AND* FROM THE
      // setUp SEEDS, so neither can pass by coincidence: the defaults are
      // dark/none, the seeds are light/starryLake, and the expected values are
      // light/charcoalRibbon. Only a genuine store read produces this pair.
      expect(themeModeNotifier.value, ThemeMode.light,
          reason: 'a player who chose light keeps light through the flip to a '
              'dark default');
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon,
          reason: 'a player carrying the previous default keeps it through the '
              'flip to none');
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
    test('⛔ both notifiers are left UNTOUCHED', () async {
      await restoreAppearance(
        load: () async => throw StateError('the store is broken'),
      );

      // ⭐ THE BAR IS "UNCHANGED", NOT "EQUAL TO THE DECLARATION SEED", AND THE
      // DISTINCTION IS NOW OBSERVABLE. This asserted the seeds, which setUp had
      // just written — so a broken restore that explicitly ASSIGNED the seed
      // values would have passed. setUp now seeds values the defaults would
      // change (light / starryLake), so these two lines fail unless the catch
      // branch assigns nothing at all, which is exactly what `restoreAppearance`
      // promises: report and carry on, never write.
      expect(themeModeNotifier.value, ThemeMode.light);
      expect(appWallpaperNotifier.value, AppWallpaper.starryLake);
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
    testWidgets('⛔ the timeout fires and both notifiers are left UNTOUCHED',
        (tester) async {
      final never = Completer<GameSettings>();
      final restore = restoreAppearance(load: () => never.future);

      await tester.pump(kAppearanceRestoreTimeout + const Duration(seconds: 1));
      await restore;

      // Same "unchanged, not re-assigned" bar as R2's, on the other half of the
      // bound — see that test for why the seeded values are not the declaration
      // seeds.
      expect(themeModeNotifier.value, ThemeMode.light);
      expect(appWallpaperNotifier.value, AppWallpaper.starryLake);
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
