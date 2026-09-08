// The settings screen — the load seam, the five rows, the write-through, and
// the dropdown's range.
//
// ⛔ FRESH COVERAGE, NOT A PORT. Splendid has no settings-screen test at all —
// its whole app-level suite is `persisted_game_state_test.dart`,
// `puzzle_pool_test.dart` and `widget_test.dart` — so nothing here mirrors an
// existing shape the way `selection_screen_test.dart` mirrors its source.
//
// ⭐ NO INJECTION SEAM, AND NONE IS WANTED. `GameSettingsStore` constructs
// `SharedPreferences.getInstance()` internally (its own header records why),
// so `setMockInitialValues` is the whole test harness — it gives a test full
// control of the stored bytes, and it is what
// `selection_screen_test.dart`'s file-level `setUp` already relies on.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_theme.dart';
import 'package:killer_app/auth/feature_gate.dart';
import 'package:killer_app/iap/iap_service.dart';
import 'package:killer_app/screens/rules_screen.dart';
import 'package:killer_app/screens/settings_screen.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_scope.dart';

/// The screen under a themed MaterialApp — `selection_screen_test.dart`'s
/// `host()` shape, minus the loader it has no use for.
///
/// ⛔ `accountEmail` IS PASSED EXPLICITLY, NEVER DEFAULTED, for the same reason
/// every mount in this suite passes a scope: omitting it makes the screen
/// resolve the identity through `AuthService`, which reads
/// `FirebaseAuth.instance` and throws with no Firebase app. It is not a
/// harmless fallback.
Widget host() => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: const SettingsScreen(accountEmail: kTestAccountEmail),
    );

/// The IN-GAME mount: the flag set, and a reset callback supplied.
///
/// ⛔ THE TWO ARE PASSED SEPARATELY BECAUSE THE SCREEN TREATS THEM SEPARATELY —
/// `inGame` locks the budgets, `onResetGame` is what makes the CURRENT GAME
/// section exist. [onReset] is nullable here precisely so a test can set the
/// flag WITHOUT the callback and prove the section is gated on the callback
/// rather than on the flag.
Widget hostInGame({VoidCallback? onReset}) => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: SettingsScreen(
        accountEmail: kTestAccountEmail,
        inGame: true,
        onResetGame: onReset,
      ),
    );

/// The mount that DRIVES THE UMP PRIVACY-OPTIONS SEAM (M1).
///
/// ⛔ [status] IS THE VALUE THE FAKE RETURNS, AND NULL IS ONE OF ITS THREE REAL
/// INPUTS — not "no fake". A seam that took a nullable STATUS instead of a
/// load FUNCTION could not express this: null-the-parameter would mean "resolve
/// through the real plugin", the way `accountEmail` overloads its own null, and
/// the unresolved case would be untestable. Here the closure is always
/// supplied, so the plugin is never reached, and null is a value it returns.
Widget hostWithConsentStatus(PrivacyOptionsRequirementStatus? status) =>
    MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: SettingsScreen(
        accountEmail: kTestAccountEmail,
        privacyOptionsStatusLoad: () async => status,
      ),
    );

/// Pumps [widget] on the same tall surface [pumpSettings] uses.
///
/// ⚠️ IT DUPLICATES `pumpSettings`' VIEW SETUP RATHER THAN PARAMETERISING IT,
/// because that helper's doc comment carries the measured height and its
/// reasoning; threading a widget argument through it would put two callers on
/// one comment that describes one of them.
Future<void> pumpHost(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(400, 2300);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

/// Pumps the screen on a surface TALL ENOUGH TO LAY OUT THE WHOLE LIST.
///
/// ⛔ REQUIRED SINCE THE APPEARANCE RUNG, AND NOT A CONVENIENCE. The body is a
/// `ListView`, which builds lazily: with APPEARANCE and a 12-cell WALLPAPER
/// grid above them, the GAMEPLAY rows fall outside the default 800pt viewport
/// and are NEVER CONSTRUCTED — `find.text('Timer')` then matches nothing, which
/// reads as a missing row rather than an unbuilt one.
///
/// ⚠️ A TALL SURFACE RATHER THAN SCROLLING, DELIBERATELY. Scrolling to the
/// gameplay rows DISPOSES the appearance rows above them, so no single scrolled
/// frame can assert both ends of the list — which is exactly what the
/// section-order test needs to do.
///
/// ⛔ THE HEIGHT IS MEASURED, NOT ESTIMATED, AND IT WAS RAISED FROM 1600 AT D1
/// BECAUSE AN ESTIMATE HAD ALREADY BEEN WRONG ONCE. Laid out on an over-tall
/// surface, the list's rows sit at (top → bottom, logical px): APPEARANCE
/// header 128, GAMEPLAY header 990.7, ACCOUNT header 1497.7, Email row 1537.7,
/// `Log out` 1592.7, and the `Delete Account` TILE 1633.7 → **1687.7**, plus the
/// list's 8px trailing padding — so the content ends at ~1696. **At 1600 the
/// delete row was never CONSTRUCTED**, and `find.text('Delete Account')` matched
/// nothing while `Log out` still passed: the cut fell between two adjacent rows,
/// which reads as a missing tile rather than an unbuilt one.
///
/// ⭐ AND IT WAS RAISED AGAIN AT H3, WHICH IS THIS COMMENT'S OWN INSTRUCTION
/// BEING FOLLOWED RATHER THAN A NEW POLICY. The PRIVACY section put the consent
/// `Switch` at **1881.7 → 1929.7**, so content ends at ~1938 — past 1900. ⛔ AND
/// THE SYMPTOM WAS NOT AN UNBUILT ROW THIS TIME: the row was CONSTRUCTED (the
/// 250px `cacheExtent` reaches past the viewport), `find.text` matched it, and
/// the render assertions passed — but the switch's CENTRE sat at ~1905.7,
/// outside the view, so `tester.tap` hit nothing and the two tap tests failed on
/// a value that had never changed. **Found is not tappable**, and a render-only
/// assertion cannot tell the difference.
///
/// ⚠️ THE IN-GAME MOUNT IS THE BINDING ONE, NOT THIS DEFAULT MOUNT. With
/// CURRENT GAME present the same switch sits at **2041.7 → 2089.7**, so that
/// content ends at ~2098; `pumpHost` shares this surface and is what mounts it.
/// Both numbers are measured, on an over-tall surface, not estimated — an
/// estimate has now been wrong here TWICE (by ~420px at D1, by ~124px at H3).
///
/// ⚠️ 2300 IS DELIBERATELY OVER-PROVISIONED — ~200px of headroom over the
/// measured 2098, the same posture 1900 took over 1696. **Re-measure rather than
/// nudge** if a section is ever added: the failure modes are a row that is never
/// constructed, and a row that is constructed but sits outside the tappable
/// viewport.
Future<void> pumpSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 2300);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(host());
  await tester.pumpAndSettle();
}

/// The `Switch` belonging to the row labelled [label].
///
/// ⚠️ BY ITS ROW, NOT BY INDEX. FOUR switches render as of H3 — this read
/// "Three", and the PRIVACY row is the fourth — and an index would encode their
/// order a second time, silently selecting the wrong one the day a row is
/// inserted above. ⭐ THAT HAZARD IS NOT HYPOTHETICAL: H3 inserted a row and
/// this helper needed no change at all, which is the property the by-row lookup
/// was chosen for. Every `_SwitchTile` is one `Row` holding the label and the
/// `Switch`, so the label's own row is the unambiguous handle.
Finder switchFor(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
      matching: find.byType(Switch),
    );

