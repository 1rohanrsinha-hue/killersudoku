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
}
