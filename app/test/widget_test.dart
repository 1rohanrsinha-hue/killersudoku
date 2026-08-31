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
// ⭐ AND THE COMPLIANCE FLIP HANDED THIS FILE BACK THE THING IT HAD LOST. This
// read: *"WHAT DID COST SOMETHING: reaching the SELECTION SCREEN through the
// gate. That needs AuthStatus.signedIn, and `_SignedInGate` reads
// `FirebaseAuth.instance.currentUser` on its first build, which throws with no
// Firebase app."* Under `requireAuth = false` the gate returns
// `SelectionScreen` without consulting auth at all, so routing to the chooser
// THROUGH the gate is now exercised directly — that is the 5.1.1(v) test below.
//
// ⚠️ THE DIRECT PUMP IS KEPT ANYWAY, AND NOT AS A LEFTOVER. It supplies an
// explicit `userScope`, so it asserts the chooser boots for a SCOPED user,
// which the gate route cannot say — through the gate the scope resolves to
// `kGuestScope`. Two different claims about the same screen.
//
// ⛔ THE signedIn LEG REMAINS UNREACHABLE HERE, AND IS NOW ALSO UNREACHED BY
// PRODUCTION: `_SignedInGate` — and with it email verification and profile
// completion — is dead code while `requireAuth` is false.
void main() {
  // ⛔ REQUIRED, AND A4 NARROWED WHY RATHER THAN REMOVING IT. This read that
  // `home:` is "a real screen whose `initState` runs `_init()` in EVERY test in
  // this file", and that without the mock "all six tests" pump the terminal
  // error surface. Both halves are now false: `home:` is AuthGate, which at
  // AuthStatus.unknown renders a bare splash that reads no preferences, and the
  // file has nine tests.
  //
  // ⛔ AND THE MOCK IS LOAD-BEARING FOR NEARLY THE WHOLE FILE NOW, WHERE IT USED
  // TO CARRY ONE TEST. This read *"EXACTLY ONE TEST NOW REACHES `_init()` — the
  // direct SelectionScreen pump ... The other eight never touch preferences at
  // all."* `requireAuth = false` makes `AuthGate` return `SelectionScreen`, so
  // EVERY test that pumps `SudokuApp` now mounts the chooser and runs `_init()`.
  // Without the mock, `SharedPreferences.getInstance()` throws
  // MissingPluginException, `_init` catches it into `_initError`, and those
  // tests pump §2.2's terminal error surface instead of the chooser — including
  // the theme tests, whose subject has nothing to do with preferences.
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

  testWidgets('the unknown window shows no login form and no spinner', (
    WidgetTester tester,
  ) async {
    // authStatusNotifier seeds at unknown and nothing in this suite calls
    // initAuthState(), so this is the launch state a real cold start passes
    // through before Firebase answers.
    await tester.pumpWidget(const SudokuApp());
    await tester.pumpAndSettle();

    // ⛔ BOTH ASSERTIONS STILL HOLD, BUT THE MECHANISM UNDERNEATH THEM CHANGED,
    // AND THE OLD COMMENT NAMED THE OLD ONE. It read "the splash exists to
    // prevent" the login-form flash, and "_AuthSplash is deliberately
    // spinner-LESS" — but under `requireAuth = false` `_AuthSplash` is never
    // reached: the gate returns `SelectionScreen` at unknown exactly as it does
    // at signedOut. So this test now says the launch window shows the CHOOSER,
    // and the two absences below are properties of that screen.
    //
    // ⚠️ IT IS KEPT RATHER THAN FOLDED INTO THE TEST ABOVE BECAUSE THE STATES
    // ARE STILL DISTINCT IN PRINCIPLE. `unknown` is the pre-first-emission
    // state and `signedOut` is a resolved one; they render the same thing today
    // only because the gate ignores both. If the gate ever consults the
    // notifier again, these two tests fail for different reasons — which is
    // exactly what a reader would want.
    //
    // ⛔ THE NO-SPINNER BAR SURVIVES THE REBASE AND IS NOT VACUOUS: it now says
    // `SelectionScreen` resolves its pool within the settle rather than parking
    // on a progress indicator, which is a real claim about the guest boot.
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets(
      'signed out reaches the selection screen — gameplay is not walled '
      'behind login', (
    WidgetTester tester,
  ) async {
    // ⛔ THIS IS THE REGRESSION GUARD FOR APP STORE GUIDELINE 5.1.1(v), AND IT
    // IS THE ONLY TEST THAT MAKES THE COMPLIANCE CLAIM. The rule is that an app
    // may not require registration for features that do not depend on an
    // account; Killer's puzzle loop depends on none, so a signed-OUT launch
    // must reach the chooser. `requireAuth = false` (auth/auth_gate.dart) is
    // what delivers that, and this is what fails if anyone re-walls it.
    //
    // ⚠️ THE ASSERTION IS INVERTED FROM WHAT IT USED TO BE, DELIBERATELY. This
    // test read "signed out routes through the gate to the login screen" and
    // asserted `find.byType(LoginScreen)` findsOneWidget, calling itself "THE
    // ONE GATE TRANSITION THIS SUITE CAN EXERCISE". Under the flip there is no
    // such transition to exercise: `AuthGate.build` returns `SelectionScreen`
    // before its `ValueListenableBuilder` is ever constructed, so
    // `authStatusNotifier` is not consulted at all.
    //
    // ⭐ THE NOTIFIER IS STILL DRIVEN, AND THAT IS THE POINT RATHER THAN A
    // LEFTOVER. Setting it to signedOut is the strongest form of the claim: not
    // merely that a no-user launch reaches the chooser, but that gameplay is
    // reachable even when auth state POSITIVELY says signed out. A gate that
    // started consulting the notifier again would fail here.
    authStatusNotifier.value = AuthStatus.signedOut;
    await tester.pumpWidget(const SudokuApp());
    await tester.pumpAndSettle();

    expect(find.byType(SelectionScreen), findsOneWidget);
    // ⛔ BOTH HALVES ARE REQUIRED. The chooser being present would also hold if
    // a login form were stacked above it; the login form being absent would
    // also hold on a blank frame. Together they say the guest landed on the
    // playable screen and nowhere else.
    expect(find.byType(LoginScreen), findsNothing);
    // ⚠️ ASSERTED ON THE CONST, NOT ON ITS CURRENT STRING. kAppDisplayName holds
    // placeholder copy under a live TODO(amit), so hard-coding 'Killer Sudoku'
    // here would couple this test to a product decision that has not been made.
    // Through the const it keeps passing when the name changes, and still fails
    // if the wordmark stops rendering. ⚠️ IT IS THE SELECTION HEADER'S WORDMARK
    // NOW, NOT THE LOGIN SCREEN'S — both render it, so the line survives the
    // inversion unchanged while its SUBJECT moved.
    expect(find.text(kAppDisplayName), findsOneWidget);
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
