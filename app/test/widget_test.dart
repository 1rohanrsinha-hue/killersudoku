import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_identity.dart';
import 'package:killer_app/app_theme.dart';
import 'package:killer_app/auth/auth_gate.dart';
import 'package:killer_app/auth/auth_state.dart';
import 'package:killer_app/auth/login_screen.dart';
import 'package:killer_app/main.dart';
import 'package:killer_app/screens/selection_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_scope.dart';

// The shell-skeleton gate. Two subjects: that SudokuApp builds at all, and that
// the two root notifiers select the theme the way the three-mode design says
// they do.
//
// ⚠️ THIS IS THE ONLY TEST THAT IMPORTS main.dart, WHICH MAKES IT THE ONLY ONE
// THAT LINKS THE PLUGINS — CLAUDE.md's testing rule. A green `flutter analyze`
// is not evidence the app links; this is. Run it before any commit that touches
// dependencies, not only when its own subject changed.
//
// ⭐ AND IT STILL PUMPS SudokuApp DIRECTLY AFTER AuthGate LANDED, WHICH IS NOT
// WHAT THIS FILE (AND CLAUDE.md) PREDICTED. The prediction was that A4 would
// cost the direct pump outright and force Splendid's workaround, because
// Splendid's widget_test pumps SelectionScreen inside a bare MaterialApp and
// says why: its SudokuApp.home is AuthGate, so a launch test would have to fake
// both Firebase Auth and a Firestore profile read.
//
// ⛔ THE PREDICTION WAS TOO PESSIMISTIC, AND THE REASON IS SPECIFIC RATHER THAN
// LUCKY. `authStatusNotifier` seeds at AuthStatus.unknown and only
// `initAuthState()` moves it — which `main()` calls and no test does. At
// unknown, AuthGate renders `_AuthSplash`, a bare AppBackground that touches no
// Firebase at all. So SudokuApp mounts cleanly with no fake of anything, and
// the five theme tests below are UNCHANGED by A4.
//
// ⚠️ WHAT DID COST SOMETHING: reaching the SELECTION SCREEN through the gate.
// That needs AuthStatus.signedIn, and `_SignedInGate` reads
// `FirebaseAuth.instance.currentUser` on its first build, which throws with no
// Firebase app. So the "boot reaches a working chooser" assertion moved to a
// DIRECT SelectionScreen pump (Splendid's workaround, applied to one test
// rather than the whole file), and the signedIn leg of the gate is the one
// branch this suite structurally cannot exercise.
void main() {
  // ⛔ REQUIRED, AND A4 NARROWED WHY RATHER THAN REMOVING IT. This read that
  // `home:` is "a real screen whose `initState` runs `_init()` in EVERY test in
  // this file", and that without the mock "all six tests" pump the terminal
  // error surface. Both halves are now false: `home:` is AuthGate, which at
  // AuthStatus.unknown renders a bare splash that reads no preferences, and the
  // file has nine tests.
  //
  // ⚠️ EXACTLY ONE TEST NOW REACHES `_init()` — the direct SelectionScreen pump.
  // Without the mock, `SharedPreferences.getInstance()` throws
  // MissingPluginException, `_init` catches it into `_initError`, and that test
  // pumps §2.2's terminal error surface instead of the chooser. The other eight
  // never touch preferences at all. The mock stays because that one test is
  // precisely the one asserting a working boot, and because a future test that
  // does reach a screen inherits the protection rather than rediscovering it.
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  // ⛔ THE NOTIFIERS ARE GLOBAL, SO EVERY TEST THAT MOVES ONE MUST PUT IT BACK.
  // Without this a wallpaper set in one test silently selects the wallpaper
  // theme in the next, and the failure reads as a theme-selection bug rather
  // than as test bleed.
  //
  // ⛔ AS OF A4 THERE ARE THREE, NOT TWO. AuthGate reads `authStatusNotifier`,
  // which is module-level state exactly like the other two: a test that drives
  // it to signedOut and does not put it back leaves the NEXT test mounting the
  // login screen instead of the splash. Reset all three, not just the one a
  // given test touched.
  tearDown(() {
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
    authStatusNotifier.value = AuthStatus.unknown;
  });

  MaterialApp materialApp(WidgetTester tester) =>
      tester.widget<MaterialApp>(find.byType(MaterialApp));

  // ⚠️ THIS TEST AND THE TWO BELOW REPLACE ONE PRE-A4 TEST, "the skeleton builds
  // and mounts the selection screen", which asserted TWO things at once: the
  // MaterialApp's `home`, and that boot reached a working chooser. A4 moved
  // those two facts onto different subjects, so they are now asserted
  // separately. ⛔ NEITHER WAS DROPPED AND NEITHER WAS WEAKENED — the chooser
  // assertion is byte-identical below, just pumped differently.
  testWidgets('the skeleton builds and mounts AuthGate as the root', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SudokuApp());
    await tester.pumpAndSettle();

    // ⭐ THE WIRING A4 ACTUALLY CHANGES. Read off the MaterialApp, so it proves
    // the swap independently of anything the gate then does.
    expect(materialApp(tester).home, isA<AuthGate>());
  });

  testWidgets('the unknown window shows the splash, not a login form', (
    WidgetTester tester,
  ) async {
    // authStatusNotifier seeds at unknown and nothing in this suite calls
    // initAuthState(), so this is the launch state a real cold start passes
    // through before Firebase answers.
    await tester.pumpWidget(const SudokuApp());
    await tester.pumpAndSettle();

    // ⛔ BOTH ASSERTIONS PIN A DOCUMENTED INVARIANT, NOT AN INCIDENTAL.
    // No login form: at unknown we do not yet know whether the user is signed
    // in, and bouncing a signed-IN user through the login screen for a frame is
    // the bug the splash exists to prevent. No spinner: _AuthSplash is
    // deliberately spinner-LESS, because a spinner here reintroduces exactly
    // the spinner-then-welcome sequence the design removed.
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('signed out routes through the gate to the login screen', (
    WidgetTester tester,
  ) async {
    // ⭐ THE ONE GATE TRANSITION THIS SUITE CAN EXERCISE. signedOut renders
    // LoginScreen, which touches no Firebase in initState or build. The
    // signedIn leg cannot be reached here at all: _SignedInGate reads
    // FirebaseAuth.instance.currentUser on its first build and throws with no
    // Firebase app, which is precisely why the chooser assertion below pumps
    // SelectionScreen directly instead of routing to it.
    authStatusNotifier.value = AuthStatus.signedOut;
    await tester.pumpWidget(const SudokuApp());
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    // ⚠️ ASSERTED ON THE CONST, NOT ON ITS CURRENT STRING. kAppDisplayName holds
    // placeholder copy under a live TODO(amit), so hard-coding 'Killer Sudoku'
    // here would couple this test to a product decision that has not been made.
    // Through the const it keeps passing when the name changes, and still fails
    // if the wordmark stops rendering.
    expect(find.text(kAppDisplayName), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
  });

  testWidgets('the selection screen still boots to a working chooser', (
    WidgetTester tester,
  ) async {
    // ⚠️ PUMPED DIRECTLY, WHICH IS SPLENDID'S WORKAROUND APPLIED TO EXACTLY ONE
    // TEST. Reaching this screen through AuthGate needs a signed-in Firebase
    // user and a Firestore profile read; pumping it directly asserts the same
    // fact about the same widget without faking either. What is lost is the
    // claim that the GATE routes here, which no test can make without a fake.
    // ⛔ `userScope` IS REQUIRED HERE AS OF A5, AND THIS LINE WAS CORRECT WHEN
    // A4 WROTE IT. `SelectionScreen` gained a uid-scoped saved-game read whose
    // scope resolves in `initState` through `currentUserScope()`, which throws
    // with no Firebase app. A5 introduced that requirement; A4 did not leave a
    // hole. Explicit, never defaulted — see `test/test_scope.dart`.
    await tester.pumpWidget(
      const MaterialApp(home: SelectionScreen(userScope: kTestScope)),
    );
    // Settle so `_init` resolves — without it this asserts against the
    // pre-resolve frame, where the chooser's body has not rendered yet.
    await tester.pumpAndSettle();

    // ⭐ BOOT REACHED A WORKING SCREEN RATHER THAN §2.2's TERMINAL SURFACE.
    // Asserted BOTH ways because either alone is weak: the error text being
    // absent would also hold on a blank frame, and a rendered label alone would
    // not rule out a half-failed mount.
    //
    // ⛔ `GRID SIZE` IS CHOSEN OVER THE WORDMARK DELIBERATELY.
    // `selection_screen.dart` carries a `TODO(amit)` marking the wordmark and
    // subtitle as PLACEHOLDER copy — a product call — so asserting on those
    // would couple this test to a string the repo has already flagged as
    // provisional. The section label is structural, and it is a literal rather
    // than anything derived from the pool.
    expect(find.text('The puzzle pool could not be read.'), findsNothing);
    expect(find.text('GRID SIZE'), findsOneWidget);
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
