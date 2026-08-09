// The control-row leaf widgets — G3a.
//
// Pumps ControlButton and NotesToggle DIRECTLY. There is no GameScreen in Killer
// to host them, which makes this the honest test today — the same reason
// sudoku_grid_test pumps SudokuGrid directly and widget_test pumps SudokuApp.
//
// ⚠️ NO SPLENDID PRECEDENT TO INHERIT: its test/ directory references none of
// these widgets, so the idiom here is Killer's own — the host() helper from
// sudoku_grid_test, and flutter test rather than dart run (app/ is a Flutter
// package; CLAUDE.md's dart-run rule governs the engine only).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/screens/game_controls.dart';

/// A bounded box with a themed MaterialApp, matching sudoku_grid_test's helper.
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
  // ControlButton — enabled is DERIVED from onTap, never stored
  // ══════════════════════════════════════════════════════════════════════════
  group('ControlButton', () {
    testWidgets('renders its icon and label', (tester) async {
      await tester.pumpWidget(host(
        ControlButton(icon: Icons.undo, label: 'Undo', onTap: () {}),
      ));
      expect(find.text('Undo'), findsOneWidget);
      expect(find.byIcon(Icons.undo), findsOneWidget);
    });

    testWidgets('fires onTap exactly once per tap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(
        ControlButton(icon: Icons.undo, label: 'Undo', onTap: () => taps++),
      ));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(taps, 1, reason: 'one tap, one call — not zero and not two');
    });

    testWidgets('a null onTap swallows the tap without throwing',
        (tester) async {
      // ⛔ THE DISABLED CONTRACT. `enabled` is derived purely from
      // `onTap != null` — there is no `enabled` flag to disagree with the
      // callback — so a control the caller has nothing to do with is both
      // visibly and behaviourally dead. Tapping it must be a silent no-op, not
      // an exception.
      await tester.pumpWidget(host(
        const ControlButton(icon: Icons.undo, label: 'Undo'),
      ));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('disabled renders in a different colour than enabled',
        (tester) async {
      await tester.pumpWidget(host(
        ControlButton(icon: Icons.undo, label: 'Undo', onTap: () {}),
      ));
      final enabledColor = labelColorOf(tester, 'Undo');

      await tester.pumpWidget(host(
        const ControlButton(icon: Icons.undo, label: 'Undo'),
      ));
      final disabledColor = labelColorOf(tester, 'Undo');

      expect(enabledColor, isNot(disabledColor));
      expect(disabledColor, kControlDisabledGray,
          reason: 'light-mode disabled is the SHARED constant, which is what '
              'ties this palette to the number pad exhausted colour');
    });

    testWidgets('dark mode disabled falls to cs.outline, not the grey',
        (tester) async {
      await tester.pumpWidget(host(
        const ControlButton(icon: Icons.undo, label: 'Undo'),
        brightness: Brightness.dark,
      ));
      expect(labelColorOf(tester, 'Undo'), isNot(kControlDisabledGray),
          reason: 'the light-mode constant must not leak into dark mode');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // NotesToggle — reflects a mode it does not own
  // ══════════════════════════════════════════════════════════════════════════
  group('NotesToggle', () {
    testWidgets('fires onToggle when tapped', (tester) async {
      var toggles = 0;
      await tester.pumpWidget(host(
        NotesToggle(active: false, onToggle: () => toggles++),
      ));
      await tester.tap(find.text('Notes'));
      await tester.pump();
      expect(toggles, 1);
    });

    testWidgets('active and inactive render differently', (tester) async {
      // The two states differ in BOTH fill and label colour; asserting the label
      // colour is enough to prove the flag reaches the render, and it does not
      // depend on how the container expresses "filled".
      await tester.pumpWidget(host(
        NotesToggle(active: false, onToggle: () {}),
      ));
      final inactiveColor = labelColorOf(tester, 'Notes');

      await tester.pumpWidget(host(
        NotesToggle(active: true, onToggle: () {}),
      ));
      await tester.pumpAndSettle();
      final activeColor = labelColorOf(tester, 'Notes');

      expect(activeColor, isNot(inactiveColor));
      expect(activeColor, Colors.white,
          reason: 'active fills with cs.primary and inks white on top');
    });
  });
}
