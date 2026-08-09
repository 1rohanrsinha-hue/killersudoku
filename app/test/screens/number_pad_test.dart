// The digit pad — G3a.
//
// Pumps NumberPad DIRECTLY; no GameScreen exists to host it. Idiom is Killer's
// own (sudoku_grid_test's host() helper) — Splendid has no test that references
// this widget, so there is no precedent to inherit.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/screens/game_controls.dart' show kControlDisabledGray;
import 'package:killer_app/screens/number_pad.dart';
import 'package:killer_engine/engine.dart';

Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 360, height: 120, child: Center(child: child)),
        ),
      ),
    );

Color digitColorOf(WidgetTester tester, String digit) =>
    tester.widget<Text>(find.text(digit)).style!.color!;

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // WIDTH — one row at BOTH geometries, `config.size` buttons wide
  // ══════════════════════════════════════════════════════════════════════════
  group('NumberPad renders one row of config.size buttons', () {
    for (final (label, config, expected) in <(String, GridConfig, int)>[
      ('9x9', GridConfig.classic9(), 9),
      ('6x6', GridConfig.six(), 6),
    ]) {
      testWidgets('at $label there are $expected digits', (tester) async {
        await tester.pumpWidget(host(NumberPad(
          config: config,
          onDigit: (_) {},
          exhausted: const <int>{},
        )));

        for (int d = 1; d <= expected; d++) {
          expect(find.text('$d'), findsOneWidget, reason: 'digit $d is present');
        }
        expect(find.text('${expected + 1}'), findsNothing,
            reason: 'the pad stops at config.size — no 7 at 6×6, no 10 at 9×9');
      });
    }
  });

  // ══════════════════════════════════════════════════════════════════════════
  // THE CALLBACK — the SPECIFIC digit, not merely "something fired"
  // ══════════════════════════════════════════════════════════════════════════
  group('NumberPad reports the digit tapped', () {
    testWidgets('9×9: tapping 7 emits 7', (tester) async {
      final emitted = <int>[];
      await tester.pumpWidget(host(NumberPad(
        config: GridConfig.classic9(),
        onDigit: emitted.add,
        exhausted: const <int>{},
      )));

      await tester.tap(find.text('7'));
      await tester.pump();
      expect(emitted, [7],
          reason: 'the VALUE matters — a pad that fires the wrong int is a pad '
              'that writes the wrong digit, and "it fired" would not catch it');
    });

    testWidgets('6×6: tapping 6 emits 6', (tester) async {
      final emitted = <int>[];
      await tester.pumpWidget(host(NumberPad(
        config: GridConfig.six(),
        onDigit: emitted.add,
        exhausted: const <int>{},
      )));

      await tester.tap(find.text('6'));
      await tester.pump();
      expect(emitted, [6]);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // EXHAUSTED — greyed, and STILL TAPPABLE
  //
  // ⭐ THE LOAD-BEARING GROUP. Grey means "you have placed all of these", NOT
  // "you may not press this". Splendid counts PLACED cells rather than correct
  // ones so the pad cannot leak the solution; turning the grey into a disable
  // would make it a statement about the board being RIGHT, and would hand the
  // player a free error-checker that defeats the mistake limit. Nothing but
  // these assertions stands between that and a future author tidying the grey
  // into an `onTap: null`.
  // ══════════════════════════════════════════════════════════════════════════
  group('an exhausted digit', () {
    testWidgets('STILL fires onDigit — grey is not disabled', (tester) async {
      final emitted = <int>[];
      await tester.pumpWidget(host(NumberPad(
        config: GridConfig.classic9(),
        onDigit: emitted.add,
        exhausted: const {4},
      )));

      await tester.tap(find.text('4'));
      await tester.pump();
      expect(emitted, [4],
          reason: '⛔ an exhausted digit is TAPPABLE. If this fails because the '
              'button was disabled, that is a gameplay change, not a tidy-up');
    });

    testWidgets('renders in a different colour than a live digit',
        (tester) async {
      await tester.pumpWidget(host(NumberPad(
        config: GridConfig.classic9(),
        onDigit: (_) {},
        exhausted: const {4},
      )));

      expect(digitColorOf(tester, '4'), isNot(digitColorOf(tester, '5')),
          reason: 'exhausted and live digits must be distinguishable');
      expect(digitColorOf(tester, '4'), kControlDisabledGray,
          reason: 'it reuses ControlButton\'s DISABLED palette by importing the '
              'constant — the pad and the control row cannot drift apart');
    });

    testWidgets('6×6 honours the exhausted set too', (tester) async {
      await tester.pumpWidget(host(NumberPad(
        config: GridConfig.six(),
        onDigit: (_) {},
        exhausted: const {2},
      )));
      expect(digitColorOf(tester, '2'), isNot(digitColorOf(tester, '3')));
    });
  });
}
