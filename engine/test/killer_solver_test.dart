import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE UNAVOIDABLE-RECTANGLE FIXTURE — construction notes
//
// The critical test needs a puzzle that is CLASSICALLY AMBIGUOUS (more than
// one row/col/box-valid completion) but KILLER-UNIQUE once cage SUMS apply.
// It is built from a "deadly rectangle": four cells at the corners of a
// rectangle holding a,b / b,a. Transposing them yields a second, equally valid
// grid — rows keep their multiset, columns keep theirs, and the two boxes keep
// theirs.
//
// WHY A FRESH GRID: the _solved6 used by the other suites has no such
// rectangle (every column pair was checked). Also the four cells CANNOT all
// sit in one 6x6 box — a box holds six cells and must contain 1..6 exactly
// once, so a digit cannot repeat inside it. The rectangle must span two boxes:
// two columns in the SAME box-column group ({0,1,2} or {3,4,5}), two rows in
// DIFFERENT box-row bands (rows 0-1 / 2-3 / 4-5).
//
// This grid was built to that shape: columns 0 and 1 (same box-column group),
// rows 0 and 2 (different bands, boxes 0 and 2).
//
//        c0 c1 c2 | c3 c4 c5
//   r0 [  1  2] 3 |  4  5  6     <- (0,0)=1 (0,1)=2   box 0
//   r1    4  5  6 |  1  2  3
//   r2 [  2  1] 4 |  3  6  5     <- (2,0)=2 (2,1)=1   box 2
//   r3    6  3  5 |  2  4  1
//   r4    3  6  2 |  5  1  4
//   r5    5  4  1 |  6  3  2
//
// Grid B transposes those four: (0,0)=2 (0,1)=1 / (2,0)=1 (2,1)=2.
//
// EVERY property this fixture rests on is asserted in `fixture integrity`
// below — validity of both witnesses, where they differ, cage no-repeat under
// both, and which cage sums separate them. Nothing is taken on faith.
// ═══════════════════════════════════════════════════════════════════════════

const _gridA6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 1, 4, 3, 6, 5,
  6, 3, 5, 2, 4, 1,
  3, 6, 2, 5, 1, 4,
  5, 4, 1, 6, 3, 2,
];

const _gridB6 = [
  2, 1, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  1, 2, 4, 3, 6, 5,
  6, 3, 5, 2, 4, 1,
  3, 6, 2, 5, 1, 4,
  5, 4, 1, 6, 3, 2,
];

/// The four corners of the deadly rectangle.
const _swapped = [(0, 0), (0, 1), (2, 0), (2, 1)];

const _solved9 = [
  5, 3, 4, 6, 7, 8, 9, 1, 2,
  6, 7, 2, 1, 9, 5, 3, 4, 8,
  1, 9, 8, 3, 4, 2, 5, 6, 7,
  8, 5, 9, 7, 6, 1, 4, 2, 3,
  4, 2, 6, 8, 5, 3, 7, 9, 1,
  7, 1, 3, 9, 2, 4, 8, 5, 6,
  9, 6, 1, 5, 3, 7, 2, 8, 4,
  2, 8, 7, 4, 1, 9, 6, 3, 5,
  3, 4, 5, 2, 8, 6, 1, 7, 9,
];

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

const _solver = KillerSolver();

Board _boardFrom(GridConfig cfg, List<int> cells, {List<(int, int)> blank = const []}) {
  final board = Board.fromList(cfg, cells);
  for (final (r, c) in blank) {
    board.setValue(r, c, 0);
  }
  return board;
}

int _sumInGrid(List<int> grid, GridConfig cfg, Cage cage) => cage.cells
    .fold(0, (a, cell) => a + grid[cell.$1 * cfg.size + cell.$2]);

bool _distinctInGrid(List<int> grid, GridConfig cfg, Cage cage) {
  final values = cage.cells.map((c) => grid[c.$1 * cfg.size + c.$2]).toList();
  return values.toSet().length == values.length;
}

/// Contains EXACTLY ONE swapped cell — (0,0) — plus the fixed (1,0)=4.
/// A: 1+4 = 5.  B: 2+4 = 6.  Target 5 therefore admits A and rejects B.
/// Both {1,4} and {2,4} are distinct, so cage NO-REPEAT cannot separate them:
/// only the SUM can. That is what makes this fail a no-repeat-only checker.
Cage _separatingCage() => Cage(_six, [(0, 0), (1, 0)], 5);

