// The ported render substrate — step 2a.
//
// Pumps SudokuGrid DIRECTLY. There is no GameScreen in Killer to host it, which
// makes this the honest test today, exactly as widget_test pumps SudokuApp
// directly because there is no AuthGate yet.
//
// ⛔ WHAT THIS DOES NOT PROVE, STATED SO IT IS NOT ASSUMED: nothing here asserts
// the CONFLICT INK. The port swapped Board.isValidPlacement for a unitPeersOf
// sweep, and the assertions that the classic three still redden and that a cage
// repeat now reddens too are CAGE_BOARD_DESIGN.md §6.6's — app-side, and owed in
// 2b. The conflict branch below is EXERCISED (a repeated digit with showErrors
// on, so the code path runs) but its colour is unverified.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/board/cage_perimeter.dart';
import 'package:killer_app/board/grid_colors.dart';
import 'package:killer_app/board/grid_painter.dart';
import 'package:killer_app/board/sudoku_grid.dart';
import 'package:killer_engine/engine.dart';

/// A puzzle with a couple of real cages.
///
/// `KillerPuzzle` is deliberately permissive about coverage — its doc comment
/// says cages need NOT cover every cell — and its `solution` is optional, so a
/// small fixture is legal at both geometries. The cells used are in-bounds for
/// 6×6 and 9×9 alike, and both sums sit inside both achievable ranges.
KillerPuzzle puzzleFor(GridConfig config) => KillerPuzzle(
  config: config,
  cages: [
    Cage(config, const [(0, 0), (0, 1)], 5),
    Cage(config, const [(1, 0), (1, 1)], 7),
  ],
  board: Board.empty(config),
);

List<List<bool>> noGivens(GridConfig config) =>
    List.generate(config.size, (_) => List.filled(config.size, false));

List<List<Set<int>>> noNotes(GridConfig config) =>
    List.generate(config.size, (_) => List.generate(config.size, (_) => <int>{}));

/// A bounded 360×360 box, so the LayoutBuilder has finite constraints and
/// cellSize is a round number: 40 at 9×9, 60 at 6×6.
Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 360, height: 360, child: child),
        ),
      ),
    );

