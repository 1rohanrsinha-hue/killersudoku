// The game screen — G3d: it renders, selects, and PLAYS.
//
// What this suite protects: selection behaves; the mutation path is correct
// (digits, notes, erase, undo/redo, the `boardVersion` discipline of §2.5); the
// input surface is live at the height G3b reserved for it; and the board is the
// size the reserve was built to hold.
//
// ⛔ IT DOES NOT TEST WINNING, LOSING OR HINTS, because the screen still cannot
// do any of them — no mistake channel, no `_checkWin`/`_checkLoss`, no hint
// budget. Those are G4, and nothing here should be read as covering them.
//
// Selection is asserted through `GridPainter.selected` rather than by reaching
// into the private State — the painter is the screen's observable output, and
// the same `painterOf` trick sudoku_grid_test established.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/board/grid_painter.dart';
import 'package:killer_app/board/sudoku_grid.dart';
import 'package:killer_app/screens/game_controls.dart';
import 'package:killer_app/screens/game_screen.dart';
import 'package:killer_app/screens/number_pad.dart';
import 'package:killer_engine/engine.dart';

/// ⭐ THE BOARD'S SIDE ON A 375x667 SURFACE — PINNED IN G3b, REPRODUCED IN G3d.
///
/// ⛔ MEASURED OFF THE RUN, NOT REASONED. Three reasoned-or-wrapped numbers came
/// before it and all three were wrong: 359 (the width-bound arithmetic, which
/// would have made this gate vacuous), 327 (an estimate assuming an unwrapped
/// status region), and 267 (correctly measured, but with the status labels
/// wrapping — pinning it would have canonicalised a layout bug as the gate's
/// "correct" value).
///
/// ⚠️ A TEST-FONT FIGURE, NOT THE ON-DEVICE BOARD SIZE. `flutter_test` falls
/// back to an em-square monospace font, so text metrics here are a worst case.
/// It held as the G3b↔G3d comparator because both ran under that same font; it
/// is NOT a claim about what an iPhone SE renders.
///
/// ⛔ IT STAYS A GATE, NOT A RECORD. G4 and everything after must reproduce it
/// too — if it ever fails, find what changed the board size rather than
/// re-pinning the number.
const double kBoardSideAtSE = 319.0;

/// A puzzle with two real cages and one given at (0, 0).
///
/// Partial cover is legal — `KillerPuzzle`'s own doc says cages need not cover
/// every cell — and it is all the render and mutation paths need. ⚠️ G4 will
/// need a COMPLETE cover instead, because `isSolvedBy` asserts `coversAllCells`;
/// do not inherit this fixture there.
KillerPuzzle puzzleFor(GridConfig config) => KillerPuzzle(
  config: config,
  cages: [
    Cage(config, const [(0, 0), (0, 1)], 5),
    Cage(config, const [(1, 0), (1, 1)], 7),
  ],
  board: Board.empty(config)..setValue(0, 0, 3),
);

/// ⏸ The solution is A STAND-IN. G3b never reads it — it is the mistake
/// channel's input and arrives with G4 — but the constructor requires it
/// non-null (§4.1(iii)), so the screen carries no nullable path.
Widget host(GridConfig config) => MaterialApp(
  home: GameScreen(
    puzzle: puzzleFor(config),
    solution: Board.empty(config),
    difficulty: Difficulty.medium,
  ),
);

GridPainter painterOf(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is GridPainter),
  );
  return paint.painter! as GridPainter;
}

/// Taps a pad digit by its label, then settles.
///
/// ⚠️ `find.text('$d')` would also match a digit PAINTED on the board — except
/// the board is a CustomPaint, so its digits are not Text widgets and cannot be
/// found this way. Scoping to [NumberPad] anyway, because that stops being true
/// the moment anything else on this screen renders a bare numeral.
Future<void> tapDigit(WidgetTester tester, int d) async {
  await tester.tap(
    find.descendant(of: find.byType(NumberPad), matching: find.text('$d')),
  );
  await tester.pumpAndSettle();
}

