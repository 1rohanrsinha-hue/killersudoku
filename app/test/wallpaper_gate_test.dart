// THE WALLPAPER FEATURE GATE — wallpapers are a signed-in-AND-verified feature.
//
// ⛔ THE PROPERTY THIS FILE EXISTS FOR IS THE ONE THAT IS EASIEST TO BREAK BY
// ACCIDENT: the gate hides the wallpaper WITHOUT DESTROYING THE STORED CHOICE.
// A gate implemented with a `save()` instead of a display-time read would look
// completely correct — the guest sees no wallpaper — and would silently wipe
// every player's pick the first time they were signed out. Every test here that
// asserts `none` also asserts the store still holds the key.
//
// ⛔ AND IT COVERS BOTH APPLY SITES, WHICH ARE DELIBERATELY REDUNDANT.
// `initAuthState()` runs early in `main()` and `restoreAppearance` runs at the
// end of it, so the first auth emission can land on either side of the restore.
// Each site covers the ordering the other misses, so testing only one would
// leave a real launch ordering unguarded.
//
// ⚠️ `debugFeatureAccessOverride` IS THE ONLY WAY TO REACH TWO OF THE THREE
// STATES. `FirebaseAuth.instance` is unreachable under `flutter_test`, so the
// real resolver answers `guest` for every test in the suite; without the
// override, `unverified` and `allowed` could not be exercised at all.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_theme.dart';
import 'package:killer_app/auth/auth_config.dart';
import 'package:killer_app/auth/auth_state.dart';
import 'package:killer_app/auth/feature_gate.dart';
import 'package:killer_app/main.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // ⭐ SEEDED TO A REAL WALLPAPER, NEVER TO `none`, SO THE GATE'S OWN ANSWER
    // IS OBSERVABLE. If this seeded `none`, every "the guest sees none" test
    // would pass against a gate that did nothing at all.
    appWallpaperNotifier.value = AppWallpaper.starryLake;
    themeModeNotifier.value = ThemeMode.light;
    authStatusNotifier.value = AuthStatus.unknown;
  });

  tearDown(() {
    disposeWallpaperAuthGate();
    debugFeatureAccessOverride = null;
    appWallpaperNotifier.value = AppWallpaper.none;
    themeModeNotifier.value = ThemeMode.light;
    authStatusNotifier.value = AuthStatus.unknown;
  });

  /// A stored appearance with a real wallpaper — the thing the gate must hide
  /// without erasing.
  Future<void> storeCharcoal() => GameSettingsStore().save(
        const GameSettings(darkMode: true, wallpaper: 'charcoal_ribbon'),
      );

  Future<String> storedWallpaperKey() async =>
      (await GameSettingsStore().load()).wallpaper;

  // ══════════════════════════════════════════════════════════════════════════
  // W1 — SITE 1: the launch path (restoreAppearance)
  // ══════════════════════════════════════════════════════════════════════════
  group('W1 — the LAUNCH path gates the display', () {
    test('⛔ a GUEST launch shows no wallpaper, and KEEPS the stored key',
        () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.guest;

      await restoreAppearance();

      expect(appWallpaperNotifier.value, AppWallpaper.none,
          reason: 'seeded starryLake and stored charcoal_ribbon, so none here '
              'can only come from the gate');
      // ⛔ THE HALF THAT MAKES THIS A GATE AND NOT A WIPE.
      expect(await storedWallpaperKey(), 'charcoal_ribbon',
          reason: 'the gate hides the wallpaper; it must never write the store');
    });

    test('⛔ an UNVERIFIED launch also shows none, and keeps the key', () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.unverified;

      await restoreAppearance();

      expect(appWallpaperNotifier.value, AppWallpaper.none);
      expect(await storedWallpaperKey(), 'charcoal_ribbon');
    });

    test('⭐ a VERIFIED launch restores the stored wallpaper', () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.allowed;

      await restoreAppearance();

      // ⭐ THE CONTROL, AND IT IS WHAT MAKES THE TWO ABOVE MEAN ANYTHING.
      // Without it they would also pass against a restore that had simply
      // stopped reading the wallpaper at all.
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon);
    });

    test('⚠️ the THEME is not gated — a guest still gets their dark mode',
        () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.guest;

      await restoreAppearance();

      // ⛔ THE SCOPE OF THE GATE, PINNED. Dark mode is not a logged-in-only
      // feature; only the wallpaper is. A gate that blanked the theme too would
      // pass every other test in this file.
      expect(themeModeNotifier.value, ThemeMode.dark,
          reason: 'seeded light and stored darkMode true, so dark proves the '
              'theme restored normally for a guest');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // W2 — SITE 2: the auth-transition listener
  // ══════════════════════════════════════════════════════════════════════════
  group('W2 — the auth-transition listener gates the display', () {
    test('⛔ signing OUT clears the displayed wallpaper, not the stored one',
        () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      appWallpaperNotifier.value = AppWallpaper.charcoalRibbon;
      installWallpaperAuthGate();

      authStatusNotifier.value = AuthStatus.signedOut;

      expect(appWallpaperNotifier.value, AppWallpaper.none);
      expect(await storedWallpaperKey(), 'charcoal_ribbon',
          reason: 'a sign-out must cost the DISPLAY, never the preference — '
              'this is what makes the wallpaper come back on sign-in');
    });

    test('⭐ signing back in VERIFIED restores the stored wallpaper', () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      installWallpaperAuthGate(load: GameSettingsStore().load);

      authStatusNotifier.value = AuthStatus.signedOut;
      expect(appWallpaperNotifier.value, AppWallpaper.none);

      authStatusNotifier.value = AuthStatus.signedIn;
      // The signed-in branch re-reads the store asynchronously.
      await Future<void>.delayed(Duration.zero);

      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon,
          reason: 'the round trip out and back is the property the whole '
              'preserve-the-key design exists for');
    });

    test('⛔ signing in UNVERIFIED does NOT restore it', () async {
      await storeCharcoal();
      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      installWallpaperAuthGate(load: GameSettingsStore().load);

      authStatusNotifier.value = AuthStatus.signedIn;
      await Future<void>.delayed(Duration.zero);

      // ⛔ SIGNED IN IS NOT ALLOWED. The listener routes through the same
      // `displayableWallpaper` the launch path uses, so verification is checked
      // in ONE place rather than re-decided here.
      expect(appWallpaperNotifier.value, AppWallpaper.none);
      expect(await storedWallpaperKey(), 'charcoal_ribbon');
    });

    test('⛔ UNKNOWN must NOT blank a signed-in player\'s wallpaper', () async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      appWallpaperNotifier.value = AppWallpaper.charcoalRibbon;
      installWallpaperAuthGate();

      authStatusNotifier.value = AuthStatus.unknown;

      // ⭐ THE THREE-STATE TRAP, PINNED. `unknown` is the pre-first-emission
      // state, NOT a statement that nobody is signed in. Treating it as
      // signed-out would blank a returning player's wallpaper for the moment
      // between launch and Firebase answering — a visible flicker on EVERY
      // launch, and exactly the bug a two-state reading produces.
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon);
    });

    test('⛔ a disposed gate stops listening', () async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      appWallpaperNotifier.value = AppWallpaper.charcoalRibbon;
      installWallpaperAuthGate();
      disposeWallpaperAuthGate();

      authStatusNotifier.value = AuthStatus.signedOut;

      // Without a working dispose the listener leaks across tests and writes
      // the wallpaper from whatever the previous file left in the notifier.
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon);
    });

    test('⚠️ install is idempotent — a second call adds no second listener',
        () async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      installWallpaperAuthGate();
      installWallpaperAuthGate();
      disposeWallpaperAuthGate();

      appWallpaperNotifier.value = AppWallpaper.charcoalRibbon;
      authStatusNotifier.value = AuthStatus.signedOut;

      // ⭐ ONE dispose MUST FULLY UNDO IT. If the second install had registered
      // a second listener, this would be `none`.
      expect(appWallpaperNotifier.value, AppWallpaper.charcoalRibbon);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // W3 — the resolver itself
  // ══════════════════════════════════════════════════════════════════════════
  group('W3 — resolveFeatureAccess', () {
    test('⭐ while auth is BYPASSED the real resolver answers ALLOWED', () {
      // ⛔ THIS ASSERTION IS INVERTED, AND THE INVERSION IS THE FEATURE. It read
      // *"⛔ with no Firebase app it is GUEST, and it does not throw"* and
      // asserted `FeatureAccess.guest`, on the reasoning that guest is the
      // FAIL-CLOSED direction — it withholds a gated feature rather than
      // granting it.
      //
      // ⛔ THAT REASONING WAS RIGHT AND ITS CONCLUSION BECAME WRONG, because
      // `requireAuth` is false: nothing on the boot path signs anyone in, so
      // "fail closed" stopped meaning "withhold from the rare signed-out user"
      // and started meaning "withhold from EVERYONE, permanently". Wallpapers
      // and the statistics view were unreachable for the whole user
      // population. `resolveFeatureAccess` now short-circuits to `allowed`
      // while the flag is false.
      //
      // ⚠️ THE TOTALITY HALF OF THE OLD TEST IS NOT LOST — it moved into the
      // case below, which is the one that still exercises the Firebase path.
      expect(requireAuth, isFalse,
          reason: 'this test describes the bypassed configuration; if the flag '
              'is flipped back, the expectation below flips with it');
      expect(resolveFeatureAccess(), FeatureAccess.allowed);
    });

    test('⛔ and it still does not THROW with no Firebase app', () {
      // ⭐ THE TOTALITY CONTRACT, KEPT AS ITS OWN CASE. Same reason as
      // `currentUserScope()`: this runs inside `restoreAppearance`, before the
      // first frame, on a launch where `Firebase.initializeApp` may have
      // failed. A throw here is a red screen at launch.
      //
      // ⚠️ WHAT THIS CAN AND CANNOT SHOW TODAY, STATED PLAINLY: with
      // `requireAuth` false the short-circuit returns before the try/catch is
      // reached, so this currently proves the function is total WITHOUT
      // reaching the Firebase block that the catch protects. It is a live
      // regression guard for the flag being flipped back, not evidence that
      // the catch works right now — `W3`'s original coverage of that path is
      // dormant while auth is bypassed, and no test can reach it, because
      // `FirebaseAuth.instance` is unavailable under `flutter_test` regardless.
      expect(resolveFeatureAccess, returnsNormally);
    });

    test('⭐ displayableWallpaper reads the key only when ALLOWED', () {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      expect(displayableWallpaper('starry_lake'), AppWallpaper.starryLake);

      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      expect(displayableWallpaper('starry_lake'), AppWallpaper.none);

      debugFeatureAccessOverride = () => FeatureAccess.guest;
      expect(displayableWallpaper('starry_lake'), AppWallpaper.none);
    });
  });
}
