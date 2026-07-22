import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Grader runs the technique ladder cheapest-first to a fixpoint (BREAK-AND-
// RESTART after any success), recording the HARDEST rung that ever fired.
// Grade result: Solved(hardestRung) | Stalled | Contradiction (SOLVER_DESIGN.md
// §4.2). Stalled = no rung progresses and unsolved = needs guessing = the
// generator's reject signal.
//
// FIXTURE DISCIPLINE. Every solvable fixture is machine-verified unique via
// KillerSolver.countSolutions == 1 on THE EXACT puzzle graded — never a
// same-shape copy — so a subtly-wrong fixture fails the gate rather than
// grading hollow.
// ═══════════════════════════════════════════════════════════════════════════

final _six = GridConfig.six();

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

const _solver = KillerSolver();

/// A technique that places a fixed cell/value when a condition holds. Used to
/// drive the ladder deterministically in the running-max test — the only way
/// to prove "hardest is a running max, not the last-fired rung" with full
/// control over the firing order.
class _Stub implements Technique {
  _Stub(this.name, this._cell, this._value, this._fireWhen);

  @override
  final String name;
  final (int, int) _cell;
  final int _value;
  final bool Function(CandidateGrid) _fireWhen;

  @override
  bool apply(CandidateGrid grid) {
    if (grid.board.isEmpty(_cell.$1, _cell.$2) && _fireWhen(grid)) {
      grid.place(_cell.$1, _cell.$2, _value);
      return true;
    }
    return false;
  }
}

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // RUNNING MAX — the property that had to be right. A hard rung fires mid-
  // solve, cheaper rungs finish AFTER it, and the grade is the HARD rung, not
  // the last-fired cheap one.
  //
  // Board: _solved6 with (0,0) and (0,1) blanked. Stub ladder:
  //   rung 5 stub → places (0,0)=1, fires while (0,0) empty
  //   rung 2 stub → places (0,1)=2, fires only AFTER (0,0) is filled
  // So rung 5 fires first, then rung 2 fires last and completes the board.
  // hardest must be 5 (max), not 2 (last). A last-fired implementation reports
  // 2 and fails here.
  // ═════════════════════════════════════════════════════════════════════════
  group('hardest rung is a running max, not last-fired', () {
    KillerPuzzle twoBlank() {
      final board = Board.fromList(_six, _solved6)
        ..setValue(0, 0, 0)
        ..setValue(0, 1, 0);
      return KillerPuzzle(config: _six, cages: const [], board: board);
    }

    test('rung 5 fires first, rung 2 finishes, graded at 5', () {
      final ladder = <(int, Technique)>[
        (2, _Stub('low', (0, 1), 2, (g) => !g.board.isEmpty(0, 0))),
        (5, _Stub('high', (0, 0), 1, (g) => true)),
      ];
      final result = Grader(ladder: ladder).grade(twoBlank());

      expect(result, isA<Solved>());
      expect((result as Solved).hardestRung, 5,
          reason: 'rung 2 fired LAST, but rung 5 was the hardest required');
      expect(result.board.toCellList(), _solved6,
          reason: 'the stubs solved it correctly');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // END-TO-END on a real, provably-unique puzzle. Rows 0-4 are 1-cell cages
  // (givens); row 5 is one 6-cell cage summing to 21. Only one row is free and
  // it is column-forced, so the puzzle is unique with no swap ambiguity — and
  // the countSolutions gate proves it on the graded object itself.
  // ═════════════════════════════════════════════════════════════════════════
  group('grades a real unique puzzle to Solved', () {
    KillerPuzzle easy() {
      final cages = <Cage>[
        for (int r = 0; r < 5; r++)
          for (int c = 0; c < 6; c++)
            Cage(_six, [(r, c)], _solved6[r * 6 + c]),
        Cage(_six, [for (int c = 0; c < 6; c++) (5, c)], 21),
      ];
      return KillerPuzzle(config: _six, cages: cages, board: Board.empty(_six));
    }

    test('the fixture is unique (machine-verified on the graded puzzle)', () {
      expect(_solver.countSolutions(easy()), 1);
    });

    test('the full ladder solves it, and the solution is correct', () {
      final puzzle = easy();
      expect(_solver.countSolutions(puzzle), 1, reason: 'gate before grading');

      final result = Grader().grade(puzzle);
      expect(result, isA<Solved>());
      expect((result as Solved).board.toCellList(), _solved6);
    });

    test('grading does not mutate the puzzle', () {
      final puzzle = easy();
      Grader().grade(puzzle);
      expect(puzzle.board.isEmpty(0, 0), isTrue,
          reason: 'the grader works on a copy');
    });

    test('is deterministic — same puzzle, same verdict', () {
      final a = Grader().grade(easy());
      final b = Grader().grade(easy());
      expect(a, isA<Solved>());
      expect((a as Solved).hardestRung, (b as Solved).hardestRung);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // STALLED — a puzzle with no deductive path. No cages, no givens: nothing can
  // fire on the first pass, so the grade is Stalled (needs guessing). This is
  // what the generator rejects.
  // ═════════════════════════════════════════════════════════════════════════
  group('Stalled when no rung can progress', () {
    test('an empty, cageless puzzle stalls immediately', () {
      final puzzle =
          KillerPuzzle(config: _six, cages: const [], board: Board.empty(_six));
      expect(Grader().grade(puzzle), isA<Stalled>());
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // CONTRADICTION — an inconsistent puzzle. A 2-cell cage summing to 17 admits
  // only {8,9}; stripping 8 and 9 from one cell empties it, and rung 1 empties
  // the other. The grader must report Contradiction, not lie.
  // ═════════════════════════════════════════════════════════════════════════
  group('Contradiction on an impossible cage', () {
    test('an emptied cell surfaces as Contradiction', () {
      final nine = GridConfig.classic9();
      final board = Board.empty(nine)
        // Fill (0,1)'s peers so 8 and 9 are eliminated from it, leaving the
        // {8,9} cage with no way to complete.
        ..setValue(0, 2, 8)
        ..setValue(1, 0, 9);
      final puzzle = KillerPuzzle(
        config: nine,
        cages: [Cage(nine, [(0, 0), (0, 1)], 17)],
        board: board,
      );
      expect(Grader().grade(puzzle), isA<Contradiction>());
    });
  });

  // Real hard-rung grading (a puzzle that REQUIRES rung 3+ to solve) is
  // validated in step 7 against GENERATED puzzles, which are unique by
  // construction. A hand-authored no-givens hard fixture is the generator's
  // job: givens tight enough to force uniqueness turn the target cell into a
  // single (the hard rung never fires); sparse enough to force Rule of 45 and
  // uniqueness gets fragile. The running-max LOGIC is proven by the stub test
  // above; this real-puzzle exercise moves to step 7.
}