/// Taps a control-row button by its label, then settles.
Future<void> tapControl(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(ControlButton, label));
  await tester.pumpAndSettle();
}

/// The centre of cell (row, col), in global coordinates.
Offset cellCentre(WidgetTester tester, GridConfig config, int row, int col) {
  final rect = tester.getRect(find.byType(SudokuGrid));
  final cell = rect.width / config.size;
  return Offset(
    rect.left + (col + 0.5) * cell,
    rect.top + (row + 0.5) * cell,
  );
}

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // MOUNTING — both geometries
  // ══════════════════════════════════════════════════════════════════════════
  group('the screen mounts', () {
    for (final (label, config) in <(String, GridConfig)>[
      ('9x9', GridConfig.classic9()),
      ('6x6', GridConfig.six()),
    ]) {
      testWidgets('at $label', (tester) async {
        await tester.pumpWidget(host(config));
        expect(find.byType(SudokuGrid), findsOneWidget);
        expect(painterOf(tester).selected, isNull,
            reason: 'nothing is selected before the first tap');
        // The status structure is present, with Difficulty live.
        expect(find.text('Difficulty'), findsOneWidget);
        expect(find.text('Medium'), findsOneWidget);
        expect(find.text('Mistakes'), findsOneWidget);
        expect(find.text('Hints'), findsOneWidget);
        // ⚠️ U+2014 EM DASH, the same codepoint as _StatusTable.placeholder —
        // verified byte-wise (e2 80 94), not by eye. An en dash or hyphen here
        // would fail on an invisible character.
        expect(find.text('—'), findsNWidgets(2),
            reason: 'Mistakes and Hints are placeholders until G4');
      });
    }
  });

  // ══════════════════════════════════════════════════════════════════════════
  // SELECTION — the whole of G3b's behaviour
  // ══════════════════════════════════════════════════════════════════════════
  group('selection', () {
    final config = GridConfig.classic9();

    testWidgets('tapping an empty cell selects it', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).selected, (4, 4));
    });

    testWidgets('re-tapping the selected cell deselects it', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).selected, (4, 4), reason: 'precondition');

      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).selected, isNull,
          reason: 'the toggle turns selection OFF on a re-tap — record equality '
              'is what makes that work');
    });

    testWidgets('tapping a different cell moves the selection', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tester.tapAt(cellCentre(tester, config, 2, 7));
      await tester.pump();
      expect(painterOf(tester).selected, (2, 7));
    });

    testWidgets('⭐ tapping a GIVEN still selects it', (tester) async {
      // Selection is NOT gated on isGiven. A player may select a given to see
      // its highlights; what a given refuses is INPUT, and that guard lives in
      // _onDigit (G3d). A screen that refused to select givens would be a
      // behaviour change smuggled in as a guard.
      await tester.pumpWidget(host(config));
      expect(puzzleFor(config).board.isEmpty(0, 0), isFalse,
          reason: 'fixture precondition: (0,0) is a given');

      await tester.tapAt(cellCentre(tester, config, 0, 0));
      await tester.pump();
      expect(painterOf(tester).selected, (0, 0));
    });

    testWidgets('boardVersion never changes across taps', (tester) async {
      await tester.pumpWidget(host(config));
      expect(painterOf(tester).boardVersion, 0);
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).boardVersion, 0,
          reason: 'selection is NOT a mutation (§2.2) — shouldRepaint already '
              'watches `selected`');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // THE INPUT SURFACE — LIVE as of G3d, and still at its reserved height
  //
  // ⭐ THE HEIGHT ASSERTIONS ARE THE SAME ONES G3b MADE AGAINST THE HIDDEN
  // WIDGETS. G3b mounted the pad and controls under
  // Visibility(maintainSize:) precisely so un-hiding them in G3d would not move
  // the board; keeping the height checks after the wrapper is gone is what
  // proves the un-hide was an un-hide and not a re-layout.
  // ══════════════════════════════════════════════════════════════════════════
  group('the input surface', () {
    final config = GridConfig.classic9();

    testWidgets('is at its reserved height, unchanged by going live',
        (tester) async {
      await tester.pumpWidget(host(config));
      expect(tester.getSize(find.byType(NumberPad)).height, 56,
          reason: 'the pad holds its height or the board grows');
      // Four ControlButtons (Undo, Redo, Hint, Erase) plus one NotesToggle,
      // each 40 high — the two rows that make the control block 96 with its
      // padding.
      expect(find.byType(ControlButton), findsNWidgets(4));
      expect(find.byType(NotesToggle), findsOneWidget);
      for (final w
          in tester.widgetList<ControlButton>(find.byType(ControlButton))) {
        expect(tester.getSize(find.byWidget(w)).height, 40);
      }
      expect(tester.getSize(find.byType(NotesToggle)).height, 40);
    });

    testWidgets('the reserve wrapper is GONE — nothing is hidden any more',
        (tester) async {
      await tester.pumpWidget(host(config));
      // ⛔ The un-hide is asserted by ABSENCE. If a Visibility(visible: false)
      // survived around either block the widgets would still lay out at full
      // height and every other test here would pass — while no tap reached
      // them, because Visibility wraps an invisible subtree in an
      // IgnorePointer.
      final hidden = tester
          .widgetList<Visibility>(find.byType(Visibility))
          .where((v) => !v.visible);
      expect(hidden, isEmpty);
    });

    testWidgets('Hint renders disabled — it is G4', (tester) async {
      await tester.pumpWidget(host(config));
      final hint = tester.widget<ControlButton>(
        find.widgetWithText(ControlButton, 'Hint'),
      );
      expect(hint.onTap, isNull,
          reason: 'no hint budget and no _solution read on this screen yet; a '
              'live-looking button that did nothing would be a tap-trap');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §9.3 — THE MUTATION PATH
  // ══════════════════════════════════════════════════════════════════════════
  group('digits and notes', () {
    final config = GridConfig.classic9();

    testWidgets('a digit lands in the selected cell', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      expect(painterOf(tester).board.valueAt(4, 4), 7);
    });

    testWidgets('⭐ a digit into a GIVEN is refused', (tester) async {
      // Selection is not gated on isGiven — INPUT is, and this is that guard.
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 0, 0));
      await tester.pump();
      expect(painterOf(tester).selected, (0, 0), reason: 'the given selects');

      await tapDigit(tester, 7);
      // ⛔ DERIVED FROM THE FIXTURE, NOT A LITERAL. Hardcoding `3` here would be
      // two sources for one value: retune `puzzleFor` and this test keeps
      // asserting the old given while still passing for the wrong reason.
      expect(painterOf(tester).board.valueAt(0, 0),
          puzzleFor(config).board.valueAt(0, 0),
          reason: 'the given must be untouched, whatever the fixture makes it');
    });

    testWidgets('with nothing selected, a digit is a no-op', (tester) async {
      await tester.pumpWidget(host(config));
      await tapDigit(tester, 7);
      expect(tester.takeException(), isNull);
      expect(painterOf(tester).boardVersion, 0);
    });

    testWidgets('notes mode writes a note, and toggles it off', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();

      await tapDigit(tester, 7);
      expect(painterOf(tester).notes[4][4], {7});
      expect(painterOf(tester).board.valueAt(4, 4), 0,
          reason: 'a note is not a value');

      await tapDigit(tester, 7);
      expect(painterOf(tester).notes[4][4], isEmpty,
          reason: 'the same digit toggles the note OFF');
    });

    testWidgets('a value clears that cell\'s notes', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();
      await tapDigit(tester, 7);
      expect(painterOf(tester).notes[4][4], {7}, reason: 'precondition');

      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();
      await tapDigit(tester, 5);
      expect(painterOf(tester).board.valueAt(4, 4), 5);
      expect(painterOf(tester).notes[4][4], isEmpty);
    });
  });

  group('erase', () {
    final config = GridConfig.classic9();

    testWidgets('clears the value in value mode', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      await tapControl(tester, 'Erase');
      expect(painterOf(tester).board.valueAt(4, 4), 0);
    });

    testWidgets('clears the note in notes mode', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      // Notes mode on, one note into (4,4), then erase WHILE STILL IN NOTES
      // MODE — the note clears. That is the whole claim: erase follows the
      // MODE, not the cell's contents.
      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();
      await tapDigit(tester, 7);
      expect(painterOf(tester).notes[4][4], {7}, reason: 'precondition');

      await tapControl(tester, 'Erase');
      expect(painterOf(tester).notes[4][4], isEmpty);
    });

    testWidgets('⭐ erase in notes mode leaves a VALUE alone', (tester) async {
      // ⛔ THE ONE ASSERTION THAT DISCRIMINATES A MODE BUG, and the reason it
      // has to be shaped this way: a single cell can never hold both a note and
      // a value — `_onDigit`'s notes branch refuses a note on a filled cell
      // ("invisible under the digit"), and its value branch clears that cell's
      // notes. So "leaves the value alone" cannot mean "the note went and the
      // value stayed" in one cell, and a SECOND cell would prove nothing
      // either: erase only ever touches `_selected`, so an untouched cell
      // surviving is guaranteed by scope, not by mode.
      //
      // What DOES discriminate: erase in NOTES mode on a cell holding a VALUE
      // and no notes. `_onErase`'s `_notesMode && _notes[r][c].isEmpty` guard
      // makes it a no-op, so the value survives BECAUSE erase respected the
      // mode. An erase that ignored `_notesMode` would wipe the 7.
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      expect(painterOf(tester).board.valueAt(4, 4), 7, reason: 'precondition');

      // Captured AFTER the digit — the cell has already been mutated once, so
      // the version is > 0 and comparing against 0 would prove nothing.
      final before = painterOf(tester).boardVersion;

      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();
      await tapControl(tester, 'Erase');

      expect(painterOf(tester).board.valueAt(4, 4), 7,
          reason: 'erase in notes mode must not touch the VALUE channel');
      // ⭐ THE SHARP HALF. The guard's early return precedes `_pushUndo`, so a
      // bump here would prove erase fell THROUGH the guard and mutated —
      // catching the fall-through even if the value happened to survive it.
      expect(painterOf(tester).boardVersion, before,
          reason: 'a no-op must not bump; a bump means the guard was skipped');
    });

    testWidgets('erasing an already-empty cell is not a move', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapControl(tester, 'Erase');
      expect(painterOf(tester).boardVersion, 0,
          reason: 'nothing to erase must not bump the version or push undo');
    });
  });

  group('undo and redo', () {
    final config = GridConfig.classic9();

    testWidgets('undo restores the board, redo re-applies it', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      expect(painterOf(tester).board.valueAt(4, 4), 7);

      await tapControl(tester, 'Undo');
      expect(painterOf(tester).board.valueAt(4, 4), 0);

      await tapControl(tester, 'Redo');
      expect(painterOf(tester).board.valueAt(4, 4), 7);
    });

    testWidgets('undo round-trips NOTES too, deep-copied', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tester.tap(find.byType(NotesToggle));
      await tester.pumpAndSettle();
      await tapDigit(tester, 7);
      await tapDigit(tester, 5);
      expect(painterOf(tester).notes[4][4], {7, 5});

      await tapControl(tester, 'Undo');
      expect(painterOf(tester).notes[4][4], {7},
          reason: 'one note per move, so one undo removes exactly the 5');

      await tapControl(tester, 'Redo');
      expect(painterOf(tester).notes[4][4], {7, 5});
    });

    testWidgets('⭐ _pushUndo CLEARS the redo stack — a fresh move kills the '
        'redone future', (tester) async {
      // ⛔ THE REGRESSION GUARD FOR THE TWO-SHAPES FORK. §2.1 states one shape
      // (guard -> _pushUndo -> setState -> _persist) and it is tempting to
      // apply it to all four paths — but _pushUndo calls _redoStack.clear(),
      // which is correct for a fresh move and FATAL in _undo, where it would
      // wipe redo on every undo. This test goes red if undo is ever "tidied"
      // back toward that template, and it is the only thing that would.
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      await tapControl(tester, 'Undo');
      expect(painterOf(tester).board.valueAt(4, 4), 0, reason: 'precondition');

      // A FRESH move while a redo is pending.
      await tapDigit(tester, 5);
      expect(painterOf(tester).board.valueAt(4, 4), 5);

      // Redo must now be unavailable — the future it pointed at is gone.
      final redo = tester.widget<ControlButton>(
        find.widgetWithText(ControlButton, 'Redo'),
      );
      expect(redo.onTap, isNull,
          reason: '⛔ if this is non-null, _pushUndo stopped clearing the redo '
              'stack — or _undo started calling _pushUndo, which is the same '
              'bug from the other end');
    });

    testWidgets('undo and redo are disabled when their stacks are empty',
        (tester) async {
      await tester.pumpWidget(host(config));
      for (final label in ['Undo', 'Redo']) {
        final b = tester.widget<ControlButton>(
          find.widgetWithText(ControlButton, label),
        );
        expect(b.onTap, isNull, reason: '$label starts with an empty stack');
      }
    });
  });

  group('boardVersion discipline (§2.5)', () {
    final config = GridConfig.classic9();

    testWidgets('bumps on every mutating path, never on selection',
        (tester) async {
      await tester.pumpWidget(host(config));
      expect(painterOf(tester).boardVersion, 0);

      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).boardVersion, 0,
          reason: 'selection is NOT a mutation — shouldRepaint watches '
              '`selected` on its own');

      await tapDigit(tester, 7);
      final afterDigit = painterOf(tester).boardVersion;
      expect(afterDigit, greaterThan(0), reason: 'digit bumps');

      await tapControl(tester, 'Erase');
      final afterErase = painterOf(tester).boardVersion;
      expect(afterErase, greaterThan(afterDigit), reason: 'erase bumps');

      await tapControl(tester, 'Undo');
      expect(painterOf(tester).boardVersion, greaterThan(afterErase),
          reason: 'undo bumps — it is a board mutation like any other');
    });

    testWidgets('a no-op re-entry does not bump or push undo', (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      await tapDigit(tester, 7);
      final after = painterOf(tester).boardVersion;

      // The same digit into the same cell — Splendid skips this so it never
      // pollutes the undo stack.
      await tapDigit(tester, 7);
      expect(painterOf(tester).boardVersion, after,
          reason: 'a no-op must not bump');

      // And the undo stack must hold ONE entry, not two: undoing once returns
      // to empty rather than to the same 7.
      await tapControl(tester, 'Undo');
      expect(painterOf(tester).board.valueAt(4, 4), 0,
          reason: '⛔ if this is 7, the no-op pushed a duplicate snapshot');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // ⭐ THE BOARD-SIZE GATE
  //
  // This is the assertion the whole hidden-reserve design exists to make
  // possible: G3d wires the pad and controls live and must reproduce the SAME
  // board side. If it cannot, the board resized when input landed, which is the
  // regression the reserve was built to prevent.
  //
  // 375x667 (the SE) is chosen because it is HEIGHT-BOUND: the side is what is
  // left after the header, status region, spacers, control row and pad, so
  // deleting any of them moves it. On a taller phone the board is width-bound
  // and this assertion would pass even with the hidden reservation deleted.
  // ══════════════════════════════════════════════════════════════════════════
  testWidgets('BOARD-SIZE GATE — 375x667 (height-bound), exact side',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(GridConfig.classic9()));
    final size = tester.getSize(find.byType(SudokuGrid));

    debugPrint('SE board side: ${size.height} (width ${size.width})');

    expect(size.width, size.height,
        reason: 'AspectRatio(1) is non-negotiable — SudokuGrid fills its box '
            'and its hit-test and painter agree only on a square one');
    expect(size.height, closeTo(kBoardSideAtSE, 0.5),
        reason: '⛔ if this fails in G3d the input surface changed the board '
            'size — the regression the hidden reserve prevents, not a number '
            'to update');
  });
}
