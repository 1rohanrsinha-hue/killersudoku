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
import 'package:killer_app/screens/settings_screen.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screen under a themed MaterialApp — `selection_screen_test.dart`'s
/// `host()` shape, minus the loader it has no use for.
Widget host() => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: const SettingsScreen(),
    );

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
  });

  // ══════════════════════════════════════════════════════════════════════════
  // S1 — what renders
  // ══════════════════════════════════════════════════════════════════════════
  group('S1 — the gameplay rows', () {
    testWidgets('all five render, and nothing from the excluded sections',
        (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.text('GAMEPLAY'), findsOneWidget);
      expect(find.text('Number of hints'), findsOneWidget);
      expect(find.text('Number of mistakes allowed'), findsOneWidget);
      expect(find.text('Error highlighting'), findsOneWidget);
      expect(find.text('Timer'), findsOneWidget);
      expect(find.text('Same-number highlighting'), findsOneWidget);

      // ⛔ THE ABSENCES ARE ASSERTED, NOT ASSUMED. Every one of these is a row
      // Splendid ships and this screen deliberately drops, and each would be a
      // control whose setting has no consumer — `GameSettings` carries five
      // fields and no `darkMode`, `wallpaper` or `soundEnabled`. A copy-adapt
      // that brought one over would look finished and toggle nothing.
      expect(find.text('APPEARANCE'), findsNothing);
      expect(find.text('WALLPAPER'), findsNothing);
      expect(find.text('Dark Mode'), findsNothing);
      expect(find.text('Sound & vibration'), findsNothing);
      expect(find.text('ACCOUNT'), findsNothing);

      // ⛔ AND THE `inGame` NOTICE, WHICH IS THE ONE OMISSION THAT COULD LOOK
      // LIKE AN OVERSIGHT: Splendid greys its two budget dropdowns mid-game and
      // explains why in this string. There is no mid-game entry point here, so
      // the dropdowns are live and the sentence has nothing to say.
      expect(find.text('Finish or abandon your game to change these.'),
          findsNothing);
    });

    testWidgets('the spinner covers the load, then gives way to the rows',
        (tester) async {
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
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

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

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(switchFor('Error highlighting')).value,
          !GameSettings.defaultShowErrors);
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

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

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
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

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
