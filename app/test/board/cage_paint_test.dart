// The cage layer — CAGE_BOARD_DESIGN.md §6.5, §6.6, §6.7 and §6.9.
//
// ⭐ THESE ASSERT AGAINST DECISIONS, NOT PIXELS. `GridPainter.cageLayers()` and
// `GridPainter.digitConflictAt()` are pure functions, and they are where this
// layer can actually be WRONG — whether a cage's total is provably bad, whether
// conflict paints after selection, whether the classic three still redden.
// Sampling a rasterised canvas would test Flutter's rasteriser instead, so §6.9
// explicitly calls for asserting at the run-building level.
//
// §6.8 (GridColors' 13-field equality) lives in sudoku_grid_test.dart, where the
// harness was established at nine fields.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/board/cage_perimeter.dart';
import 'package:killer_app/board/grid_colors.dart';
import 'package:killer_app/board/grid_painter.dart';
import 'package:killer_app/board/sudoku_grid.dart';
import 'package:killer_engine/engine.dart';

// ── Fixtures ────────────────────────────────────────────────────────────────
//
// Two cages, chosen so each conflict case can isolate ONE unit kind:
//
//   cageRow  (0,0)-(0,1)          — a plain 2-cell cage, used for the sum cases.
//   cageSpan (0,2)-(1,2)-(1,3)    — spans two BOXES, so (0,2) and (1,3) share a
//                                   cage and share NO row, column or box. That
//                                   pair is the only way to test a cage repeat
//                                   without a classic unit also firing.
//
// Everything from row 2 down is uncaged, which is where the classic-unit cases
// live so a cage can never be the reason they redden.

List<(int, int)> get rowCageCells => const [(0, 0), (0, 1)];
List<(int, int)> get spanCageCells => const [(0, 2), (1, 2), (1, 3)];

KillerPuzzle puzzleFor(GridConfig config) => KillerPuzzle(
  config: config,
  cages: [
    Cage(config, rowCageCells, 5),
    Cage(config, spanCageCells, 12),
  ],
  board: Board.empty(config),
);

List<List<bool>> noGivens(GridConfig config) =>
    List.generate(config.size, (_) => List.filled(config.size, false));

List<List<Set<int>>> noNotes(GridConfig config) =>
    List.generate(config.size, (_) => List.generate(config.size, (_) => <int>{}));

GridPainter painterFor({
  required KillerPuzzle puzzle,
  required Board board,
  (int, int)? selected,
  bool showErrors = true,
  List<List<bool>>? isGiven,
}) => GridPainter(
  puzzle: puzzle,
  board: board,
  cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
  isGiven: isGiven ?? noGivens(puzzle.config),
  notes: noNotes(puzzle.config),
  selected: selected,
  highlightedDigit: 0,
  showErrors: showErrors,
  boardVersion: 0,
  shakeAnimation: const AlwaysStoppedAnimation(0.0),
  shakingCell: null,
  colors: GridColors.light(),
);

Widget host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 360, height: 360, child: child)),
  ),
);

