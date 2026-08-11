// The selection screen's leaf widgets — S1a.
//
// Pumps SizeOption and DifficultyChip DIRECTLY. There is no SelectionScreen yet
// (it lands at S1b), which makes this the honest test today — the same reason
// game_controls_test pumps its two widgets directly and widget_test pumps
// SudokuApp.
//
// ⚠️ BEYOND docs/SELECTION_SCREEN_DESIGN.md §9's TABLE, DELIBERATELY. That table
// plans the SCREEN's tests (T1-T10) and names no leaf-widget test; the
// convention comes from this repo instead — game_controls_test.dart and
// number_pad_test.dart both exist. §9 is a floor, not a ceiling.
//
// ⚠️ NO SPLENDID PRECEDENT TO INHERIT: its test/ directory references neither
// `_SizeOption` nor `_DifficultyChip`, so the idiom here is Killer's own — the
// host() helper from game_controls_test, and flutter test rather than dart run
// (app/ is a Flutter package; CLAUDE.md's dart-run rule governs the engine).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/screens/selection_controls.dart';
import 'package:killer_engine/engine.dart';

/// A bounded box with a themed MaterialApp, matching game_controls_test's helper.
Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 360, height: 120, child: Center(child: child)),
        ),
      ),
    );

/// The colour a widget actually rendered its label in.
Color labelColorOf(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label)).style!.color!;

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // SizeOption — the label is DERIVED from the config it was handed
  // ══════════════════════════════════════════════════════════════════════════
  group('SizeOption', () {
    testWidgets('labels itself from the config, at both geometries',
        (tester) async {
      // ⭐ THE POINT OF TAKING A `GridConfig` RATHER THAN AN `int`. The label is
      // a function of the geometry the caller passed, so a 6×6 option cannot be
      // built with a 9×9 label — there is no second parameter to disagree with
      // the first.
      await tester.pumpWidget(host(
        SizeOption(
          config: GridConfig.classic9(),
          selected: false,
          onTap: () {},
        ),
      ));
      expect(find.text('9×9'), findsOneWidget);

      await tester.pumpWidget(host(
        SizeOption(config: GridConfig.six(), selected: false, onTap: () {}),
      ));
      expect(find.text('6×6'), findsOneWidget);
    });

    testWidgets('fires onTap exactly once per tap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        SizeOption(
          config: GridConfig.classic9(),
          selected: false,
          onTap: () => taps++,
        ),
      ));
      await tester.tap(find.text('9×9'));
      await tester.pump();
      expect(taps, 1, reason: 'one tap, one call — not zero and not two');
    });

    testWidgets('selected and unselected render differently', (tester) async {
      // The two states differ in BOTH fill and label colour; asserting the label
      // colour proves the flag reaches the render without depending on how the
      // container expresses "filled".
      await tester.pumpWidget(host(
        SizeOption(
          config: GridConfig.classic9(),
          selected: false,
          onTap: () {},
        ),
      ));
      final unselectedColor = labelColorOf(tester, '9×9');

      await tester.pumpWidget(host(
        SizeOption(
          config: GridConfig.classic9(),
          selected: true,
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();
      final selectedColor = labelColorOf(tester, '9×9');

      expect(selectedColor, isNot(unselectedColor));
      expect(selectedColor, Colors.white,
          reason: 'selected fills with cs.primary and inks white on top');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // DifficultyChip — renders the tier it is given, and asks nothing about it
  // ══════════════════════════════════════════════════════════════════════════
  group('DifficultyChip', () {
    testWidgets('capitalises every Difficulty name', (tester) async {
      // ⛔ SWEPT OVER `Difficulty.values`, NOT SPOT-CHECKED ON ONE TIER, AND
      // `beginner` / `expert` ARE INCLUDED ON PURPOSE. The pool carries neither,
      // and this widget must still render one correctly if handed it — which is
      // the same claim as "it does not filter itself". A chip that knew about
      // availability would be a second definition of what the pool holds.
      for (final difficulty in Difficulty.values) {
        await tester.pumpWidget(host(
          DifficultyChip(
            difficulty: difficulty,
            selected: false,
            onTap: () {},
          ),
        ));
        final expected = difficulty.name[0].toUpperCase() +
            difficulty.name.substring(1);
        expect(find.text(expected), findsOneWidget,
            reason: '${difficulty.name} must render as $expected');
      }
    });

    testWidgets('fires onTap exactly once per tap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        DifficultyChip(
          difficulty: Difficulty.medium,
          selected: false,
          onTap: () => taps++,
        ),
      ));
      await tester.tap(find.text('Medium'));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('selected and unselected render differently', (tester) async {
      await tester.pumpWidget(host(
        DifficultyChip(
          difficulty: Difficulty.medium,
          selected: false,
          onTap: () {},
        ),
      ));
      final unselectedColor = labelColorOf(tester, 'Medium');

      await tester.pumpWidget(host(
        DifficultyChip(
          difficulty: Difficulty.medium,
          selected: true,
          onTap: () {},
        ),
      ));
      await tester.pumpAndSettle();
      final selectedColor = labelColorOf(tester, 'Medium');

      expect(selectedColor, isNot(unselectedColor));
      expect(selectedColor, Colors.white,
          reason: 'selected fills with cs.primary and inks white on top');
    });
  });
}
