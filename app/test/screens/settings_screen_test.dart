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
import 'package:killer_app/app_background.dart';
import 'package:killer_app/app_theme.dart';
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
Future<void> pumpSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(host());
  await tester.pumpAndSettle();
}

/// The `Switch` belonging to the row labelled [label].
///
/// ⚠️ BY ITS ROW, NOT BY INDEX. Three switches render and an index would encode
/// their order a second time — silently selecting the wrong one the day a row
/// is inserted above. Every `_SwitchTile` is one `Row` holding the label and
/// the `Switch`, so the label's own row is the unambiguous handle.
Finder switchFor(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
      matching: find.byType(Switch),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // ⛔ BOTH NOTIFIERS ARE MODULE-LEVEL GLOBALS AND THE APPEARANCE ROWS WRITE
    // THEM DIRECTLY, so a test that leaves one set reads as a bug in the next.
    // `main_restore_test.dart` resets the same pair for the same reason.
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
  });

  tearDown(() {
    themeModeNotifier.value = ThemeMode.light;
    appWallpaperNotifier.value = AppWallpaper.none;
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S1 — what renders
  // ══════════════════════════════════════════════════════════════════════════
  group('S1 — the gameplay rows', () {
    testWidgets('all seven render, and nothing from the excluded sections',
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

      // ⭐ THE ACCOUNT HALF, LIVE AS OF A6 — INVERTED RATHER THAN DELETED, the
      // same treatment the three APPEARANCE assertions above got when their
      // rung shipped. This line read `findsNothing` under the reason "Killer
      // has no auth to hang an ACCOUNT section off"; auth landed at A1 to A5
      // and A6 hung the section. **The absence WAS the claim, so the
      // falsification is the thing worth keeping visible.**
      //
      // ⏸ `Delete Account` IS DELIBERATELY NOT ASSERTED PRESENT. It is held
      // pending a product decision, so its absence is an open item rather than
      // a property to pin: asserting `findsNothing` would freeze a state nobody
      // has chosen to keep.
      expect(find.text('ACCOUNT'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      expect(find.text(kTestAccountEmail), findsOneWidget);

      // ⛔ AND THE `inGame` NOTICE, WHICH IS THE ONE OMISSION THAT COULD LOOK
      // LIKE AN OVERSIGHT: Splendid greys its two budget dropdowns mid-game and
      // explains why in this string. There is no mid-game entry point here, so
      // the dropdowns are live and the sentence has nothing to say.
      expect(find.text('Finish or abandon your game to change these.'),
          findsNothing);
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
}