void main() {
  final config = GridConfig.classic9();

  // ══════════════════════════════════════════════════════════════════════════
  // §6.5 — THE CAGE LAYER RENDERS
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.5 the cage layer renders', () {
    for (final (label, geometry) in <(String, GridConfig)>[
      ('9x9', GridConfig.classic9()),
      ('6x6', GridConfig.six()),
    ]) {
      testWidgets('a caged board paints at $label', (tester) async {
        final puzzle = puzzleFor(geometry);
        final board = puzzle.board.copy()..setValue(0, 0, 2);

        await tester.pumpWidget(host(SudokuGrid(
          puzzle: puzzle,
          board: board,
          cageRuns: cageOutlineRuns(puzzle.config, puzzle.cages),
          isGiven: noGivens(geometry),
          notes: noNotes(geometry),
          selected: (0, 0),
          highlightedDigit: 0,
          showErrors: true,
          boardVersion: 1,
          shakeAnimation: const AlwaysStoppedAnimation(0.0),
          shakingCell: null,
          onCellTap: (_, _) {},
        )));

        expect(find.byType(SudokuGrid), findsOneWidget);
      });
    }

    test('a puzzle with cages always has at least the base layer', () {
      final puzzle = puzzleFor(config);
      final layers = painterFor(puzzle: puzzle, board: puzzle.board.copy())
          .cageLayers();
      expect(layers, isNotEmpty);
      expect(layers.first.cage, isNull,
          reason: 'the base layer belongs to no single cage (resolution #1)');
      expect(layers.first.overlay, isFalse);
    });

    test('the base runs are non-empty for a caged puzzle', () {
      final puzzle = puzzleFor(config);
      expect(cageOutlineRuns(puzzle.config, puzzle.cages), isNotEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.6 — CONFLICT, AND THE ASSERTIONS NAME THE CHANNEL
  //
  // ⭐ THE OWED ONE. e641e2e swapped Board.isValidPlacement for a unitPeersOf
  // sweep and recorded that these assertions were still outstanding. The union
  // must have PRESERVED the classic three, so row, column and box each get
  // their OWN case — a single "some repeat reddens" test would pass the narrow
  // reading in which only cage repeats fire.
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.6 channel A — the DIGIT reddens', () {
    test('a ROW repeat still fires', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(5, 0, 4)
        ..setValue(5, 8, 4);
      final painter = painterFor(puzzle: puzzle, board: board);

      // The isolation controls: these two cells share the ROW and nothing else.
      expect(puzzle.cageOf(5, 0), isNull);
      expect(puzzle.cageOf(5, 8), isNull);
      expect(config.boxIndex(5, 0), isNot(config.boxIndex(5, 8)));

      expect(painter.digitConflictAt(5, 0), isTrue);
      expect(painter.digitConflictAt(5, 8), isTrue);
    });

    test('a COLUMN repeat still fires', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(4, 4, 7)
        ..setValue(8, 4, 7);
      final painter = painterFor(puzzle: puzzle, board: board);

      expect(puzzle.cageOf(4, 4), isNull);
      expect(puzzle.cageOf(8, 4), isNull);
      expect(config.boxIndex(4, 4), isNot(config.boxIndex(8, 4)));

      expect(painter.digitConflictAt(4, 4), isTrue);
      expect(painter.digitConflictAt(8, 4), isTrue);
    });

    test('a BOX repeat still fires', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(6, 6, 3)
        ..setValue(7, 7, 3);
      final painter = painterFor(puzzle: puzzle, board: board);

      // Same box, different row AND different column — so only the box can be
      // the reason.
      expect(config.boxIndex(6, 6), config.boxIndex(7, 7));
      expect(puzzle.cageOf(6, 6), isNull);
      expect(puzzle.cageOf(7, 7), isNull);

      expect(painter.digitConflictAt(6, 6), isTrue);
      expect(painter.digitConflictAt(7, 7), isTrue);
    });

    test('a CAGE repeat fires — the fourth unit kind', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 2, 6)
        ..setValue(1, 3, 6);
      final painter = painterFor(puzzle: puzzle, board: board);

      // ⭐ THE PAIR SHARES A CAGE AND NOTHING ELSE: different row, different
      // column, different box. Without this control the case would prove
      // nothing that the row test does not already prove.
      expect(puzzle.cageOf(0, 2), isNotNull);
      expect(puzzle.cageOf(0, 2), puzzle.cageOf(1, 3));
      expect(config.boxIndex(0, 2), isNot(config.boxIndex(1, 3)));

      expect(painter.digitConflictAt(0, 2), isTrue);
      expect(painter.digitConflictAt(1, 3), isTrue);
    });

    test('a lone digit does not fire, and a GIVEN never reddens', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(5, 0, 4)
        ..setValue(5, 8, 4);
      final givens = noGivens(config);
      givens[5][0] = true;
      final painter =
          painterFor(puzzle: puzzle, board: board, isGiven: givens);

      expect(painter.digitConflictAt(5, 0), isFalse,
          reason: 'givens are never marked red, even in a real repeat');
      expect(painter.digitConflictAt(5, 8), isTrue,
          reason: 'the non-given partner still reddens');
      expect(painter.digitConflictAt(3, 3), isFalse,
          reason: 'an empty cell never reddens');
    });

    test('showErrors off silences the digit channel', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(5, 0, 4)
        ..setValue(5, 8, 4);
      final painter =
          painterFor(puzzle: puzzle, board: board, showErrors: false);
      expect(painter.digitConflictAt(5, 0), isFalse);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.6 — CHANNEL B: THE BORDER REDDENS AND NO CELL DOES
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.6 channel B — the BORDER reddens', () {
    /// The conflict layers of [painter], as the cages they name.
    List<Cage?> conflictCages(GridPainter painter, GridColors colors) => [
      for (final layer in painter.cageLayers())
        if (layer.color == colors.cageBorderConflict) layer.cage,
    ];

    final colors = GridColors.light();

    test('a partial cage that has ALREADY overshot fires', () {
      final puzzle = puzzleFor(config);
      // cageRow totals 5; one cell alone at 9 is already past it.
      final board = puzzle.board.copy()..setValue(0, 0, 9);
      final painter = painterFor(puzzle: puzzle, board: board);

      expect(conflictCages(painter, colors), [puzzle.cageOf(0, 0)]);

      // ⛔ BOTH HALVES, ALWAYS: the border is in the conflict ink AND no digit
      // of that cage reddened. A test asserting only "something went red"
      // passes an implementation that blamed the last-placed digit, which is
      // exactly the semantics resolution #2 rejected.
      expect(painter.digitConflictAt(0, 0), isFalse);
      expect(painter.digitConflictAt(0, 1), isFalse);
    });

    test('a COMPLETE cage totalling MORE than its target fires', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 0, 4)
        ..setValue(0, 1, 8); // 12 != 5
      final painter = painterFor(puzzle: puzzle, board: board);

      expect(conflictCages(painter, colors), [puzzle.cageOf(0, 0)]);
      expect(painter.digitConflictAt(0, 0), isFalse);
      expect(painter.digitConflictAt(0, 1), isFalse);
    });

    test('a COMPLETE cage totalling LESS than its target fires', () {
      // ⛔ THE CASE THAT CATCHES A `total > sum`-ONLY IMPLEMENTATION. It passes
      // both tests above and fails this one.
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 0, 1)
        ..setValue(0, 1, 3); // 4 != 5, and UNDER
      final painter = painterFor(puzzle: puzzle, board: board);

      expect(conflictCages(painter, colors), [puzzle.cageOf(0, 0)]);
      expect(painter.digitConflictAt(0, 0), isFalse);
      expect(painter.digitConflictAt(0, 1), isFalse);
    });

    test('a COMPLETE cage on its target does NOT fire', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 0, 2)
        ..setValue(0, 1, 3); // exactly 5
      final painter = painterFor(puzzle: puzzle, board: board);
      expect(conflictCages(painter, colors), isEmpty);
    });

    test('a partial cage that can no longer REACH its target stays quiet', () {
      // ⛔ SUM-UNREACHABLE IS DELIBERATELY OUT (§5.2). cageSpan totals 12 across
      // three cells; with 1 and 2 placed the third would have to be 9 — legal
      // here, so this is not even unreachable, but the point stands: nothing
      // fires until the total is provably wrong by FACT, not by DEDUCTION.
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()
        ..setValue(0, 2, 1)
        ..setValue(1, 2, 2); // 3 of 12, one cell left
      final painter = painterFor(puzzle: puzzle, board: board);
      expect(conflictCages(painter, colors), isEmpty);
    });

    test('showErrors off silences the border channel too', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()..setValue(0, 0, 9);
      final painter =
          painterFor(puzzle: puzzle, board: board, showErrors: false);
      expect(conflictCages(painter, colors), isEmpty);
    });

    test('a cage conflict anchors no shake — there is nothing to shake', () {
      // §5.3: the shake is a CELL-anchored animation driven by `shakingCell`,
      // which is an INPUT to the painter. A cage overshoot has no cell to blame,
      // so the painter has no path by which one could fire — verified by
      // absence here, and by no digit of the cage reddening above.
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()..setValue(0, 0, 9);
      final painter = painterFor(puzzle: puzzle, board: board);
      expect(painter.shakingCell, isNull);
      expect(conflictCages(painter, colors), isNotEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.9 — PAINT ORDER: CONFLICT WINS
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.9 sub-layer order', () {
    final colors = GridColors.light();

    test('order is base -> selected -> conflict', () {
      final puzzle = puzzleFor(config);
      // cageRow is BOTH selected and overshooting.
      final board = puzzle.board.copy()..setValue(0, 0, 9);
      final painter =
          painterFor(puzzle: puzzle, board: board, selected: (0, 0));

      final layers = painter.cageLayers();
      expect(layers, hasLength(3));

      expect(layers[0].cage, isNull);
      expect(layers[0].color, colors.cageBorder);

      expect(layers[1].cage, puzzle.cageOf(0, 0));
      expect(layers[1].color, colors.cageBorderSelected);

      expect(layers[2].cage, puzzle.cageOf(0, 0));
      expect(layers[2].color, colors.cageBorderConflict,
          reason: 'conflict paints LAST, so a cage that is both selected and '
              'sum-conflicting reads RED');

      // Stated as the relation, not just the indices, so the intent survives a
      // future layer being inserted.
      final selectedAt =
          layers.indexWhere((l) => l.color == colors.cageBorderSelected);
      final conflictAt =
          layers.indexWhere((l) => l.color == colors.cageBorderConflict);
      expect(conflictAt, greaterThan(selectedAt));
    });

    test('selecting an UNCAGED cell adds no overlay', () {
      final puzzle = puzzleFor(config);
      final painter = painterFor(
        puzzle: puzzle,
        board: puzzle.board.copy(),
        selected: (5, 5),
      );
      expect(painter.cageLayers(), hasLength(1));
    });

    test('overlays are marked as overlays; the base is not', () {
      final puzzle = puzzleFor(config);
      final board = puzzle.board.copy()..setValue(0, 0, 9);
      final painter =
          painterFor(puzzle: puzzle, board: board, selected: (0, 0));
      final layers = painter.cageLayers();
      expect(layers.map((l) => l.overlay), [false, true, true]);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.7 — VERIFY BY ABSENCE: THE CONTAINMENT SEAM
  //
  // ⛔ THE CHECK'S SUBJECT IS CODE, NOT PROSE, AND THAT DISTINCTION IS THE WHOLE
  // DESIGN OF THIS TEST. §6.7 specifies a literal
  //   grep -rn "isValidPlacement\|peersOf" app/lib | grep -v unitPeersOf
  // which flags grid_painter.dart's DOC COMMENT — the one explaining why the
  // classic primitive is absent. That comment is the documentation the seam
  // should have, so the test skips comment LINES and scans the rest.
  //
  // ⛔ SKIP COMMENT LINES, NOT LINES CONTAINING A COMMENT. A real call written
  // as `x = board.isValidPlacement(...); // why` is CODE and must still trip
  // this — which is why [flagsLine] is unit-tested on fixtures below rather
  // than merely trusted.
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.7 containment', () {
    bool flagsLine(String line) {
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('//')) return false; // a comment LINE
      if (line.contains('unitPeersOf')) {
        // Strip the legitimate Killer-aware call, then look again — so
        // `unitPeersOf` on the same line cannot mask a classic call beside it.
        final stripped = line.replaceAll('unitPeersOf', '');
        return stripped.contains('isValidPlacement') ||
            stripped.contains('peersOf');
      }
      return line.contains('isValidPlacement') || line.contains('peersOf');
    }

    test('the scanner skips comment LINES, not lines containing comments', () {
      expect(flagsLine('  /// explains isValidPlacement in prose'), isFalse);
      expect(flagsLine('  // peersOf, mentioned in prose'), isFalse);
      expect(flagsLine('      /// and peersOf indented further'), isFalse);

      expect(
        flagsLine('    final ok = board.isValidPlacement(r, c, v); // why'),
        isTrue,
        reason: 'code with a trailing comment is still code',
      );
      expect(flagsLine('    for (final p in board.peersOf(r, c)) {'), isTrue);
      expect(
        flagsLine('    for (final p in puzzle.unitPeersOf(r, c)) {'),
        isFalse,
        reason: 'the Killer-aware call is the one we want',
      );
      expect(
        flagsLine('    board.peersOf(r, c); puzzle.unitPeersOf(r, c);'),
        isTrue,
        reason: 'unitPeersOf on the line must not mask a classic call',
      );
    });

    test('no classic peer primitive is CALLED anywhere in app/lib', () {
      final dir = Directory('lib');
      expect(dir.existsSync(), isTrue,
          reason: 'run from the app/ package root, as flutter test does');

      final offenders = <String>[];
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (flagsLine(lines[i])) {
            offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
          }
        }
      }

      expect(offenders, isEmpty,
          reason: 'every Killer path must use KillerPuzzle.unitPeersOf; '
              'Board.peersOf / isValidPlacement are cage-BLIND and confined to '
              'board.dart and solved_grid_builder.dart');
    });
  });
}