/// A test-only [IapService] that records dispatches.
///
/// ⛔ A TEST-LOCAL SUBCLASS, DELIBERATELY NOT A CHANGE TO `FakeIapService`.
/// That class's inertness is load-bearing for bar I5 — it is what makes every
/// path that never runs `main()` reach no store — so recording belongs here,
/// where only the tests that opt into it are affected.
class _RecordingIapService implements IapService {
  int buyCount = 0;
  int restoreCount = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> buyRemoveAds() async {
    buyCount++;
  }

  @override
  Future<void> restorePurchases() async {
    restoreCount++;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // ⛔ BOTH NOTIFIERS ARE MODULE-LEVEL GLOBALS AND THE APPEARANCE ROWS WRITE
    // THEM DIRECTLY, so a test that leaves one set reads as a bug in the next.
    // `main_restore_test.dart` resets the same pair for the same reason.
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
    // ⛔ THE WALLPAPER PICKER IS NOW GATED, SO THE DEFAULT FOR THIS FILE IS THE
    // STATE IN WHICH IT RENDERS AT ALL. Under `flutter_test` the real resolver
    // answers `guest` for every test, which would replace the grid with the
    // locked row and fail every S4 wallpaper assertion — on the GATE rather
    // than on the write-through those tests are about.
    //
    // ⚠️ THE GATE'S OWN BEHAVIOUR IS ASSERTED IN S9 BELOW, which overrides this
    // per test. Pinning it open here does not leave it uncovered.
    debugFeatureAccessOverride = () => FeatureAccess.allowed;
  });

  tearDown(() {
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
    debugFeatureAccessOverride = null;
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S1 — what renders
  // ══════════════════════════════════════════════════════════════════════════
  group('S1 — the gameplay rows', () {
    testWidgets('all eight render, and nothing from the excluded sections',
        (tester) async {
      await pumpSettings(tester);

      expect(find.text('GAMEPLAY'), findsOneWidget);
      expect(find.text('Number of hints'), findsOneWidget);
      expect(find.text('Number of mistakes allowed'), findsOneWidget);
      expect(find.text('Error highlighting'), findsOneWidget);
      expect(find.text('Timer'), findsOneWidget);
      expect(find.text('Same-number highlighting'), findsOneWidget);

      // ⭐ THE APPEARANCE HALF, LIVE AS OF THE APPEARANCE RUNG. These three
      // assertions were `findsNothing` until this rung and are inverted here
      // rather than deleted, because their absence was the claim the rung
      // falsified.
      expect(find.text('APPEARANCE'), findsOneWidget);
      expect(find.text('Dark Mode'), findsOneWidget);
      expect(find.text('WALLPAPER'), findsOneWidget);

      // ⛔ THE REMAINING ABSENCE IS ASSERTED, NOT ASSUMED. `soundEnabled` is the
      // one field `GameSettings` deliberately lacks, so the row Splendid ships
      // is still dropped here. A copy-adapt that brought it over would look
      // finished and do nothing.
      expect(find.text('Sound & vibration'), findsNothing);

      // ⭐ THE HELP SECTION, LIVE AS OF P3, AND IT SITS FIRST. The rules screen
      // is reached from here rather than from a third selection-header button:
      // that button would drop the wordmark to 9.8pt on a 320pt viewport,
      // measured.
      expect(find.text('HELP'), findsOneWidget);
      expect(find.text('How to play'), findsOneWidget);

      // ⭐ THE ACCOUNT HALF, LIVE AS OF A6 — INVERTED RATHER THAN DELETED, the
      // same treatment the three APPEARANCE assertions above got when their
      // rung shipped. This line read `findsNothing` under the reason "Killer
      // has no auth to hang an ACCOUNT section off"; auth landed at A1 to A5
      // and A6 hung the section. **The absence WAS the claim, so the
      // falsification is the thing worth keeping visible.**
      //
      // ⭐ AND `Delete Account` IS NOW ASSERTED PRESENT (D1). This block read
      // "⏸ `Delete Account` IS DELIBERATELY NOT ASSERTED PRESENT. It is held
      // pending a product decision, so its absence is an open item rather than
      // a property to pin: asserting `findsNothing` would freeze a state nobody
      // has chosen to keep." The decision was made and the row shipped, so the
      // open item becomes a pinned property — the same inversion the ACCOUNT
      // and APPEARANCE assertions above each got when their rung landed.
      expect(find.text('ACCOUNT'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      expect(find.text('Delete Account'), findsOneWidget);
      expect(find.text(kTestAccountEmail), findsOneWidget);

      // ⭐ THE PRIVACY SECTION, LIVE AS OF H3 — and it is what took this test's
      // count from seven rows to eight. The slot was previously assigned whole
      // to the monetisation chunk; H3 took the telemetry half of it, and this
      // inventory is where that has to show up or the count above is a claim
      // about a list that no longer matches.
      expect(find.text('PRIVACY'), findsOneWidget);
      expect(find.text('Share usage data'), findsOneWidget);

      // ⛔ THE `inGame` NOTICE IS ABSENT ON THE DEFAULT MOUNT, AND THIS
      // ASSERTION IS KEPT RATHER THAN FLIPPED. It read as "there is no mid-game
      // entry point here, so the dropdowns are live and the sentence has
      // nothing to say"; P4a gave the flag two values, so the sentence is now
      // conditional rather than absent. **This mount is the `inGame: false`
      // half** — S8 below asserts the other one, and both are real.
      expect(find.text('Finish or abandon your game to change these.'),
          findsNothing);

      // ⚠️ AND SO IS THE RESET ROW, for the same reason: no callback is passed
      // here, so there is no game to reset.
      expect(find.text('CURRENT GAME'), findsNothing);
      expect(find.text('Reset current game'), findsNothing);
    });

    testWidgets('the spinner covers the load, then gives way to the rows',
        (tester) async {
      // ⛔ NOT `pumpSettings`, AND THE DIFFERENCE IS THE WHOLE TEST. That helper
      // ends in `pumpAndSettle`, which would resolve the store and destroy the
      // one frame this test exists to observe. Only the SURFACE is borrowed
      // from it — the pump structure below is the subject.
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // ⚠️ `pumpWidget` ALONE, DELIBERATELY NOT SETTLED. The store's future
      // cannot have completed AND been rebuilt into the tree within the single
      // frame `pumpWidget` runs, so this observes the null state
      // deterministically rather than racing it.
      await tester.pumpWidget(host());

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Number of hints'), findsNothing);

      // ⭐ THE APPBAR IS PRESENT IN BOTH STATES — the reason `_appBar` is a
      // helper rather than two inline bars. A screen that grew its bar a frame
      // later would jump.
      expect(find.text('Settings'), findsOneWidget);

      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Number of hints'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S2 — the write path
  // ══════════════════════════════════════════════════════════════════════════
  group('S2 — toggling a switch', () {
    testWidgets('⭐ round-trips through the store, not just through setState',
        (tester) async {
      await pumpSettings(tester);

      // Seeded empty, so this is `defaultTimerVisible`.
      expect(tester.widget<Switch>(switchFor('Timer')).value,
          GameSettings.defaultTimerVisible);

      await tester.tap(switchFor('Timer'));
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(switchFor('Timer')).value,
          !GameSettings.defaultTimerVisible);

      // ⛔ A FRESH STORE, WHICH IS THE WHOLE ASSERTION. The rebuilt `Switch`
      // above proves only that `setState` ran; a screen that updated its own
      // field and never called `save` would pass it. Reading back through a
      // separately constructed `GameSettingsStore` is what reaches the bytes —
      // and it works precisely because that store is stateless and
      // construct-and-discard, which is the same property that lets
      // `SelectionScreen._onPlay` see this write on the next tap.
      final stored = await GameSettingsStore().load();
      expect(stored.timerVisible, !GameSettings.defaultTimerVisible);

      // ⚠️ THE OTHER FOUR MUST BE UNTOUCHED. `save` writes all five keys on
      // every change, so a `copyWith` that dropped or crossed a field would
      // persist a wrong value for a setting the player never touched — and
      // nothing in the toggled field's own assertion could see it.
      expect(stored.showErrors, GameSettings.defaultShowErrors);
      expect(stored.sameNumberHighlight, GameSettings.defaultSameNumberHighlight);
      expect(stored.mistakeLimit, GameSettings.defaultBudget);
      expect(stored.hintBudget, GameSettings.defaultBudget);
    });

    testWidgets('a stored non-default value is what renders', (tester) async {
      // ⚠️ SEEDED BEFORE `pumpWidget` — `setMockInitialValues` nulls the
      // package's cached instance, so seeding after the screen had read would
      // be testing a different thing. `selection_screen_test.dart`'s T11 draws
      // the same line.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyShowErrors: !GameSettings.defaultShowErrors,
      });

      await pumpSettings(tester);

      expect(tester.widget<Switch>(switchFor('Error highlighting')).value,
          !GameSettings.defaultShowErrors);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S4 — the appearance rows, and the TWO WRITES each of them makes
  //
  // ⛔ EVERY TEST HERE ASSERTS THE PAIR, AND THAT IS THE POINT OF THE GROUP.
  // Option B has each `onChanged` write the store AND assign the notifier, and
  // the two do different jobs: the store makes the choice survive a relaunch,
  // the notifier applies it to the LIVE app. A row that did only one would look
  // completely correct — the switch moves either way — and would either forget
  // the choice on relaunch or fail to apply it until one. **A test asserting
  // one write half-covers exactly that bug**, so neither assertion may be
  // dropped as redundant.
  // ══════════════════════════════════════════════════════════════════════════
  group('S4 — the appearance rows write twice', () {
    testWidgets('⭐ Dark Mode writes the STORE and the NOTIFIER', (tester) async {
      // ⛔ SEEDED EXPLICITLY SO THE TAP IS AN off -> on TRANSITION, WHICH IS
      // WHAT THIS TEST IS ABOUT. It relied on the file-level `setUp`'s empty
      // prefs, which USED to mean the switch rendered off because
      // `defaultDarkMode` was false. That default is now TRUE, so an unseeded
      // pump renders the switch ON and the same tap turns dark OFF — the test
      // would then assert the store holds `true` right after writing `false`.
      //
      // ⭐ THE SEED IS ALSO THE REAL FIX RATHER THAN A PATCH: the transition
      // under test must not be a silent function of a product default that is
      // free to change. Its sibling below already seeds in the opposite
      // direction for exactly this reason; this brings the pair into line.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyDarkMode: false,
      });
      await pumpSettings(tester);

      expect(themeModeNotifier.value, ThemeMode.light);

      await tester.tap(switchFor('Dark Mode'));
      await tester.pumpAndSettle();

      // ⛔ BOTH, NOT EITHER.
      expect((await GameSettingsStore().load()).darkMode, isTrue,
          reason: 'the store write is what survives a relaunch');
      expect(themeModeNotifier.value, ThemeMode.dark,
          reason: 'the notifier write is what applies it to the live app');
    });

    testWidgets('⭐ and toggling BACK writes both again', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyDarkMode: true,
      });
      await pumpSettings(tester);

      expect(themeModeNotifier.value, ThemeMode.light,
          reason: 'the screen does not restore — that is main()\'s job');

      await tester.tap(switchFor('Dark Mode'));
      await tester.pumpAndSettle();

      // ⚠️ THE REVERSE TRANSITION IS ITS OWN TEST because a one-way write —
      // setting dark but never clearing it — passes the test above.
      expect((await GameSettingsStore().load()).darkMode, isFalse);
      expect(themeModeNotifier.value, ThemeMode.light);
    });

    testWidgets('⭐ a thumbnail writes the STORE and the NOTIFIER',
        (tester) async {
      await pumpSettings(tester);

      await tester.tap(find.text('Starry Lake'));
      await tester.pumpAndSettle();

      expect((await GameSettingsStore().load()).wallpaper, 'starry_lake',
          reason: 'the STORAGE KEY is what persists, never the enum');
      expect(appWallpaperNotifier.value, AppWallpaper.starryLake);
    });

    testWidgets('⭐ None is a cell, and it turns the wallpaper OFF',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyWallpaper: 'starry_lake',
      });
      appWallpaperNotifier.value = AppWallpaper.starryLake;
      await pumpSettings(tester);

      // ⛔ WITHOUT THIS THE PICKER IS ONE-WAY. `none` renders as a tappable
      // cell rather than an absence precisely so a player can get back to a
      // plain background, and a grid built from anything narrower than
      // `AppWallpaper.values` would strand them.
      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();

      expect((await GameSettingsStore().load()).wallpaper, 'none');
      expect(appWallpaperNotifier.value, AppWallpaper.none);
    });

    testWidgets('the grid offers every wallpaper, none included',
        (tester) async {
      await pumpSettings(tester);

      // ⚠️ COUNTED THROUGH THE RENDERED CELLS, NOT THE WIDGET TYPE:
      // `_WallpaperThumbnail` is library-private and a test file is a different
      // library. The 11 image cells plus the one `none` icon cell must total
      // `AppWallpaper.values.length`, so a picker that dropped a value fails.
      final images = find.byType(Image).evaluate().length;
      final noneCell =
          find.byIcon(Icons.not_interested_rounded).evaluate().length;

      expect(noneCell, 1);
      expect(images + noneCell, AppWallpaper.values.length);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S5 — the budget menu's opacity under a wallpaper
  //
  // ⛔ ITS OWN GROUP, NOT S4's. S4 is about the APPEARANCE ROWS and the two
  // writes each makes. These two are about a GAMEPLAY row whose menu surface
  // happens to react to appearance state — a different subject that would be
  // invisible filed under "the appearance rows write twice".
  //
  // ⛔ WHY IT EXISTS: `dropdownColor` was DELETED once, on the then-true ground
  // that no wallpaper could ever be active. The appearance rung made that false
  // and the deletion shipped a see-through menu. **Nothing failed.** These
  // assertions are the thing that would have failed.
  //
  // ⚠️ WHAT THEY DO NOT PROVE: the harness pumps a plain light `ThemeData`, not
  // `AppTheme.wallpaper`, so no test here observes the 0x26-alpha surfaces or
  // the rendered opacity. **They pin the WIRING — that the notifier reaches the
  // property — and the opacity itself stays a device check.**
  // ══════════════════════════════════════════════════════════════════════════
  group('S5 — the budget menu under a wallpaper', () {
    /// The inner [DropdownButton] the form field builds.
    ///
    /// ⚠️ READ OFF THE INNER BUTTON, NOT THE FORM FIELD.
    /// `DropdownButtonFormField` takes `dropdownColor` as a constructor
    /// parameter and hands it down; the value is a public field on the
    /// `DropdownButton` it builds, which is where it can actually be read.
    DropdownButton<int> innerButton(WidgetTester tester) =>
        tester.widget<DropdownButton<int>>(
          find.byType(DropdownButton<int>).first,
        );

    testWidgets('⭐ an active wallpaper gives the menu an OPAQUE colour',
        (tester) async {
      appWallpaperNotifier.value = AppWallpaper.starryLake;
      await pumpSettings(tester);

      final color = innerButton(tester).dropdownColor;

      expect(color, isNotNull,
          reason: 'a null colour makes the menu inherit the theme surface, '
              'which is 0x26-alpha under AppTheme.wallpaper');
      // ⛔ AND FULLY OPAQUE — the whole point. A colour that is merely non-null
      // but translucent would satisfy the assertion above and still ship the
      // bug.
      expect(color!.a, 1.0);
    });

    testWidgets('⛔ and no wallpaper leaves it to the theme', (tester) async {
      // The seed value, restated so the test does not depend on `setUp`'s
      // ordering to express its own precondition.
      appWallpaperNotifier.value = AppWallpaper.none;
      await pumpSettings(tester);

      expect(innerButton(tester).dropdownColor, isNull,
          reason: 'light and dark themes supply an opaque surface already; '
              'pinning a constant here would override both');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S3 — the dropdown's range
  // ══════════════════════════════════════════════════════════════════════════
  group('S3 — the budget dropdown', () {
    testWidgets('⭐ offers exactly minBudget..maxBudget, and neither neighbour',
        (tester) async {
      // ⚠️ STATED SO THE TEST SAYS WHICH RANGE IT IS EXERCISING. Every
      // assertion below is written against the constants, so it tracks a future
      // range change rather than pinning today's; this one line is what records
      // what today's is.
      expect(GameSettings.minBudget, 3);
      expect(GameSettings.maxBudget, 6);

      await pumpSettings(tester);

      // The hints dropdown — first of the two, matching the row order.
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();

      for (var n = GameSettings.minBudget; n <= GameSettings.maxBudget; n++) {
        expect(find.text('$n'), findsWidgets,
            reason: '$n is inside the store\'s range and must be offered');
      }

      // ⛔ THE BOUNDARY CLAUSES ARE WHAT MAKE THIS MORE THAN A SMOKE TEST. The
      // membership loop above passes for any menu that is a SUPERSET of the
      // range; only the absence of the two neighbours says the dropdown cannot
      // offer a value `GameSettingsStore._budget` would clamp away — which is
      // the property the derived-from-constants option list exists for.
      expect(find.text('${GameSettings.minBudget - 1}'), findsNothing);
      expect(find.text('${GameSettings.maxBudget + 1}'), findsNothing);
    });

    testWidgets('picking a value writes it through', (tester) async {
      await pumpSettings(tester);

      expect((await GameSettingsStore().load()).hintBudget,
          GameSettings.defaultBudget);

      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();

      // `maxBudget` differs from the default, so no field can pass by
      // coincidence.
      await tester.tap(find.text('${GameSettings.maxBudget}').last);
      await tester.pumpAndSettle();

      final stored = await GameSettingsStore().load();
      expect(stored.hintBudget, GameSettings.maxBudget);

      // ⛔ THE SIBLING BUDGET IS UNTOUCHED — the two dropdowns write different
      // fields through one `_update`, and crossing them is the mistake this
      // catches.
      expect(stored.mistakeLimit, GameSettings.defaultBudget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S6 — the delete flow (D1)
  //
  // ⛔ THIS GROUP COVERS THE TWO CONFIRMATIONS AND NOTHING BEYOND THEM, AND THE
  // CEILING IS STRUCTURAL RATHER THAN A GAP TO CLOSE LATER. `_deleteAccount`
  // reaches `AuthService().currentUser` the moment the re-auth dialog pops
  // true, and `FirebaseAuth.instance` throws with no Firebase app — the same
  // seam every mount in this suite threads a scope and an email around. So:
  //
  //   TESTABLE      the tile; the typed-DELETE gate; cancelling either dialog;
  //                 the hand-off from the first dialog to the second.
  //   NOT TESTABLE  the uid capture, the doc-before-Auth delete order, the two
  //                 local clears, the SnackBar branch and the `popUntil`.
  //
  // ⚠️ THE UNTESTABLE HALF IS VERIFIED BY INSPECTION ONLY, AND A GREEN SUITE
  // MUST NOT BE READ AS COVERING IT. **Mocking a path to a fake pass here would
  // be worse than leaving it uncovered**, because it would exercise the mock's
  // ordering rather than the screen's.
  // ══════════════════════════════════════════════════════════════════════════
  group('S6 — the delete flow', () {
    /// The typed dialog's `Delete` button — exact-text, so it cannot collide
    /// with the `Delete Account` tile or the re-auth dialog's `Delete account`.
    Finder deleteButton() => find.widgetWithText(TextButton, 'Delete');

    /// The one `TextField` inside the open dialog. Scoped to the `AlertDialog`
    /// so a future field elsewhere on the screen cannot silently be typed into
    /// instead.
    Finder dialogField() => find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );

    Future<void> openTypedDialog(WidgetTester tester) async {
      await pumpSettings(tester);
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();
    }

    testWidgets('the tile opens the typed confirmation, naming BOTH apps',
        (tester) async {
      await openTypedDialog(tester);

      expect(find.text('Delete account?'), findsOneWidget);
      expect(find.text('Type DELETE to confirm.'), findsOneWidget);

      // ⭐ THE COPY IS THE PRODUCT DECISION, SO IT IS ASSERTED RATHER THAN LEFT
      // TO REVIEW. Splendid's dialog promises "your account and profile"; the
      // account here is shared, and a player deleting it in this app loses
      // Splendid too. If that sentence is ever softened back to the port
      // source's, this fails — which is the point.
      expect(
        find.textContaining(
            'This permanently deletes your account with The Golden Girl, LLC.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('removes your access to both apps'),
        findsOneWidget,
      );
      expect(find.textContaining('Splendid Sudoku'), findsOneWidget);

      // ⭐ THE ENTITY GUARD IS INVERTED — IT FORBADE THIS NAME AND NOW REQUIRES
      // IT. It read `expect(find.textContaining('Golden Girl'), findsNothing)`
      // under the reason: "the published name that would replace it is an OPEN
      // ITEM: CLAUDE.md records an unresolved contradiction between 'The Golden
      // Girl, LLC' and 'Splendid Films Incorporated'. **This fails the moment
      // either name is dropped into user-facing copy ahead of that decision.**"
      // ⛔ **THE DECISION LANDED**: The Golden Girl, LLC is confirmed (both
      // store accounts created under it, witnessed), the spec-sheet name is the
      // stale half, and the live web deletion page names it. So the assertion
      // flips rather than being deleted — **the guard's job did not change, only
      // which side of it is correct.**
      //
      // ⚠️ IT PINS THE EXACT STRING, PUNCTUATION INCLUDED, because a legal
      // entity is not a phrase to paraphrase: "Golden Girl LLC" without the
      // comma is a different rendering of a real company's name.
      expect(find.textContaining('The Golden Girl, LLC'), findsOneWidget);

      // ⛔ AND THE SARUS GUARD STANDS UNCHANGED. That half never lapsed: Sarus
      // is the INTERNAL entity, has never been player-facing, and no
      // confirmation makes it copy. **Do not read the flip above as licence to
      // relax this one** — they were written together and resolved apart.
      expect(find.textContaining('Sarus'), findsNothing);
    });

    testWidgets('⭐ Delete is DISABLED until DELETE is typed exactly',
        (tester) async {
      await openTypedDialog(tester);

      expect(tester.widget<TextButton>(deleteButton()).onPressed, isNull,
          reason: 'the destructive button must not be armed on open');

      await tester.enterText(dialogField(), 'DELETE');
      await tester.pumpAndSettle();

      expect(tester.widget<TextButton>(deleteButton()).onPressed, isNotNull);
    });

    testWidgets('⛔ and near-misses do NOT arm it', (tester) async {
      await openTypedDialog(tester);

      // Lowercase is the one a `textCapitalization` reader would expect to
      // pass: that flag sets the keyboard's shift state, not the match rule.
      for (final typed in const ['delete', 'Delete', 'DELET', 'DELETE ']) {
        await tester.enterText(dialogField(), typed);
        await tester.pumpAndSettle();
        expect(tester.widget<TextButton>(deleteButton()).onPressed, isNull,
            reason: '"$typed" is not DELETE and must leave the button off');
      }
    });

    testWidgets('Cancel closes it and starts nothing', (tester) async {
      await openTypedDialog(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      // ⛔ THE SECOND DIALOG MUST NOT HAVE BEEN REACHED. `confirmed != true`
      // returns before it, and a screen still sitting on the settings list is
      // the whole assertion.
      expect(find.text('Confirm your password'), findsNothing);
      expect(find.text('Delete Account'), findsOneWidget);
    });

    testWidgets('⭐ confirming hands off to the password dialog',
        (tester) async {
      await openTypedDialog(tester);

      await tester.enterText(dialogField(), 'DELETE');
      await tester.pumpAndSettle();
      await tester.tap(deleteButton());
      await tester.pumpAndSettle();

      expect(find.text('Delete account?'), findsNothing);
      expect(find.text('Confirm your password'), findsOneWidget);
      expect(
        find.text(
            'For your security, re-enter your password to delete your account.'),
        findsOneWidget,
      );

      // ⛔ NOT SUBMITTED, AND DELIBERATELY SO — `_submit` calls
      // `AuthService().reauthenticate`, which reaches `FirebaseAuth.instance`
      // and throws here. Everything past this point is inspection-only; see the
      // group header.
      expect(
        tester
            .widget<TextButton>(
                find.widgetWithText(TextButton, 'Delete account'))
            .onPressed,
        isNull,
        reason: 'an empty password must leave submit disabled',
      );

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      // Cancelling the re-auth pops null, so the orchestrator returns before it
      // resolves an identity — the screen is simply still here.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Delete Account'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S7 — the rules route (P3)
  //
  // ⛔ IT ASSERTS THE KILLER COPY, NOT MERELY THAT A RULES SCREEN MOUNTED. A
  // test that only checked the route would pass against Splendid's screen ported
  // verbatim — which is the one outcome this rung exists to prevent, since that
  // copy describes classic Sudoku and makes three claims that are false here.
  // So the assertions are the two CAGE sentences and the absence of the deleted
  // promises.
  // ══════════════════════════════════════════════════════════════════════════
  group('S7 — the rules route', () {
    Future<void> openRules(WidgetTester tester) async {
      await pumpSettings(tester);
      await tester.tap(find.text('How to play'));
      await tester.pumpAndSettle();
    }

    testWidgets('⭐ the row pushes the rules screen', (tester) async {
      await openRules(tester);

      expect(find.byType(RulesScreen), findsOneWidget);
      // The AppBar title. `findsWidgets` rather than `findsOneWidget` because
      // the settings row beneath the pushed route carries the same string.
      expect(find.text('How to play'), findsWidgets);
      expect(find.text('The goal'), findsOneWidget);
      expect(find.text('Cages'), findsOneWidget);
    });

    testWidgets('⭐ the conflict copy carries BOTH cage channels',
        (tester) async {
      await openRules(tester);

      // ⛔ CAGE_BOARD_DESIGN.md §5.3's FIRST HALF — Splendid's sentence widened
      // by exactly one word. If this reverts to "row, column, or box" the copy
      // is describing classic Sudoku again.
      expect(
        find.textContaining('same row, column, box, or cage'),
        findsOneWidget,
      );

      // ⛔ §5.3's SECOND HALF, which has no Splendid analogue: the BORDER
      // channel, and both of the two cases it fires on.
      expect(find.textContaining('add up to more than its target'),
          findsOneWidget);
      expect(find.textContaining('full but its'), findsOneWidget);

      // ⛔ AND THE DELIBERATE ABSENCE, PINNED AS A PROPERTY. §5.3 names this as
      // the failure mode: the app does NOT flag a cage that merely can no
      // longer reach its target, so copy implying it would be a promise the
      // code does not keep. A well-meaning edit "completing" the section is
      // exactly what this catches.
      expect(find.textContaining('can no longer reach'), findsNothing);
      expect(find.textContaining('impossible'), findsNothing);
    });

    testWidgets("⛔ and it does not carry Splendid's false claims",
        (tester) async {
      await openRules(tester);

      // No sound toggle and no haptics exist in this app.
      expect(find.textContaining('mute sound and vibration'), findsNothing);
      // Most Killer puzzles ship givens-free, so bold givens are not the rule.
      expect(find.textContaining('printed in bold'), findsNothing);
      // The replacement claim IS asserted, so this is not merely an absence.
      expect(find.textContaining('most puzzles start with an empty'),
          findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S8 — the in-game surface (P4a)
  //
  // ⛔ NOTHING PASSES `inGame: true` IN PRODUCTION YET — P4b adds the game
  // screen's gear. These tests drive the parameters directly, which is what
  // makes this commit reviewable on its own: the machinery is proven before the
  // caller exists, rather than landing untested alongside it.
  // ══════════════════════════════════════════════════════════════════════════
  group('S8 — the in-game surface', () {
    /// The dropdown belonging to the row labelled [label].
    ///
    /// ⚠️ BY ITS ROW, NOT BY INDEX — `switchFor`'s rule, for the same reason:
    /// two dropdowns render and an index would encode their order a second
    /// time.
    DropdownButtonFormField<int> dropdownFor(
      WidgetTester tester,
      String label,
    ) =>
        tester.widget<DropdownButtonFormField<int>>(
          find.descendant(
            of: find.ancestor(
              of: find.text(label),
              matching: find.byType(Row),
            ),
            matching: find.byType(DropdownButtonFormField<int>),
          ),
        );

    testWidgets('⭐ in-game FREEZES both budgets and says why', (tester) async {
      await pumpHost(tester, hostInGame());

      // ⛔ THE ASSERTION IS `onChanged == null`, WHICH IS THE MECHANISM ITSELF.
      // Material derives the entire disabled appearance from a null callback,
      // so this cannot pass while the control still writes — which asserting a
      // colour would allow.
      expect(dropdownFor(tester, 'Number of hints').onChanged, isNull,
          reason: 'the hint budget cannot change mid-game');
      expect(
          dropdownFor(tester, 'Number of mistakes allowed').onChanged, isNull,
          reason: 'the mistake limit cannot change mid-game');

      expect(find.text('Finish or abandon your game to change these.'),
          findsOneWidget,
          reason: 'the notice is what makes the grey legible');
    });

    testWidgets('⛔ and between games they stay live', (tester) async {
      await pumpSettings(tester);

      expect(dropdownFor(tester, 'Number of hints').onChanged, isNotNull);
      expect(
          dropdownFor(tester, 'Number of mistakes allowed').onChanged,
          isNotNull);
    });

    testWidgets('⭐ the CURRENT GAME section is gated on the CALLBACK',
        (tester) async {
      // The flag WITHOUT the callback: the budgets freeze, and the reset row
      // must still not appear. A section gated on `inGame` would fail here.
      await pumpHost(tester, hostInGame());

      expect(find.text('Finish or abandon your game to change these.'),
          findsOneWidget,
          reason: 'precondition: this really is the in-game mount');
      expect(find.text('CURRENT GAME'), findsNothing);
      expect(find.text('Reset current game'), findsNothing);
    });

    testWidgets('a callback renders the section', (tester) async {
      await pumpHost(tester, hostInGame(onReset: () {}));

      expect(find.text('CURRENT GAME'), findsOneWidget);
      expect(find.text('Reset current game'), findsOneWidget);
    });

    testWidgets('⭐ the confirm names the best-time consequence',
        (tester) async {
      await pumpHost(tester, hostInGame(onReset: () {}));
      await tester.tap(find.text('Reset current game'));
      await tester.pumpAndSettle();

      expect(find.text('Reset this puzzle?'), findsOneWidget);
      // ⛔ THE PRODUCT DECISION, PINNED. A reset run can never set a record —
      // Killer diverges from the port source here — so the player must be told
      // before confirming, not after resetting. Softening this copy back to
      // Splendid's "your progress will be lost" fails here.
      expect(find.textContaining('can no longer set a best time'),
          findsOneWidget);
    });

    testWidgets('⛔ Cancel does NOT reset', (tester) async {
      var called = 0;
      await pumpHost(tester, hostInGame(onReset: () => called++));

      await tester.tap(find.text('Reset current game'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(called, 0, reason: 'cancelling must not touch the board');
      expect(find.byType(AlertDialog), findsNothing);
      // Still on settings — the screen is only popped on confirm.
      expect(find.text('Reset current game'), findsOneWidget);
    });

    testWidgets('⭐ confirming calls back, and pops settings first',
        (tester) async {
      var called = 0;
      await pumpHost(tester, hostInGame(onReset: () => called++));

      await tester.tap(find.text('Reset current game'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Reset'));
      await tester.pumpAndSettle();

      expect(called, 1, reason: 'confirm runs the reset exactly once');
      // ⛔ THE POP IS PART OF THE CONTRACT, NOT INCIDENTAL: the reset acts on
      // the screen UNDERNEATH, so leaving settings up would strand the player
      // on a dead page over a board that silently changed. With nothing pushed
      // beneath this mount the pop empties the route, so the settings content
      // is gone.
      expect(find.text('Reset current game'), findsNothing);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S-H3 — the PRIVACY section and the telemetry-consent row
  // ══════════════════════════════════════════════════════════════════════════
  group('S-H3 — the telemetry-consent row', () {
    testWidgets('⭐ the PRIVACY section renders, and the switch is OFF',
        (tester) async {
      await pumpSettings(tester);

      // ⚠️ THIS IS ALSO THE SURFACE-HEIGHT CHECK `pumpSettings` DEMANDS. Its
      // doc says to RE-MEASURE rather than nudge when a section is added,
      // because the failure mode is a row that is simply never constructed
      // while the suite stays green. A row that is found here was built; if
      // this ever fails, the 1900 surface is what to re-measure, not this test.
      expect(find.text('PRIVACY'), findsOneWidget);
      expect(find.text('Share usage data'), findsOneWidget);

      final toggle = tester.widget<Switch>(switchFor('Share usage data'));
      expect(toggle.value, isFalse,
          reason: 'fail-closed: nothing collects until the player opts in');
    });

    testWidgets('⭐ turning it ON persists TRUE, and the tap raises nothing',
        (tester) async {
      await pumpSettings(tester);

      // ⛔ THE PRECONDITION, ASSERTED BEFORE THE ACTION. Without it, the
      // post-tap assertion could pass on a store that was already true, and the
      // test would be pinning nothing. Same non-vacuity discipline the
      // suppression bars in the polish rung adopted.
      expect((await GameSettingsStore().load()).telemetryConsent, isFalse);

      await tester.tap(switchFor('Share usage data'));
      await tester.pumpAndSettle();

      // The durable effect: the preference is what H4 reads before `runApp`.
      expect((await GameSettingsStore().load()).telemetryConsent, isTrue);
      expect(
        tester.widget<Switch>(switchFor('Share usage data')).value,
        isTrue,
      );

      // ⛔ AND NOTHING ESCAPED THE TAP. `_onTelemetryConsentChanged` calls
      // `applyTelemetryConsent`, which reads `FirebaseCrashlytics.instance` and
      // `FirebaseAnalytics.instance` — and no Firebase app exists here, nor on
      // a device whose init failed, which `main()` treats as non-fatal. The
      // catch in that handler is what keeps a switch from throwing.
      //
      // ⚠️ HONEST SCOPE: this cannot distinguish "the live call threw and was
      // swallowed" from "it returned harmlessly". What it pins is the contract
      // that actually matters — the write lands and the UI survives, whichever
      // happened. The levers inside `applyTelemetryConsent` are unreachable
      // without a Firebase app and stay owed to H4 plus a device run.
      expect(tester.takeException(), isNull);
    });

    testWidgets('⛔ and turning it back OFF persists FALSE', (tester) async {
      await pumpSettings(tester);

      await tester.tap(switchFor('Share usage data'));
      await tester.pumpAndSettle();
      // Precondition again: the revoke below is only meaningful from a granted
      // state, so the grant is asserted before it is undone.
      expect((await GameSettingsStore().load()).telemetryConsent, isTrue);

      await tester.tap(switchFor('Share usage data'));
      await tester.pumpAndSettle();

      expect((await GameSettingsStore().load()).telemetryConsent, isFalse);
      expect(
        tester.widget<Switch>(switchFor('Share usage data')).value,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  group('Manage consent row (M1/M3/M4/M5)', () {
    testWidgets('⭐ M1 — `required` renders the row', (tester) async {
      await pumpHost(
        tester,
        hostWithConsentStatus(PrivacyOptionsRequirementStatus.required),
      );

      expect(find.text('Manage consent'), findsOneWidget);
    });

    testWidgets('⛔ M1 — `notRequired` hides it', (tester) async {
      await pumpHost(
        tester,
        hostWithConsentStatus(PrivacyOptionsRequirementStatus.notRequired),
      );

      // ⛔ THE NON-VACUITY CHECK, AND IT IS NOT DECORATION. Without it this
      // passes on a screen that failed to build the PRIVACY section at all —
      // which is exactly what an over-short surface produces.
      expect(find.text('Share usage data'), findsOneWidget,
          reason: 'the section itself must have rendered');
      expect(find.text('Manage consent'), findsNothing);
    });

    testWidgets('⛔ M1 — an UNRESOLVED status hides it too', (tester) async {
      // The third case the FUNCTION seam exists for: a status read that threw
      // or never resolved. A nullable-status seam could not drive this.
      await pumpHost(tester, hostWithConsentStatus(null));

      expect(find.text('Share usage data'), findsOneWidget);
      expect(find.text('Manage consent'), findsNothing);
    });

    testWidgets('⭐ M5 — it sits in the EXISTING PRIVACY section, below the '
        'switch, under ONE header', (tester) async {
      await pumpHost(
        tester,
        hostWithConsentStatus(PrivacyOptionsRequirementStatus.required),
      );

      // ⛔ ONE header, not two. The port source's section IS its conditional, so
      // a literal port would render a SECOND `PRIVACY` header here.
      expect(find.text('PRIVACY'), findsOneWidget);
      expect(find.text('Share usage data'), findsOneWidget);
      expect(find.text('Manage consent'), findsOneWidget);

      // ⚠️ ORDER BY GEOMETRY, NOT BY WIDGET INDEX. The bar is that the row sits
      // BELOW the switch; asserting tree order would pass on a list that lays
      // out in some other order.
      final switchY = tester.getTopLeft(find.text('Share usage data')).dy;
      final rowY = tester.getTopLeft(find.text('Manage consent')).dy;
      expect(rowY, greaterThan(switchY),
          reason: 'the row belongs below the telemetry switch');
    });

    testWidgets('⭐ M3/M4 — the row is wired to a real callback', (tester) async {
      await pumpHost(
        tester,
        hostWithConsentStatus(PrivacyOptionsRequirementStatus.required),
      );

      // ⛔ WHAT THIS ASSERTS IS THE WIRING, NOT THE FORM. `onTap` is
      // non-nullable on `_ActionTile`, so the reachable claim is that the row
      // carries a callback and that it is the same one across rebuilds. The
      // form itself is `ConsentForm.showPrivacyOptionsForm`, a static plugin
      // call with no seam — see the group's scope note in the result doc.
      final tile = tester.widget<InkWell>(
        find.ancestor(
          of: find.text('Manage consent'),
          matching: find.byType(InkWell),
        ),
      );
      expect(tile.onTap, isNotNull);
    });
  });

  group('IAP rows (commit 2)', () {
    late IapService savedIap;

    setUp(() {
      savedIap = iap;
      removeAdsEntitledListenable.value = false;
    });
    tearDown(() {
      iap = savedIap;
      removeAdsEntitledListenable.value = false;
    });

    testWidgets('not entitled: Remove Ads is an action row, no Purchased tile',
        (tester) async {
      await pumpHost(tester, host());
      expect(find.text('Remove Ads'), findsOneWidget);
      expect(find.text('Purchased'), findsNothing);
      expect(find.text('Restore Purchases'), findsOneWidget);
    });

    testWidgets('entitled: Remove Ads becomes a Purchased info tile',
        (tester) async {
      removeAdsEntitledListenable.value = true;
      await pumpHost(tester, host());
      expect(find.text('Remove Ads'), findsOneWidget);
      expect(find.text('Purchased'), findsOneWidget);
    });

    testWidgets('the notifier flip rebuilds the row live (async feedback)',
        (tester) async {
      await pumpHost(tester, host());
      expect(find.text('Purchased'), findsNothing); // action row first
      removeAdsEntitledListenable.value = true;
      await tester.pump();
      expect(find.text('Purchased'), findsOneWidget); // swapped without remount
    });

    testWidgets('tapping Remove Ads dispatches a buy', (tester) async {
      final fake = _RecordingIapService();
      iap = fake;
      await pumpHost(tester, host());
      await tester.tap(find.text('Remove Ads'));
      await tester.pump();
      expect(fake.buyCount, 1);
    });

    testWidgets('tapping Restore dispatches a restore and shows a SnackBar',
        (tester) async {
      final fake = _RecordingIapService();
      iap = fake;
      await pumpHost(tester, host());
      await tester.tap(find.text('Restore Purchases'));
      await tester.pumpAndSettle();
      expect(fake.restoreCount, 1);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S9 — THE WALLPAPER PICKER, PER ACCESS TIER
  //
  // ⛔ EVERY CASE HERE FORCES ITS TIER THROUGH `debugFeatureAccessOverride`, AND
  // THAT IS NOW LOAD-BEARING RATHER THAN INCIDENTAL. `resolveFeatureAccess`
  // short-circuits to `allowed` while `requireAuth` is false, so in the SHIPPING
  // configuration nobody resolves to `guest` or `unverified` at all — the real
  // resolver returns `allowed` for everyone and the picker is reachable without
  // an account. These tests reach the locked states only because the override
  // sits ABOVE that short-circuit.
  //
  // ⚠️ SO READ THIS GROUP AS "WHAT EACH TIER RENDERS", NOT "WHAT A PLAYER SEES
  // TODAY". The production answer is the grid, always, and it is pinned by
  // `wallpaper_gate_test.dart`'s W3 — which drives the REAL resolver with no
  // override. Nothing here would notice if the short-circuit were deleted; only
  // W3 would.
  //
  // ⭐ THEY ARE KEPT, NOT DELETED, BECAUSE THE TIERS ARE STILL REAL. Flipping
  // `requireAuth` back to true makes every one of these the live path again,
  // and the unverified/guest distinction still governs anything that gates on
  // not-guest rather than on `allowed`.
  //
  // ⛔ EVERY TEST ASSERTS BOTH SIDES — that the right thing renders AND that the
  // other thing does not. A locked row appearing is not the property; the
  // property is that the GRID IS UNREACHABLE for that tier, and a test that only
  // checked the row would pass against a screen showing both.
  //
  // ⚠️ THE SECTION HEADER STAYS IN ALL THREE STATES, DELIBERATELY. A hidden
  // `WALLPAPER` section would leave a signed-out player with no way to discover
  // that wallpapers exist; the row states the requirement instead.
  // ══════════════════════════════════════════════════════════════════════════
  group('S9 — the wallpaper picker, per access tier', () {
    testWidgets('⛔ a GUEST gets the locked sign-in row, and NO grid',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      expect(find.text('WALLPAPER'), findsOneWidget,
          reason: 'the section is gated, not hidden — a player must still be '
              'able to discover the feature exists');
      expect(find.text('Sign in to use wallpapers'), findsOneWidget);
      // ⛔ THE HALF THAT MATTERS: the picker itself must be gone, not merely
      // covered. Asserting on a thumbnail label proves no grid was built.
      expect(find.text('Starry Lake'), findsNothing);
      expect(find.text('Verify your email to use wallpapers'), findsNothing);
    });

    testWidgets('⛔ an UNVERIFIED user gets the VERIFY row, and NO grid',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      await pumpSettings(tester);

      expect(find.text('Verify your email to use wallpapers'), findsOneWidget);
      expect(find.text('Starry Lake'), findsNothing);
      // ⭐ THE TWO LOCKED STATES MUST NOT BE INTERCHANGEABLE. Telling a
      // signed-in user to "sign in" is the specific bug this line catches, and
      // a single is-it-locked boolean would have shipped it.
      expect(find.text('Sign in to use wallpapers'), findsNothing);
    });

    testWidgets('⭐ a VERIFIED user gets the real grid, and NO locked row',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      await pumpSettings(tester);

      // ⭐ THE CONTROL. Without it both tests above would also pass against a
      // screen that had lost its wallpaper section entirely.
      expect(find.text('Starry Lake'), findsOneWidget);
      expect(find.text('Sign in to use wallpapers'), findsNothing);
      expect(find.text('Verify your email to use wallpapers'), findsNothing);
    });

    testWidgets('⭐ tapping the guest row opens the sign-in prompt',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      await tester.tap(find.text('Sign in to use wallpapers'));
      await tester.pumpAndSettle();

      // ⚠️ ASSERTED ON THE PROMPT'S OWN ACTIONS, NOT ON ITS TITLE — the title
      // repeats the row's text, so finding it would not prove a dialog opened.
      expect(find.text('Not now'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    });

    testWidgets('⭐ tapping the unverified row opens the RESEND prompt',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      await pumpSettings(tester);

      await tester.tap(find.text('Verify your email to use wallpapers'));
      await tester.pumpAndSettle();

      // ⛔ THE RESEND PAIR IS THE POINT OF THIS PROMPT. Verification is not
      // force-enforced anywhere any more — `_SignedInGate` is unreachable while
      // `requireAuth` is false — so this dialog is the ONLY place a player can
      // re-trigger the email. A prompt without these two buttons would tell
      // someone to verify and give them no way to.
      expect(find.text('Resend email'), findsOneWidget);
      expect(find.text("I've verified"), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('⛔ the gate does not touch the STORED wallpaper key',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyWallpaper: 'charcoal_ribbon',
      });
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      // ⛔ THE WHOLE PRESERVE-THE-CHOICE DESIGN IN ONE ASSERTION. Merely opening
      // settings as a guest must not rewrite the key — otherwise a single visit
      // to this screen while signed out would cost the player the wallpaper
      // they picked, permanently and silently.
      expect((await GameSettingsStore().load()).wallpaper, 'charcoal_ribbon');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S10 — THE ACCOUNT SECTION IS ABSENT FOR A GUEST
  //
  // ⛔ THE CONTRACT IS ABSENCE, NOT DISABLEMENT, AND THAT IS A REVERSAL OF WHAT
  // THIS GROUP USED TO PIN. It previously asserted the greyed-but-present shape
  // `f3db1a3` shipped: a guest saw `Log out` and `Delete Account` rendered inert
  // under an `ACCOUNT` header, plus a live `Sign in` row. That was the fix to a
  // device-found bug — a guest offered a log out and an account deletion with no
  // account — and it was the right fix for the shape it was made in.
  //
  // ⭐ THE SHAPE CHANGED: the whole section, header and spacer included, is now
  // hidden from a guest. A header over a row of dead controls advertises a
  // feature rather than withholding one, and sign-in is optional (`requireAuth`
  // is false), so a player who never signs in has no account for the section to
  // be about. Greying was the narrower answer to the same complaint.
  //
  // ⚠️ THE GATE IS `_isGuest` — `resolveFeatureAccess() == FeatureAccess.guest`
  // and nothing else. `unverified` is a SIGNED-IN state and keeps the section:
  // an unverified account is a real account and must stay deletable. The two
  // signed-in cases below are what stop this group passing against a screen that
  // simply lost its ACCOUNT section for everybody.
  //
  // ⛔ AND THIS GROUP NO LONGER DOUBLES AS THE `_ActionTile` DISABLED-STATE
  // TEST. IT CANNOT, AND THE GAP IS RECORDED HERE RATHER THAN PAPERED OVER.
  // Its header used to read: *"THESE ARE ALSO THE `_ActionTile` DISABLED-STATE
  // TESTS. That widget is private to the screen, so it cannot be pumped
  // directly; the ACCOUNT rows are its real call sites."* Both halves are still
  // true — and the call sites are gone:
  //
  //   • `_ActionTile` is library-private (`class _ActionTile`, settings_screen
  //     .dart) and this file is a separate library, so it cannot be pumped in
  //     isolation. Widening it to `@visibleForTesting` purely to test it was
  //     considered and REJECTED — that changes production API to suit a test.
  //   • The only two sites that ever passed a nullable `onTap` are `Log out` and
  //     `Delete Account` (`_isGuest ? null : …`), and both now sit INSIDE the
  //     `if (!_isGuest)` block — so `_isGuest` is provably false wherever those
  //     ternaries are evaluated and the null branch is UNREACHABLE. Every other
  //     `_ActionTile` in the screen passes a non-null callback.
  //
  // ⏸ SO THE DISABLED PATH OF `_ActionTile` IS NOW UNCOVERED, AND ALSO
  // UNREACHABLE IN PRODUCTION. No test was invented against a site that does not
  // render — a green assertion on a fabricated host would claim coverage of a
  // path the app cannot enter. Whether the nullable `onTap` and its two
  // ternaries should be REMOVED as dead code is its own decision, deliberately
  // not taken here.
  // ══════════════════════════════════════════════════════════════════════════
  group('S10 — the ACCOUNT section is absent for a guest', () {
    /// The rendered colour of the row labelled [label].
    ///
    /// ⚠️ READ OFF THE `Text`, NOT ASSUMED FROM THE CALL SITE — it is what
    /// distinguishes a live destructive row from a dead one, and the signed-in
    /// cases below are the only ones with a row to read.
    Color? rowColour(WidgetTester tester, String label) =>
        tester.widget<Text>(find.text(label)).style?.color;

    testWidgets('⭐ a GUEST sees no ACCOUNT header and none of its rows',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      // ⛔ THE HEADER IS ASSERTED ALONGSIDE THE ROWS, NOT INSTEAD OF THEM. A
      // build that hid the rows and left the header standing would be the
      // empty-section bug this shape exists to avoid, and a rows-only
      // assertion would pass against it.
      expect(find.text('ACCOUNT'), findsNothing);
      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Log out'), findsNothing);
      expect(find.text('Delete Account'), findsNothing);
    });

    testWidgets('⛔ and the section goes WHOLE — its non-account rows too',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      // ⚠️ THESE THREE ARE NOT ACCOUNT CONTROLS, AND THEY GO ANYWAY, BECAUSE
      // WHAT IS GATED IS THE SECTION RATHER THAN THE IDENTITY ROWS INSIDE IT.
      // Asserted explicitly so the blast radius is recorded by a test rather
      // than discovered later: the email row (`host()` supplies
      // `kTestAccountEmail`, so it renders whenever the section does), and the
      // two IAP rows.
      expect(find.text(kTestAccountEmail), findsNothing);
      expect(find.text('Remove Ads'), findsNothing);
      expect(find.text('Restore Purchases'), findsNothing);
    });

    testWidgets('⭐ and the sections AROUND it still render', (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await pumpSettings(tester);

      // ⛔ THE NON-VACUITY CONTROL, AND IT IS NOT DECORATION. Every assertion
      // above is a `findsNothing`, so all four would pass just as well against
      // a screen that threw before it built anything, or one pumped at a size
      // that rendered no list at all. This pins that the screen really is
      // there and that exactly one section was removed from it.
      expect(find.text('GAMEPLAY'), findsOneWidget);
      expect(find.text('PRIVACY'), findsOneWidget);
      expect(find.text('Share usage data'), findsOneWidget);
    });

    testWidgets('⭐ a SIGNED-IN user gets the section, with both rows LIVE',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      await pumpSettings(tester);

      // ⭐ THE CONTROL THAT MAKES THE ABSENCES ABOVE MEAN SOMETHING. Without
      // it they would all pass against a screen that had lost its ACCOUNT
      // section outright, which is a different bug wearing the same green.
      expect(find.text('ACCOUNT'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      expect(find.text('Delete Account'), findsOneWidget);
      // LIVE, not merely present — the destructive red is what a disabled row
      // would have overridden.
      expect(rowColour(tester, 'Log out'), const Color(0xFFD32F2F));
      expect(rowColour(tester, 'Delete Account'), const Color(0xFFD32F2F));
    });

    testWidgets('⭐ an UNVERIFIED user is SIGNED IN — the section renders',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      await pumpSettings(tester);

      // ⛔ THE STATE MOST LIKELY TO BE GATED BY MISTAKE. `unverified` is a real
      // account: a player who cannot delete it is worse off than one who can,
      // and the gate is `currentUser == null` — NOT "is fully verified", which
      // is the signal the wallpaper and statistics gates use for a different
      // question.
      expect(find.text('ACCOUNT'), findsOneWidget);
      expect(rowColour(tester, 'Log out'), const Color(0xFFD32F2F));
      expect(rowColour(tester, 'Delete Account'), const Color(0xFFD32F2F));
    });

    // ⏸ DROPPED WITH THE GUEST-VISIBLE ROW: *"⭐ tapping Sign in reaches the
    // login screen"*, which tapped the guest `Sign in` row and asserted the
    // pushed `LoginScreen` carried a non-null `onSignedIn`.
    //
    // ⛔ IT IS NOT EXERCISABLE IN ANY STATE, WHICH IS WHY IT WAS DROPPED RATHER
    // THAN RE-HOSTED. The row is guarded by `if (resolveFeatureAccess() ==
    // FeatureAccess.guest)` nested inside `if (!_isGuest)` — the same predicate
    // required to be both true and false — so it renders for nobody. There is
    // no non-guest state that produces it and no harness trick that would.
    //
    // ⭐ AND ITS ASSERTION SURVIVES AT A MORE GENERAL HOME, so this costs no
    // coverage: `test/auth/login_exit_test.dart` group L2 drives
    // `promptForFeatureAccess` → `pushSignIn` and makes the identical
    // `onSignedIn, isNotNull` claim against the same shared helper this row
    // called. That is the assertion that mattered; the settings row was one
    // caller of it.
  });
}