/// Contains BOTH (2,0) and (2,1). Because the swap is a transposition, the
/// cage holds the same two digits either way — A: 2+1 = 3, B: 1+2 = 3. It
/// cannot separate the witnesses, and exists as the control.
Cage _nonSeparatingCage() => Cage(_six, [(2, 0), (2, 1)], 3);

/// Each row cut into [chunk]-wide horizontal cages, sums taken from [solved].
List<Cage> _rowChunkCages(GridConfig cfg, List<int> solved, int chunk) {
  final cages = <Cage>[];
  for (int r = 0; r < cfg.size; r++) {
    for (int c0 = 0; c0 < cfg.size; c0 += chunk) {
      final cells = [for (int c = c0; c < c0 + chunk; c++) (r, c)];
      cages.add(Cage(cfg, cells,
          cells.fold(0, (a, cell) => a + solved[cell.$1 * cfg.size + cell.$2])));
    }
  }
  return cages;
}

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  // Everything the critical test depends on, asserted rather than assumed. If
  // the hand-built grid is wrong in any way, this group fails loudly and the
  // uniqueness results below cannot be misread as passing for the right
  // reason.
  // ─────────────────────────────────────────────────────────────────────────
  group('fixture integrity', () {
    test('grid A is a valid solved 6x6', () {
      expect(Board.fromList(_six, _gridA6).isSolved, isTrue);
    });

    test('grid B is a valid solved 6x6', () {
      expect(Board.fromList(_six, _gridB6).isSolved, isTrue);
    });

    test('A and B are different grids', () {
      expect(_gridA6, isNot(_gridB6));
    });

    test('A and B differ at EXACTLY the four rectangle cells', () {
      final differing = <(int, int)>[];
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          if (_gridA6[r * 6 + c] != _gridB6[r * 6 + c]) differing.add((r, c));
        }
      }
      expect(differing, _swapped);
    });

    test('the rectangle is a transposition: a,b / b,a becomes b,a / a,b', () {
      expect(_gridA6[0 * 6 + 0], 1);
      expect(_gridA6[0 * 6 + 1], 2);
      expect(_gridA6[2 * 6 + 0], 2);
      expect(_gridA6[2 * 6 + 1], 1);

      expect(_gridB6[0 * 6 + 0], 2);
      expect(_gridB6[0 * 6 + 1], 1);
      expect(_gridB6[2 * 6 + 0], 1);
      expect(_gridB6[2 * 6 + 1], 2);
    });

    test('the two rows sit in different boxes (the swap spans two boxes)', () {
      expect(_six.boxIndex(0, 0), isNot(_six.boxIndex(2, 0)));
      expect(_six.boxIndex(0, 0), _six.boxIndex(0, 1),
          reason: 'both top cells share a box');
      expect(_six.boxIndex(2, 0), _six.boxIndex(2, 1),
          reason: 'both bottom cells share a box');
    });

    test('the separating cage holds exactly one swapped cell', () {
      final cage = _separatingCage();
      final swappedInCage =
          cage.cells.where((cell) => _swapped.contains(cell)).toList();
      expect(swappedInCage, [(0, 0)]);
    });

    test('the separating cage SUM admits A and rejects B', () {
      final cage = _separatingCage();
      expect(_sumInGrid(_gridA6, _six, cage), 5, reason: '1+4');
      expect(_sumInGrid(_gridB6, _six, cage), 6, reason: '2+4');
      expect(cage.sum, 5);
    });

    test('the separating cage NO-REPEAT admits both — only the sum separates',
        () {
      final cage = _separatingCage();
      expect(_distinctInGrid(_gridA6, _six, cage), isTrue, reason: '{1,4}');
      expect(_distinctInGrid(_gridB6, _six, cage), isTrue, reason: '{2,4}');
    });

    test('the non-separating cage holds BOTH swapped cells', () {
      final cage = _nonSeparatingCage();
      final swappedInCage =
          cage.cells.where((cell) => _swapped.contains(cell)).toList();
      expect(swappedInCage.length, 2);
    });

    test('the non-separating cage sums identically under A and B', () {
      final cage = _nonSeparatingCage();
      expect(_sumInGrid(_gridA6, _six, cage), 3);
      expect(_sumInGrid(_gridB6, _six, cage), 3);
      expect(cage.sum, 3);
    });

    test('the two cages do not overlap', () {
      final a = _separatingCage().cells.toSet();
      final b = _nonSeparatingCage().cells.toSet();
      expect(a.intersection(b), isEmpty);
    });
  });

  group('known-unique puzzles count exactly 1', () {
    test('6x6: one blanked row is forced by its columns', () {
      final blank = [for (int c = 0; c < 6; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), 1);
    });

    test('9x9: one blanked row is forced by its columns', () {
      final blank = [for (int c = 0; c < 9; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: const [],
        board: _boardFrom(_nine, _solved9, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), 1);
    });

    test('9x9: still 1 with cages consistent with the solution', () {
      final blank = [for (int c = 0; c < 9; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: [
          Cage(_nine, [(0, 0), (0, 1)], 8), // 5+3
          Cage(_nine, [(0, 2), (0, 3)], 10), // 4+6
        ],
        board: _boardFrom(_nine, _solved9, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), 1);
    });

    test('a fully solved board counts as 1', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage(), _nonSeparatingCage()],
        board: Board.fromList(_six, _gridA6),
      );
      expect(_solver.countSolutions(puzzle), 1);
    });
  });

  group('impossible puzzles count 0', () {
    test('a duplicate in a row is rejected before searching', () {
      final board = Board.empty(_six)
        ..setValue(0, 0, 3)
        ..setValue(0, 4, 3);
      final puzzle =
          KillerPuzzle(config: _six, cages: const [], board: board);
      expect(_solver.countSolutions(puzzle), 0);
    });

    test('a completed cage missing its target is rejected', () {
      // (0,0)=1 and (1,0)=4 fill the cage to 5; a target of 7 is unreachable.
      final board = _boardFrom(_six, _gridA6);
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [Cage(_six, [(0, 0), (1, 0)], 7)],
        board: board,
      );
      expect(_solver.countSolutions(puzzle), 0);
    });

    test('a cage whose target cannot be reached kills the search', () {
      // Blank the rectangle, then demand 11 from {(0,0),(1,0)} where
      // (1,0) is fixed at 4 — (0,0) would have to be 7, impossible on 6x6.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [Cage(_six, [(0, 0), (1, 0)], 11)],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      expect(_solver.countSolutions(puzzle), 0);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE CRITICAL TEST — classically ambiguous, Killer-unique BY SUM.
  //
  // The board is grid A with the four rectangle cells blanked. Classically it
  // has exactly two completions (A and B), which the first test proves by
  // counting them.
  //
  // A classic propagator returns 2 for every case below.
  // A no-repeat-only checker (cages as units, sums ignored) ALSO returns 2 for
  // every case below — including the separating one, because {1,4} and {2,4}
  // are both repeat-free.
  // Only enforcing the cage SUM yields 1.
  // ═════════════════════════════════════════════════════════════════════════
  group('classically ambiguous, Killer-unique by SUM', () {
    Board ambiguousBoard() => _boardFrom(_six, _gridA6, blank: _swapped);

    test('with no cages at all: exactly 2 — the ambiguity is real', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), 2,
          reason: 'A and B are both classically valid completions');
    });

    test('CONTROL — a cage that cannot separate leaves it at 2', () {
      // The cage holds both swapped cells, so the transposition preserves its
      // sum. Cage constraints are being applied; they just cannot help here.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_nonSeparatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), 2,
          reason: 'a cage whose sum is swap-invariant cannot disambiguate');
    });

    test('THE KEYSTONE — a separating cage sum collapses it to 1', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), 1,
          reason: 'target 5 admits only A; a sum-blind checker would say 2');
    });

    test('both cages together: still 1', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage(), _nonSeparatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), 1);
    });

    test('the SUM VALUE selects the witness, not the mere presence of a cage',
        () {
      // Same cage geometry, three targets:
      //   5 -> admits A only          (1+4)
      //   6 -> admits B only          (2+4)
      //   7 -> admits neither         ((0,0) would be 3, which row 0 forbids)
      KillerPuzzle withTarget(int target) => KillerPuzzle(
            config: _six,
            cages: [Cage(_six, [(0, 0), (1, 0)], target)],
            board: ambiguousBoard(),
          );

      expect(_solver.countSolutions(withTarget(5)), 1, reason: 'A only');
      expect(_solver.countSolutions(withTarget(6)), 1, reason: 'B only');
      expect(_solver.countSolutions(withTarget(7)), 0, reason: 'neither');
    });
  });

  group('short-circuits at the limit', () {
    KillerPuzzle emptySix() => KillerPuzzle(
          config: _six,
          cages: const [],
          board: Board.empty(_six),
        );

    test('an empty grid has many solutions but stops at 2', () {
      expect(_solver.countSolutions(emptySix()), 2,
          reason: 'must stop the instant a second solution is found');
    });

    test('the default limit is 2', () {
      expect(_solver.countSolutions(emptySix()),
          _solver.countSolutions(emptySix(), limit: 2));
    });

    test('limit 1 returns 1', () {
      expect(_solver.countSolutions(emptySix(), limit: 1), 1);
    });

    test('limit 5 returns 5 — never more than asked', () {
      expect(_solver.countSolutions(emptySix(), limit: 5), 5);
    });

    test('a limit above the true count returns the true count', () {
      // The rectangle puzzle really does have exactly 2 completions, so a
      // generous limit still reports 2 rather than running away.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      expect(_solver.countSolutions(puzzle, limit: 50), 2);
    });
  });

  group('determinism and purity', () {
    // The search has no random choice: digits iterate in config.digits order
    // and cell selection scans in reading order. There is no seed to thread —
    // seeding belongs to the generator (step 7, invariant #6). What matters
    // here is that repeated runs agree.
    test('repeated runs give identical counts', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      final counts = [
        for (int i = 0; i < 5; i++) _solver.countSolutions(puzzle)
      ];
      expect(counts, everyElement(1));
    });

    test('two identically built puzzles agree', () {
      KillerPuzzle build() => KillerPuzzle(
            config: _six,
            cages: [_separatingCage(), _nonSeparatingCage()],
            board: _boardFrom(_six, _gridA6, blank: _swapped),
          );
      expect(_solver.countSolutions(build()), _solver.countSolutions(build()));
    });

    test('counting does not mutate the puzzle board', () {
      final board = _boardFrom(_six, _gridA6, blank: _swapped);
      final before = board.toCellList();
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: board,
      );
      _solver.countSolutions(puzzle);
      expect(board.toCellList(), before);
      for (final (r, c) in _swapped) {
        expect(board.isEmpty(r, c), isTrue, reason: '($r,$c) still blank');
      }
    });

    test('counting twice in a row does not accumulate state', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: Board.empty(_six),
      );
      expect(_solver.countSolutions(puzzle, limit: 3), 3);
      expect(_solver.countSolutions(puzzle, limit: 3), 3,
          reason: 'solution counter must reset per call');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // PERF SMOKE — learn the givens-free 9x9 cost NOW rather than in step 7.
  //
  // READ THE LIMITATION: the first test measures the cost of FINDING TWO
  // solutions on a many-solution puzzle, which is cheap — the search stops
  // early. It is a lower bound, not the worst case. The expensive case is
  // PROVING uniqueness on a givens-free puzzle, where the search must exhaust,
  // and we cannot build one of those until the generator exists (step 7). The
  // second test is the closest available proxy: it exhausts, but with a row of
  // givens narrowing the space.
  //
  // The time bounds are canaries for "catastrophically slow", not benchmarks.
  // ─────────────────────────────────────────────────────────────────────────
  group('perf smoke (9x9)', () {
    test('givens-free 9x9 with a full cage partition finds 2 solutions', () {
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: Board.empty(_nine),
      );
      expect(puzzle.coversAllCells, isTrue, reason: 'a real full partition');

      final watch = Stopwatch()..start();
      final count = _solver.countSolutions(puzzle);
      watch.stop();

      // Deliberate output noise: this number is the step-7 signal. If
      // find-2 on a givens-free 9x9 is not near-instant, proving UNIQUENESS
      // on a real generated puzzle — which must exhaust the search — will be
      // far worse, and the generator needs propagation with a trail before it
      // can lean on this checker.
      print('[perf] givens-free 9x9, find-2: ${watch.elapsedMilliseconds} ms');

      expect(count, 2);
      expect(watch.elapsed, lessThan(const Duration(seconds: 60)),
          reason: 'canary: find-2 on a givens-free 9x9 should not be slow');
    });

    test('9x9 requiring EXHAUSTION returns 1', () {
      // Row 0 blanked, every column otherwise full, plus a full cage
      // partition. Unique, and the search must exhaust to prove it.
      final blank = [for (int c = 0; c < 9; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: _boardFrom(_nine, _solved9, blank: blank),
      );

      final watch = Stopwatch()..start();
      final count = _solver.countSolutions(puzzle);
      watch.stop();

      // The closer proxy for step 7: this one must EXHAUST the search to
      // prove there is no second solution. Still eased by a row of givens, so
      // read it as a floor on the real cost, not the real cost.
      print('[perf] 9x9 exhaustive uniqueness proof: '
          '${watch.elapsedMilliseconds} ms');

      expect(count, 1);
      expect(watch.elapsed, lessThan(const Duration(seconds: 60)),
          reason: 'canary: exhaustive proof with cages should not be slow');
    });
  });
}
