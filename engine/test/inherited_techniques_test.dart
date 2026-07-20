import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE TWO AXES (see the step-5 design and unit.dart's note)
//
// A technique can be routed through the flat unit list only if BOTH hold:
//
//   1. GEOMETRY — it asks only "which cells share a unit", never "which cells
//      of THIS box lie in row 3". Pointing pair fails this and stays on direct
//      GridConfig geometry (Commit J).
//
//   2. COMPLETENESS — its justification does not assume the unit contains
//      every digit. The HIDDEN family is pigeonhole reasoning ("v must be
//      somewhere in this unit, and only one cell can hold it"), which is
//      simply FALSE for a cage: a 3-cell cage holds 3 of the 9 digits, so v
//      may not belong to it at all. The NAKED family needs only no-repeat,
//      which cages do have.
//
//               | flat-set OK | holds every digit | safe on cages
//   naked single|  cell-local |        n/a        |     n/a
//   hidden singl|     yes     |     REQUIRED      |     NO
//   naked pair  |     yes     |       no          |     YES  (Commit J)
//   hidden pair |     yes     |     REQUIRED      |     NO   (Commit J)
//   pointing    |     NO      |     REQUIRED      |     NO   (Commit J)
//
// `Unit.holdsEveryDigit` is the filter the hidden family applies. The test
// that guards it is `hidden single must NOT fire on a partial cage` below —
// a naive allUnits() implementation passes every other test in this file and
// fails only that one.
// ═══════════════════════════════════════════════════════════════════════════

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

const _nakedSingle = NakedSingle();
const _hiddenSingle = HiddenSingle();
const _nakedPair = NakedPair();
const _hiddenPair = HiddenPair();
const _pointingPair = PointingPair();

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

KillerPuzzle _uncaged(GridConfig cfg, {Board? board}) => KillerPuzzle(
      config: cfg,
      cages: const [],
      board: board ?? Board.empty(cfg),
    );

/// A 9x9 whose only cage is the 2-cell {(0,0),(0,1)} summing to 3 — the
/// smallest cage that can carry the completeness counterexample.
KillerPuzzle _twoCellCage9() => KillerPuzzle(
      config: _nine,
      cages: [Cage(_nine, [(0, 0), (0, 1)], 3)],
      board: Board.empty(_nine),
    );

/// A 9x9 whose only cage is L-shaped across two boxes:
///     (0,2),(1,2) in box 0  |  (1,3),(1,4) in box 1
/// (0,2) and (1,3) share no row, no column and no box — ONLY this cage.
KillerPuzzle _boxCrossingCage9() => KillerPuzzle(
      config: _nine,
      cages: [
        Cage(_nine, [(0, 2), (1, 2), (1, 3), (1, 4)], 20),
      ],
      board: Board.empty(_nine),
    );

/// The 6x6 equivalent, with rectangular 2x3 boxes:
///     (0,2),(1,2) in box 0  |  (1,3) in box 1
KillerPuzzle _boxCrossingCage6() => KillerPuzzle(
      config: _six,
      cages: [
        Cage(_six, [(0, 2), (1, 2), (1, 3)], 10),
      ],
      board: Board.empty(_six),
    );

/// A 9x9 whose only cage is the 3-cell {(0,0),(0,1),(0,2)} summing to 6 —
/// so its digits must be exactly {1,2,3}. Carries the hidden-pair
/// completeness counterexample.
KillerPuzzle _threeCellCage9() => KillerPuzzle(
      config: _nine,
      cages: [
        Cage(_nine, [(0, 0), (0, 1), (0, 2)], 6),
      ],
      board: Board.empty(_nine),
    );

/// Narrows ([row], [col]) down to exactly [keep], via the normal elimination
/// path so nothing bypasses CandidateGrid's choke point.
void _restrictTo(CandidateGrid grid, int row, int col, Set<int> keep) {
  for (final d in grid.config.digits) {
    if (!keep.contains(d)) grid.eliminate(row, col, d);
  }
}

/// Every cell's candidate set, for proving a no-op really changed nothing.
List<Set<int>> _snapshot(CandidateGrid grid) => [
      for (int r = 0; r < grid.config.size; r++)
        for (int c = 0; c < grid.config.size; c++) {...grid.candidates(r, c)},
    ];

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  // The predicate the hidden family filters on. Rows, columns and boxes hold
  // every digit by definition; a cage does so only if it spans the whole grid.
  // ─────────────────────────────────────────────────────────────────────────
  group('Unit.holdsEveryDigit', () {
    test('9x9: rows, columns and boxes all hold every digit', () {
      final p = _uncaged(_nine);
      for (final unit in p.allUnits) {
        expect(unit.holdsEveryDigit(_nine.size), isTrue, reason: '$unit');
      }
    });

    test('6x6: rows, columns and boxes all hold every digit', () {
      final p = _uncaged(_six);
      for (final unit in p.allUnits) {
        expect(unit.holdsEveryDigit(_six.size), isTrue, reason: '$unit');
      }
    });

    test('a small cage does NOT hold every digit', () {
      final p = _twoCellCage9();
      final cageUnit =
          p.allUnits.firstWhere((u) => u.kind == UnitKind.cage);
      expect(cageUnit.size, 2);
      expect(cageUnit.holdsEveryDigit(_nine.size), isFalse);
    });

    test('a cage spanning a whole row DOES hold every digit', () {
      // 9 cells must total 45 — the only legal sum for a full-width cage.
      final cfg = _nine;
      final p = KillerPuzzle(
        config: cfg,
        cages: [Cage(cfg, [for (int c = 0; c < 9; c++) (0, c)], 45)],
        board: Board.empty(cfg),
      );
      final cageUnit =
          p.allUnits.firstWhere((u) => u.kind == UnitKind.cage);
      expect(cageUnit.size, 9);
      expect(cageUnit.holdsEveryDigit(cfg.size), isTrue,
          reason: 'the filter is about SIZE, not about being a cage');
    });

    test('6x6: a full-width cage holds every digit', () {
      final p = KillerPuzzle(
        config: _six,
        cages: [Cage(_six, [for (int c = 0; c < 6; c++) (0, c)], 21)],
        board: Board.empty(_six),
      );
      final cageUnit =
          p.allUnits.firstWhere((u) => u.kind == UnitKind.cage);
      expect(cageUnit.holdsEveryDigit(_six.size), isTrue);
    });
  });

  group('NakedSingle', () {
    test('places a cell that has exactly one candidate', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 4, 4, {9});

      expect(_nakedSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(4, 4), 9);
    });

    test('placement propagates to unit peers', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 4, 4, {9});
      _nakedSingle.apply(grid);

      expect(grid.candidates(4, 0), isNot(contains(9)), reason: 'row peer');
      expect(grid.candidates(0, 4), isNot(contains(9)), reason: 'column peer');
      expect(grid.candidates(3, 3), isNot(contains(9)), reason: 'box peer');
    });

    test('returns false on a grid with no naked single', () {
      final grid = CandidateGrid(_uncaged(_nine));
      expect(_nakedSingle.apply(grid), isFalse,
          reason: 'every cell still holds all nine digits');
    });

    // ───────────────────────────────────────────────────────────────────────
    // THE SINGLETON-SEEDING TRAP. CandidateGrid seeds a PLACED cell as the
    // singleton {value} (Commit F, a deliberate departure from Splendid, which
    // seeded placed cells as {}). So "exactly one candidate" is true of every
    // placed cell, and a naked single that does not guard on isEmpty would
    // fire on them forever — the grader's fixpoint loop would never terminate.
    // ───────────────────────────────────────────────────────────────────────
    test('does NOT fire on placed cells (fully solved board)', () {
      final grid = CandidateGrid(
        _uncaged(_six, board: Board.fromList(_six, _solved6)),
      );
      // Every cell is placed, so every cell has exactly one candidate.
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          expect(grid.candidateCount(r, c), 1, reason: '($r,$c) is placed');
        }
      }
      expect(_nakedSingle.apply(grid), isFalse,
          reason: 'placed cells are not naked singles — guard on isEmpty');
    });

    test('does NOT fire on a placed cell among empty ones', () {
      final board = Board.empty(_nine)..setValue(0, 0, 5);
      final grid = CandidateGrid(_uncaged(_nine, board: board));

      expect(grid.candidateCount(0, 0), 1, reason: 'placed → singleton');
      expect(_nakedSingle.apply(grid), isFalse,
          reason: 'no EMPTY cell is down to one candidate');
      expect(grid.board.valueAt(0, 0), 5, reason: 'unchanged');
    });

    test('a false return changes nothing', () {
      final grid = CandidateGrid(_uncaged(_nine));
      final before = _snapshot(grid);
      expect(_nakedSingle.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('fires once per call', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 4, 4, {9});
      _restrictTo(grid, 0, 0, {1});

      expect(_nakedSingle.apply(grid), isTrue);
      expect(_nakedSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 0), 1);
      expect(grid.board.valueAt(4, 4), 9);
    });

    test('has a name', () => expect(_nakedSingle.name, isNotEmpty));
  });

  group('HiddenSingle fires on complete units', () {
    test('row: a digit left in only one cell of the row is placed', () {
      final grid = CandidateGrid(_uncaged(_nine));
      for (int c = 1; c < 9; c++) {
        grid.eliminate(0, c, 5);
      }
      expect(_hiddenSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 0), 5);
    });

    test('column: a digit left in only one cell of the column is placed', () {
      final grid = CandidateGrid(_uncaged(_nine));
      for (int r = 1; r < 9; r++) {
        grid.eliminate(r, 3, 7);
      }
      expect(_hiddenSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 3), 7);
    });

    test('box: a digit left in only one cell of the box is placed', () {
      final grid = CandidateGrid(_uncaged(_nine));
      // Box 4 is rows 3-5 x cols 3-5. Clear 6 from all of it but (4,4).
      for (int r = 3; r <= 5; r++) {
        for (int c = 3; c <= 5; c++) {
          if (r == 4 && c == 4) continue;
          grid.eliminate(r, c, 6);
        }
      }
      expect(_hiddenSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(4, 4), 6);
    });

    test('returns false when no digit is cornered', () {
      final grid = CandidateGrid(_uncaged(_nine));
      expect(_hiddenSingle.apply(grid), isFalse);
    });

    test('a false return changes nothing', () {
      final grid = CandidateGrid(_uncaged(_nine));
      final before = _snapshot(grid);
      expect(_hiddenSingle.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('has a name', () => expect(_hiddenSingle.name, isNotEmpty));
  });

  // ───────────────────────────────────────────────────────────────────────
  // The singleton-seeding trap again, this time for the hidden family. On a
  // placed cell, the placed digit has been eliminated from every unit peer —
  // so within that unit the digit is a candidate in EXACTLY ONE cell, the
  // placed one. Without an isEmpty guard, hidden single "finds" it, re-places
  // it, reports progress, and the grader's fixpoint loop never terminates.
  // ───────────────────────────────────────────────────────────────────────
  group('HiddenSingle ignores already-placed cells', () {
    test('a single placed digit does not look like a hidden single', () {
      final board = Board.empty(_nine)..setValue(0, 0, 5);
      final grid = CandidateGrid(_uncaged(_nine, board: board));

      // The setup really does corner digit 5 on a placed cell.
      final fivesInRow0 = [
        for (int c = 0; c < 9; c++)
          if (grid.candidates(0, c).contains(5)) c,
      ];
      expect(fivesInRow0, [0], reason: 'only the placed cell can hold 5');

      expect(_hiddenSingle.apply(grid), isFalse,
          reason: 'the one cell that can hold 5 is already placed');
    });

    test('a fully solved board yields no hidden single', () {
      final grid = CandidateGrid(
        _uncaged(_six, board: Board.fromList(_six, _solved6)),
      );
      expect(_hiddenSingle.apply(grid), isFalse);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE COMPLETENESS TRAP — the test a naive allUnits() implementation fails
  // and every other test in this file passes.
  //
  // Cage {(0,0),(0,1)} sums to 3, so its digits are {1,2}. Candidates are
  // narrowed to (0,0)={1,2} and (0,1)={1,2,3}. Digit 3 is now a candidate in
  // EXACTLY ONE cell of the cage.
  //
  // Hidden single's reasoning is "3 must be somewhere in this unit, and only
  // one cell can hold it, so it goes there." For a row/column/box that is
  // sound. For this cage it is FALSE — 3 need not be in the cage at all, and
  // here it demonstrably is not, since two cells summing to 3 must be 1 and 2.
  //
  // Routing cages through hidden single therefore places a digit the puzzle
  // forbids. The fix is Unit.holdsEveryDigit, and this is its guard.
  // ═════════════════════════════════════════════════════════════════════════
  group('HiddenSingle must NOT fire on a partial cage', () {
    late KillerPuzzle puzzle;
    late CandidateGrid grid;

    setUp(() {
      puzzle = _twoCellCage9();
      grid = CandidateGrid(puzzle);
      _restrictTo(grid, 0, 0, {1, 2});
      _restrictTo(grid, 0, 1, {1, 2, 3});
    });

    test('the setup really would trip a naive implementation', () {
      final cageUnit =
          puzzle.allUnits.firstWhere((u) => u.kind == UnitKind.cage);

      // Digit 3 is cornered inside the cage...
      final cellsHoldingThree = cageUnit.cells
          .where((cell) => grid.candidates(cell.$1, cell.$2).contains(3))
          .toList();
      expect(cellsHoldingThree, [(0, 1)],
          reason: 'exactly one cage cell can hold 3 — the trap is armed');

      // ...but the cage does not hold every digit, so pigeonhole does not
      // apply and the conclusion "therefore (0,1) is 3" is invalid.
      expect(cageUnit.holdsEveryDigit(_nine.size), isFalse);
    });

    test('no complete unit is offering a hidden single here', () {
      // Proves a false return below means "the cage was skipped", not "some
      // other unit fired first and masked the cage".
      for (final unit in puzzle.allUnits) {
        if (!unit.holdsEveryDigit(_nine.size)) continue;
        for (final d in _nine.digits) {
          final holders = unit.cells
              .where((cell) => grid.candidates(cell.$1, cell.$2).contains(d))
              .length;
          expect(holders, isNot(1), reason: 'digit $d in $unit');
        }
      }
    });

    test('THE TRAP — nothing is placed', () {
      expect(_hiddenSingle.apply(grid), isFalse,
          reason: 'a cage is not a pigeonhole; 3 need not be in it');
      expect(grid.board.isEmpty(0, 1), isTrue,
          reason: 'a naive allUnits() implementation writes 3 here');
      expect(grid.board.isEmpty(0, 0), isTrue);
    });

    test('THE TRAP — candidates are untouched', () {
      final before = _snapshot(grid);
      expect(_hiddenSingle.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('CONTROL — it still fires on a complete unit in this same grid', () {
      // Corner digit 1 in column 0, a unit that DOES hold every digit. The
      // technique declines the cage and takes this instead, so a false return
      // above is a targeted skip rather than the technique being inert.
      for (int r = 1; r < 9; r++) {
        grid.eliminate(r, 0, 1);
      }
      expect(_hiddenSingle.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 0), 1);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // NAKED PAIR — the family that IS valid on cages.
  //
  // Justification: "these two cells consume a and b between them, so no other
  // cell of this unit can be either." That needs only NO-REPEAT, which a cage
  // has. So naked pair does NOT filter on holdsEveryDigit, and the cage is a
  // live elimination surface for it.
  //
  // Key property exploited by the fixtures below: a naked pair can only fire
  // in a unit containing BOTH locked cells. Choosing two cells that share only
  // the cage — no row, no column, no box — makes any resulting elimination
  // unambiguously cage-driven, with no iteration-order reasoning needed.
  // ═════════════════════════════════════════════════════════════════════════
  group('NakedPair fires on complete units', () {
    test('row: a locked pair clears its digits from the rest of the row', () {
      // (0,0) and (0,4) are in different boxes, so ROW 0 is the only unit
      // holding both.
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 0, 0, {3, 8});
      _restrictTo(grid, 0, 4, {3, 8});

      expect(_nakedPair.apply(grid), isTrue);
      expect(grid.candidates(0, 8), isNot(contains(3)));
      expect(grid.candidates(0, 8), isNot(contains(8)));
      expect(grid.candidates(0, 0), {3, 8}, reason: 'the pair itself is kept');
      expect(grid.candidates(0, 4), {3, 8});
    });

    test('column: a locked pair clears its digits from the rest of the column',
        () {
      // (0,0) and (3,0) are in different boxes, so COLUMN 0 is the only unit
      // holding both.
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 0, 0, {3, 8});
      _restrictTo(grid, 3, 0, {3, 8});

      expect(_nakedPair.apply(grid), isTrue);
      expect(grid.candidates(8, 0), isNot(contains(3)));
      expect(grid.candidates(8, 0), isNot(contains(8)));
    });

    test('box: a locked pair clears its digits from the rest of the box', () {
      // (3,3) and (4,4) share no row and no column, so BOX 4 is the only unit
      // holding both.
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 3, 3, {3, 8});
      _restrictTo(grid, 4, 4, {3, 8});

      expect(_nakedPair.apply(grid), isTrue);
      expect(grid.candidates(5, 5), isNot(contains(3)));
      expect(grid.candidates(5, 5), isNot(contains(8)));
    });

    test('returns false when no unit holds a locked pair', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 0, 0, {3, 8});
      // A single 2-candidate cell is not a pair.
      expect(_nakedPair.apply(grid), isFalse);
    });

    test('two cells with DIFFERENT pairs do not form a naked pair', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 0, 0, {3, 8});
      _restrictTo(grid, 0, 4, {3, 9});
      expect(_nakedPair.apply(grid), isFalse);
    });

    test('a false return changes nothing', () {
      final grid = CandidateGrid(_uncaged(_nine));
      final before = _snapshot(grid);
      expect(_nakedPair.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('an already-applied pair reports no further progress', () {
      final grid = CandidateGrid(_uncaged(_nine));
      _restrictTo(grid, 3, 3, {3, 8});
      _restrictTo(grid, 4, 4, {3, 8});

      expect(_nakedPair.apply(grid), isTrue);
      // Box 4 is now clean. Nothing else in the grid offers a naked pair, so
      // the honest answer is false rather than "fired again, changed nothing".
      expect(_nakedPair.apply(grid), isFalse);
    });

    test('does not disturb placed cells', () {
      final board = Board.empty(_nine)..setValue(0, 8, 1);
      final grid = CandidateGrid(_uncaged(_nine, board: board));
      _restrictTo(grid, 0, 0, {3, 8});
      _restrictTo(grid, 0, 4, {3, 8});

      expect(_nakedPair.apply(grid), isTrue);
      expect(grid.candidates(0, 8), {1},
          reason: 'a placed cell keeps its singleton');
      expect(grid.board.valueAt(0, 8), 1);
    });

    test('has a name', () => expect(_nakedPair.name, isNotEmpty));
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE KEYSTONE — naked pair firing THROUGH a cage.
  //
  // This is the positive counterpart to Commit I's exclusion trap, and it is
  // what turns "the cage is a fourth unit surface" from asserted-by-
  // construction into demonstrated.
  //
  // The cage is L-shaped and spans two boxes:
  //     (0,2),(1,2) in box 0   |   (1,3),(1,4) in box 1
  //
  // The locked pair is (0,2) and (1,3):
  //     different rows (0 vs 1), different columns (2 vs 3),
  //     different boxes (0 vs 1)
  //
  // No row, column or box contains both. THE CAGE IS THE ONLY UNIT THAT DOES.
  // So if any cell loses the pair's digits, cage membership is the only
  // possible explanation — and if the cage were absent from the sweep, nothing
  // would happen at all.
  // ═════════════════════════════════════════════════════════════════════════
  group('KEYSTONE: NakedPair fires through a box-crossing cage', () {
    late KillerPuzzle puzzle;
    late CandidateGrid grid;

    setUp(() {
      puzzle = _boxCrossingCage9();
      grid = CandidateGrid(puzzle);
      _restrictTo(grid, 0, 2, {4, 7});
      _restrictTo(grid, 1, 3, {4, 7});
    });

    test('the pair shares ONLY the cage — no row, column or box', () {
      expect(_nine.boxIndex(0, 2), isNot(_nine.boxIndex(1, 3)));

      final unitsWithBoth = puzzle.allUnits
          .where((u) => u.contains(0, 2) && u.contains(1, 3))
          .toList();
      expect(unitsWithBoth.length, 1,
          reason: 'exactly one unit holds both cells');
      expect(unitsWithBoth.single.kind, UnitKind.cage,
          reason: 'and it is the cage');
    });

    test('the cage does NOT hold every digit — yet naked pair still applies',
        () {
      final cageUnit =
          puzzle.allUnits.firstWhere((u) => u.kind == UnitKind.cage);
      expect(cageUnit.holdsEveryDigit(_nine.size), isFalse);
      // Naked pair needs only no-repeat, so incompleteness is irrelevant to
      // it. This is exactly where the two families diverge.
    });

    test('THE KEYSTONE — other cage cells lose the pair digits', () {
      expect(_nakedPair.apply(grid), isTrue);

      expect(grid.candidates(1, 2), isNot(contains(4)), reason: 'cage mate');
      expect(grid.candidates(1, 2), isNot(contains(7)), reason: 'cage mate');
      expect(grid.candidates(1, 4), isNot(contains(4)), reason: 'cage mate');
      expect(grid.candidates(1, 4), isNot(contains(7)), reason: 'cage mate');
    });

    test('CONTROL — cells sharing a row/column/box with ONE pair cell keep them',
        () {
      _nakedPair.apply(grid);

      // (0,0): row 0 and box 0 with (0,2); not in the cage.
      expect(grid.candidates(0, 0), contains(4));
      expect(grid.candidates(0, 0), contains(7));

      // (0,3): row 0 with (0,2), column 3 with (1,3); in neither's shared
      // unit, and not in the cage.
      expect(grid.candidates(0, 3), contains(4));
      expect(grid.candidates(0, 3), contains(7));

      // (1,5): row 1 and box 1 with (1,3); not in the cage.
      expect(grid.candidates(1, 5), contains(4));
      expect(grid.candidates(1, 5), contains(7));
    });

    test('the pair cells themselves are untouched', () {
      _nakedPair.apply(grid);
      expect(grid.candidates(0, 2), {4, 7});
      expect(grid.candidates(1, 3), {4, 7});
    });

    test('6x6: the same holds with rectangular 2x3 boxes', () {
      final p6 = _boxCrossingCage6();
      final g6 = CandidateGrid(p6);
      _restrictTo(g6, 0, 2, {2, 5});
      _restrictTo(g6, 1, 3, {2, 5});

      expect(_six.boxIndex(0, 2), isNot(_six.boxIndex(1, 3)));
      expect(_nakedPair.apply(g6), isTrue);
      expect(g6.candidates(1, 2), isNot(contains(2)), reason: 'cage mate');
      expect(g6.candidates(1, 2), isNot(contains(5)), reason: 'cage mate');
      expect(g6.candidates(0, 0), contains(2), reason: 'not in the cage');
    });
  });

  group('HiddenPair fires on complete units', () {
    test('row: two digits cornered in two cells strip those cells', () {
      final grid = CandidateGrid(_uncaged(_nine));
      // Leave 3 and 8 only in (0,0) and (0,4).
      for (final c in [1, 2, 3, 5, 6, 7, 8]) {
        grid.eliminate(0, c, 3);
        grid.eliminate(0, c, 8);
      }

      expect(_hiddenPair.apply(grid), isTrue);
      expect(grid.candidates(0, 0), {3, 8});
      expect(grid.candidates(0, 4), {3, 8});
    });

    test('column: same, down a column', () {
      final grid = CandidateGrid(_uncaged(_nine));
      for (final r in [1, 2, 3, 5, 6, 7, 8]) {
        grid.eliminate(r, 0, 3);
        grid.eliminate(r, 0, 8);
      }

      expect(_hiddenPair.apply(grid), isTrue);
      expect(grid.candidates(0, 0), {3, 8});
      expect(grid.candidates(4, 0), {3, 8});
    });

    test('returns false when no two digits are cornered together', () {
      final grid = CandidateGrid(_uncaged(_nine));
      expect(_hiddenPair.apply(grid), isFalse);
    });

    test('a false return changes nothing', () {
      final grid = CandidateGrid(_uncaged(_nine));
      final before = _snapshot(grid);
      expect(_hiddenPair.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('an already-stripped pair reports no further progress', () {
      final grid = CandidateGrid(_uncaged(_nine));
      for (final c in [1, 2, 3, 5, 6, 7, 8]) {
        grid.eliminate(0, c, 3);
        grid.eliminate(0, c, 8);
      }
      expect(_hiddenPair.apply(grid), isTrue);
      expect(_hiddenPair.apply(grid), isFalse,
          reason: 'the cells are already down to {3,8}');
    });

    test('has a name', () => expect(_hiddenPair.name, isNotEmpty));
  });

  // ═════════════════════════════════════════════════════════════════════════
  // HIDDEN PAIR COMPLETENESS TRAP — same shape as hidden single's.
  //
  // Cage {(0,0),(0,1),(0,2)} sums to 6, so its digits are exactly {1,2,3}.
  // Candidates are arranged so digits 7 and 8 sit in exactly two cage cells:
  //     (0,0) = {1,2,7,8}   (0,1) = {1,2,7,8}   (0,2) = {1,2,3}
  //
  // Hidden pair would conclude "7 and 8 must occupy (0,0) and (0,1)" and strip
  // both to {7,8} — digits the cage arithmetically forbids. The reasoning is
  // pigeonhole and the cage is not a pigeonhole.
  // ═════════════════════════════════════════════════════════════════════════
  group('HiddenPair must NOT fire on a partial cage', () {
    late KillerPuzzle puzzle;
    late CandidateGrid grid;

    setUp(() {
      puzzle = _threeCellCage9();
      grid = CandidateGrid(puzzle);
      _restrictTo(grid, 0, 0, {1, 2, 7, 8});
      _restrictTo(grid, 0, 1, {1, 2, 7, 8});
      _restrictTo(grid, 0, 2, {1, 2, 3});
    });

    test('the setup really would trip a naive implementation', () {
      final cageUnit =
          puzzle.allUnits.firstWhere((u) => u.kind == UnitKind.cage);

      for (final digit in [7, 8]) {
        final holders = cageUnit.cells
            .where((cell) => grid.candidates(cell.$1, cell.$2).contains(digit))
            .toList();
        expect(holders, [(0, 0), (0, 1)],
            reason: 'digit $digit is cornered in two cage cells');
      }
      expect(cageUnit.holdsEveryDigit(_nine.size), isFalse);
    });

    test('no complete unit is offering a hidden pair here', () {
      // Ensures a false return means "the cage was skipped", not "another unit
      // fired first and masked it".
      for (final unit in puzzle.allUnits) {
        if (!unit.holdsEveryDigit(_nine.size)) continue;
        final cornered = <int, List<(int, int)>>{};
        for (final d in _nine.digits) {
          final holders = unit.cells
              .where((cell) => grid.candidates(cell.$1, cell.$2).contains(d))
              .toList();
          if (holders.length == 2) cornered[d] = holders;
        }
        // A hidden pair needs TWO digits cornered in the SAME two cells.
        final signatures = cornered.values.map((v) => v.toString()).toList();
        expect(signatures.toSet().length, signatures.length,
            reason: 'no two digits share a cell-pair in $unit');
      }
    });

    test('THE TRAP — the cage cells are not stripped', () {
      expect(_hiddenPair.apply(grid), isFalse,
          reason: 'a cage is not a pigeonhole; 7 and 8 need not be in it');
      expect(grid.candidates(0, 0), {1, 2, 7, 8});
      expect(grid.candidates(0, 1), {1, 2, 7, 8});
    });

    test('THE TRAP — candidates are untouched', () {
      final before = _snapshot(grid);
      expect(_hiddenPair.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('CONTROL — it still fires on a complete unit in this same grid', () {
      // Corner digits 4 and 5 in (0,3),(0,4) of ROW 0, a complete unit. Cells
      // (0,0)..(0,2) already lack 4 and 5, so clearing them from (0,5)..(0,8)
      // leaves exactly two holders.
      for (final c in [5, 6, 7, 8]) {
        grid.eliminate(0, c, 4);
        grid.eliminate(0, c, 5);
      }
      expect(_hiddenPair.apply(grid), isTrue);
      expect(grid.candidates(0, 3), {4, 5});
      expect(grid.candidates(0, 4), {4, 5});
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // POINTING PAIR — geometry, NOT the flat unit list.
  //
  // "All candidates for v inside this box lie in one row, so v is somewhere on
  // that row segment, so clear v from the rest of that row OUTSIDE the box."
  // A flat cell set cannot express "which cells of THIS box lie in row 3", so
  // this technique queries GridConfig/Board directly and never touches
  // allUnits.
  //
  // Its general form — locked candidates over any two intersecting units,
  // which would yield cage-line interactions — is deferred to step 6: clearing
  // v from B\A requires knowing v MUST appear in A, which for a cage is
  // unknowable without combination analysis.
  // ═════════════════════════════════════════════════════════════════════════
  group('PointingPair (6x6, rectangular 2x3 boxes)', () {
    test('row-confined candidates clear the rest of that row', () {
      final grid = CandidateGrid(_uncaged(_six));
      // Box 0 is rows 0-1 x cols 0-2. Remove 4 from its row-1 half, so every
      // remaining 4 in box 0 sits in row 0.
      for (final c in [0, 1, 2]) {
        grid.eliminate(1, c, 4);
      }

      expect(_pointingPair.apply(grid), isTrue);
      for (final c in [3, 4, 5]) {
        expect(grid.candidates(0, c), isNot(contains(4)),
            reason: 'row 0 outside box 0');
      }
    });

    test('does NOT eliminate inside the originating box', () {
      final grid = CandidateGrid(_uncaged(_six));
      for (final c in [0, 1, 2]) {
        grid.eliminate(1, c, 4);
      }
      _pointingPair.apply(grid);

      for (final c in [0, 1, 2]) {
        expect(grid.candidates(0, c), contains(4),
            reason: '(0,$c) is inside box 0 — the digit must stay');
      }
    });

    test('column-confined candidates clear the rest of that column', () {
      final grid = CandidateGrid(_uncaged(_six));
      // Confine 5 in box 0 to column 0 by clearing it from columns 1 and 2.
      for (final r in [0, 1]) {
        for (final c in [1, 2]) {
          grid.eliminate(r, c, 5);
        }
      }

      expect(_pointingPair.apply(grid), isTrue);
      for (final r in [2, 3, 4, 5]) {
        expect(grid.candidates(r, 0), isNot(contains(5)),
            reason: 'column 0 outside box 0');
      }
      expect(grid.candidates(0, 0), contains(5), reason: 'inside the box');
      expect(grid.candidates(1, 0), contains(5), reason: 'inside the box');
    });

    test('box geometry comes from config — 2x3, not a hardcoded 3x3', () {
      // On a 6x6 the box is two rows deep. Clearing 4 from row 1 of box 0 is
      // enough to confine it; on a 3x3 assumption row 2 would also matter, and
      // (2,0..2) are NOT part of box 0 here.
      final grid = CandidateGrid(_uncaged(_six));
      for (final c in [0, 1, 2]) {
        grid.eliminate(1, c, 4);
      }
      expect(_six.boxIndex(2, 0), isNot(_six.boxIndex(0, 0)),
          reason: 'row 2 belongs to a different box band on 6x6');

      expect(_pointingPair.apply(grid), isTrue);
      expect(grid.candidates(2, 0), contains(4),
          reason: 'row 2 is untouched — the elimination was along ROW 0');
    });
  });

  group('PointingPair (9x9)', () {
    test('row-confined candidates clear the rest of that row', () {
      final grid = CandidateGrid(_uncaged(_nine));
      // Box 0 is rows 0-2 x cols 0-2. Confine 6 to row 0 within it.
      for (final r in [1, 2]) {
        for (final c in [0, 1, 2]) {
          grid.eliminate(r, c, 6);
        }
      }

      expect(_pointingPair.apply(grid), isTrue);
      for (int c = 3; c < 9; c++) {
        expect(grid.candidates(0, c), isNot(contains(6)));
      }
      for (final c in [0, 1, 2]) {
        expect(grid.candidates(0, c), contains(6), reason: 'inside the box');
      }
    });

    test('a single candidate cell is not a pointing pair', () {
      // Only ONE cell of box 0 can hold 6. That is a hidden single, a
      // different rung — pointing pair requires at least two cells.
      final grid = CandidateGrid(_uncaged(_nine));
      for (int r = 0; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
          if (r == 0 && c == 0) continue;
          grid.eliminate(r, c, 6);
        }
      }
      expect(_pointingPair.apply(grid), isFalse);
    });

    test('returns false on an untouched grid', () {
      final grid = CandidateGrid(_uncaged(_nine));
      expect(_pointingPair.apply(grid), isFalse);
    });

    test('a false return changes nothing', () {
      final grid = CandidateGrid(_uncaged(_nine));
      final before = _snapshot(grid);
      expect(_pointingPair.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('has a name', () => expect(_pointingPair.name, isNotEmpty));
  });
}