/// The painter the widget actually built, found by type rather than by position
/// — MaterialApp puts several other CustomPaints in the tree.
GridPainter painterOf(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is GridPainter),
  );
  return paint.painter! as GridPainter;
}

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // RENDERING — both geometries, since config now comes from puzzle.config
  // ══════════════════════════════════════════════════════════════════════════
  group('SudokuGrid renders', () {
    for (final (label, config) in <(String, GridConfig)>[
      ('9x9', GridConfig.classic9()),
      ('6x6', GridConfig.six()),
    ]) {
      testWidgets('at $label', (tester) async {
        final puzzle = puzzleFor(config);
        await tester.pumpWidget(host(SudokuGrid(
          puzzle: puzzle,
          board: puzzle.board.copy(),
          cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
          isGiven: noGivens(config),
          notes: noNotes(config),
          selected: null,
          highlightedDigit: 0,
          showErrors: true,
          boardVersion: 0,
          shakeAnimation: const AlwaysStoppedAnimation(0.0),
          shakingCell: null,
          onCellTap: (_, _) {},
        )));

        expect(find.byType(SudokuGrid), findsOneWidget);
        expect(painterOf(tester).config.size, config.size,
            reason: 'geometry is derived from puzzle.config, not passed');
      });
    }

    testWidgets('with values, notes, a selection and a conflict', (tester) async {
      // Exercises every branch of paint(): the three phase-1 fills, both
      // phase-3 content paths, the shake offset, and the conflict path.
      final config = GridConfig.classic9();
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 0, 5)
        ..setValue(0, 5, 5) // a ROW repeat, in no shared cage
        ..setValue(4, 4, 3);
      final notes = noNotes(config);
      notes[8][8] = {1, 5, 9};
      final givens = noGivens(config);
      givens[4][4] = true;

      await tester.pumpWidget(host(SudokuGrid(
        puzzle: puzzle,
        board: board,
        cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
        isGiven: givens,
        notes: notes,
        selected: (0, 0),
        highlightedDigit: 5,
        showErrors: true,
        boardVersion: 1,
        shakeAnimation: const AlwaysStoppedAnimation(2.0),
        shakingCell: (0, 0),
        onCellTap: (_, _) {},
      )));

      expect(find.byType(SudokuGrid), findsOneWidget);
    });

    // ⛔ THREE TESTS, ONE PUMP EACH — AND THAT IS A FIX, NOT A STYLE CHOICE.
    // These were one test pumping three times, and it FAILED on the second
    // assertion: MaterialApp and SudokuGrid keep their element identity across
    // pumps, so changing the host's brightness did not re-propagate the Theme
    // dependency and the painter kept the light set. Diagnosed rather than
    // guessed — a fresh dark-only mount resolved dark correctly, and two
    // GridColors.dark() instances compared equal, so neither the colours nor
    // the widget were at fault.
    //
    // ⚠️ DO NOT MERGE THESE BACK INTO ONE TEST WITH SEQUENTIAL PUMPS. Three
    // independent mounts cannot share stale Theme state by construction; a
    // single test with distinct Keys per pump merely avoids the trap, and the
    // next edit that drops a Key silently restores it.
    Widget colourProbe({required bool wallpaperActive}) {
      final config = GridConfig.classic9();
      final puzzle = puzzleFor(config);
      return SudokuGrid(
        puzzle: puzzle,
        board: puzzle.board.copy(),
        cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
        isGiven: noGivens(config),
        notes: noNotes(config),
        selected: null,
        highlightedDigit: 0,
        showErrors: false,
        boardVersion: 0,
        shakeAnimation: const AlwaysStoppedAnimation(0.0),
        shakingCell: null,
        onCellTap: (_, _) {},
        wallpaperActive: wallpaperActive,
      );
    }

    testWidgets('a light theme selects the light set', (tester) async {
      await tester.pumpWidget(host(colourProbe(wallpaperActive: false)));
      expect(painterOf(tester).colors, GridColors.light());
    });

    testWidgets('a dark theme selects the dark set', (tester) async {
      await tester.pumpWidget(host(
        colourProbe(wallpaperActive: false),
        brightness: Brightness.dark,
      ));
      expect(painterOf(tester).colors, GridColors.dark());
    });

    testWidgets('an active wallpaper overrides the theme brightness',
        (tester) async {
      // The wallpaper set fills both slots and wins over an explicitly light
      // theme, as in Splendid.
      await tester.pumpWidget(host(
        colourProbe(wallpaperActive: true),
        brightness: Brightness.light,
      ));
      expect(painterOf(tester).colors, GridColors.wallpaper());
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // HIT-TESTING — §1.1's SECOND cs derivation, the one in the widget
  // ══════════════════════════════════════════════════════════════════════════
  group('SudokuGrid hit-testing', () {
    testWidgets('a tap maps to the cell under it', (tester) async {
      final config = GridConfig.classic9(); // 360 / 9 => cellSize 40
      final puzzle = puzzleFor(config);
      final taps = <(int, int)>[];

      await tester.pumpWidget(host(SudokuGrid(
        puzzle: puzzle,
        board: puzzle.board.copy(),
        cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
        isGiven: noGivens(config),
        notes: noNotes(config),
        selected: null,
        highlightedDigit: 0,
        showErrors: false,
        boardVersion: 0,
        shakeAnimation: const AlwaysStoppedAnimation(0.0),
        shakingCell: null,
        onCellTap: (r, c) => taps.add((r, c)),
      )));

      final origin = tester.getTopLeft(find.byType(SudokuGrid));
      // dx picks the COLUMN and dy the ROW — swapping them is the classic
      // transposition bug, and a non-square offset is what catches it.
      await tester.tapAt(origin + const Offset(50, 90));
      expect(taps, [(2, 1)]);

      // Near both corners, deliberately a pixel inside so the assertion is
      // about the mapping and not about exact edge inclusion.
      await tester.tapAt(origin + const Offset(1, 1));
      await tester.tapAt(origin + const Offset(358, 358));
      expect(taps, [(2, 1), (0, 0), (8, 8)]);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.8 (at 13 fields) — THE SILENT-REPAINT GUARD
  //
  // ⛔ ONE FIELD AT A TIME, NOT ONE REPRESENTATIVE. GridColors' equality is
  // hand-written, and GridPainter.shouldRepaint compares two of them — so a
  // field present in the class but missing from == means a colour change stops
  // triggering a repaint: switch theme or wallpaper and the board keeps its old
  // ink. A single representative case passes while the field added LAST is
  // missing, which is exactly the one most likely to be forgotten.
  //
  // ⚠️ AT THIRTEEN SINCE 2b — cageBorder, cageBorderSelected,
  // cageBorderConflict and cageSumText joined the nine.
  // ══════════════════════════════════════════════════════════════════════════
  group('GridColors equality', () {
    const sentinel = Color(0xFF00FF00);

    GridColors variant(
      GridColors b, {
      Color? zoneHighlight,
      Color? selectedCell,
      Color? sameNumberHighlight,
      Color? noteText,
      Color? thinLine,
      Color? thickLine,
      Color? givenText,
      Color? enteredText,
      Color? conflictText,
      Color? cageBorder,
      Color? cageBorderSelected,
      Color? cageBorderConflict,
      Color? cageSumText,
    }) => GridColors(
      zoneHighlight: zoneHighlight ?? b.zoneHighlight,
      selectedCell: selectedCell ?? b.selectedCell,
      sameNumberHighlight: sameNumberHighlight ?? b.sameNumberHighlight,
      noteText: noteText ?? b.noteText,
      thinLine: thinLine ?? b.thinLine,
      thickLine: thickLine ?? b.thickLine,
      givenText: givenText ?? b.givenText,
      enteredText: enteredText ?? b.enteredText,
      conflictText: conflictText ?? b.conflictText,
      cageBorder: cageBorder ?? b.cageBorder,
      cageBorderSelected: cageBorderSelected ?? b.cageBorderSelected,
      cageBorderConflict: cageBorderConflict ?? b.cageBorderConflict,
      cageSumText: cageSumText ?? b.cageSumText,
    );

    final base = GridColors.light();
    final fields = <(String, GridColors, Color Function(GridColors))>[
      ('zoneHighlight', variant(base, zoneHighlight: sentinel),
          (g) => g.zoneHighlight),
      ('selectedCell', variant(base, selectedCell: sentinel),
          (g) => g.selectedCell),
      ('sameNumberHighlight', variant(base, sameNumberHighlight: sentinel),
          (g) => g.sameNumberHighlight),
      ('noteText', variant(base, noteText: sentinel), (g) => g.noteText),
      ('thinLine', variant(base, thinLine: sentinel), (g) => g.thinLine),
      ('thickLine', variant(base, thickLine: sentinel), (g) => g.thickLine),
      ('givenText', variant(base, givenText: sentinel), (g) => g.givenText),
      ('enteredText', variant(base, enteredText: sentinel),
          (g) => g.enteredText),
      ('conflictText', variant(base, conflictText: sentinel),
          (g) => g.conflictText),
      // ── The four cage fields (2b) ───────────────────────────────────────
      ('cageBorder', variant(base, cageBorder: sentinel), (g) => g.cageBorder),
      ('cageBorderSelected', variant(base, cageBorderSelected: sentinel),
          (g) => g.cageBorderSelected),
      // ⛔ THE ONE MOST LIKELY TO BE FORGOTTEN — it was added last, and omitting
      // it from == means the cage's conflict ink stops repainting on a theme
      // change while every other colour still updates.
      ('cageBorderConflict', variant(base, cageBorderConflict: sentinel),
          (g) => g.cageBorderConflict),
      ('cageSumText', variant(base, cageSumText: sentinel),
          (g) => g.cageSumText),
    ];

    test('the harness covers every field the class has', () {
      expect(fields.length, 13,
          reason: 'nine at 2a, thirteen once the cage layer landed');
    });

    for (final (name, differing, read) in fields) {
      test('== and hashCode cover $name', () {
        expect(read(base), isNot(sentinel),
            reason: 'the sentinel must really differ from the base value, or '
                'this case proves nothing');
        expect(differing, isNot(base),
            reason: '$name is missing from operator ==');
        // hashCode inequality is not guaranteed by the general contract, but
        // Object.hash over these fixed inputs is deterministic — an equal hash
        // here means the field was left out of hashCode.
        expect(differing.hashCode, isNot(base.hashCode),
            reason: '$name is missing from hashCode');
      });
    }

    test('identical construction compares equal, and the sets differ', () {
      expect(GridColors.light(), GridColors.light());
      expect(GridColors.light().hashCode, GridColors.light().hashCode);
      expect(GridColors.light(), isNot(GridColors.dark()));
      expect(GridColors.dark(), isNot(GridColors.wallpaper()),
          reason: 'wallpaper differs from dark in the two line colours');
    });
  });
}
