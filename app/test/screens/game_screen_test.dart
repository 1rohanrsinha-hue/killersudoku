// The game screen — G3b: renders and selects, takes no input.
//
// ⛔ THERE IS NOTHING HERE ABOUT DIGITS, UNDO OR WINNING, BECAUSE THE SCREEN
// CANNOT DO ANY OF IT YET. The mutation path is G3d and the terminal states are
// G4. What this suite protects is the two things G3b actually claims: selection
// behaves, and the board is the size it will still be once the input surface
// goes live.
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

/// ⭐ THE BOARD'S SIDE ON A 375x667 SURFACE — THE NUMBER G3d MUST REPRODUCE.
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
/// It is valid as a G3b↔G3d comparator because both run under that same font;
/// it is NOT a claim about what an iPhone SE renders.
const double kBoardSideAtSE = 319.0;

/// A puzzle with two real cages and one given at (0, 0).
///
/// Partial cover is legal — `KillerPuzzle`'s own doc says cages need not cover
/// every cell — and it is all G3b needs. ⚠️ G4 will need a COMPLETE cover
/// instead, because `isSolvedBy` asserts `coversAllCells`; do not inherit this
/// fixture there.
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
  // THE HIDDEN RESERVE — laid out at full size, painted nowhere, inert
  // ══════════════════════════════════════════════════════════════════════════
  group('the hidden input surface', () {
    final config = GridConfig.classic9();

    testWidgets('is in the tree at its real height', (tester) async {
      await tester.pumpWidget(host(config));
      expect(tester.getSize(find.byType(NumberPad)).height, 56,
          reason: 'the pad reserves its real height or the board grows');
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

    testWidgets('carries all three maintain flags, and stays non-interactive',
        (tester) async {
      await tester.pumpWidget(host(config));
      for (final finder in [
        find.byType(NumberPad),
        find.byType(NotesToggle),
      ]) {
        final v = tester.widget<Visibility>(
          find.ancestor(of: finder, matching: find.byType(Visibility)).first,
        );
        expect(v.visible, isFalse);
        expect(v.maintainSize, isTrue);
        expect(v.maintainAnimation, isTrue,
            reason: 'maintainSize asserts it — omitting it throws');
        expect(v.maintainState, isTrue,
            reason: 'and maintainAnimation asserts this one in turn');
        expect(v.maintainInteractivity, isFalse,
            reason: '⛔ FALSE IS WHAT MAKES IT INERT: Visibility wraps the '
                'subtree in an IgnorePointer when this is false. Opacity(0) '
                'would leave it hit-testable and it would swallow taps');
      }
    });

    testWidgets('a tap over the pad changes nothing and throws nothing',
        (tester) async {
      await tester.pumpWidget(host(config));
      await tester.tapAt(cellCentre(tester, config, 4, 4));
      await tester.pump();
      expect(painterOf(tester).selected, (4, 4), reason: 'precondition');

      await tester.tapAt(tester.getCenter(find.byType(NumberPad)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(painterOf(tester).selected, (4, 4),
          reason: 'the hidden pad neither swallows the tap into an action nor '
              'disturbs the selection');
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
