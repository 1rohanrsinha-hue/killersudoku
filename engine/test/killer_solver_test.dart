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

// ── S-c3b FIXTURE — a solve that is ENTIRELY forced ────────────────────────
//
// 9x9 with row 0 and column 0 blanked: 17 empty cells and NO BRANCH POINT
// anywhere in the solve. Proved by COUNTING, not by running it:
//
//   * (0,c) for c >= 1 — column c has 8 filled cells and exactly one empty,
//     so that cell is forced to the single missing digit.
//   * (r,0) for r >= 1 — row r has 8 filled and exactly one empty, likewise.
//   * (0,0) — forced last, once either row 0 or column 0 holds 8 placements.
//     It is the only cell not forced from the start, and it is forced by the
//     time it is reached.
//
// So every placement in the solve is a naked single. Pre-cascade the search
// spends one NODE per forced placement; post-cascade the whole chain must
// collapse into one node's worth of work. That difference is the measurement.
//
// DELIBERATELY CAGELESS. The forcing is then pure classic counting and can be
// argued on paper. Cages could only ADD constraints — they can never create a
// branch point — and cage-awareness is the golden corpus's job, not this
// fixture's.
KillerPuzzle _forcedChainPuzzle() => KillerPuzzle(
      config: _nine,
      cages: const [],
      board: _boardFrom(_nine, _solved9, blank: [
        for (int c = 0; c < 9; c++) (0, c),
        for (int r = 1; r < 9; r++) (r, 0),
      ]),
    );

/// Nodes [_forcedChainPuzzle] costs at de61f3b — BEFORE S-c3b's cascade.
///
/// ⚠️ RECORDED, NOT CHOSEN. Emitted by the `[record]` gate below and pasted
/// verbatim.
///
/// ⭐ **18 = 17 forced placements + 1 terminal scan**, and the fixture
/// CONFIRMED ITSELF here. The derivation above predicts the SHAPE — one node
/// per forced placement, plus the final scan that finds the board complete —
/// without predicting the number; the number then landed exactly on it. What
/// was genuinely open beforehand was whether MRV's scan order would spend
/// extra nodes picking non-forced cells first. It does not: the early break
/// at `bestCount <= 1` reaches a forced cell every time. That is a check the
/// 17-blanks assertion structurally cannot make.
///
/// ⚠️ **THIS NUMBER IS EXPECTED TO MOVE AT S-c3b.** That is the entire point
/// of the fixture. When it moves, RE-DERIVE IT DELIBERATELY and record both
/// values — exactly the discipline `characterization_9x9_test.dart`'s
/// `kSetANodesAtSc1a` carries. Do NOT widen it to a tolerance, and do NOT
/// delete it once the probe lands: it is what detects the NEXT change.
///
/// It also sets the bar for the collapse test: post-cascade this fixture
/// should approach **1–2 nodes**, not merely "fewer".
const int kForcedChainNodesAtDe61f3b = 18;

/// Nodes [_forcedChainPuzzle] costs at S-c3b — AFTER the forced-move cascade.
///
/// ⚠️ **HARDCODED because it is a PROVABLE FLOOR, not an incidental cost** —
/// and that distinction is the generalizable lesson from what broke at S-c3b.
/// The fixture has NO branch point (every placement is forced), so the whole
/// solve collapses into the single node that runs the terminal scan: 17 forced
/// placements at zero node cost + 1 node = 1. Commit S-c3c narrows the
/// branching factor at branch points, and this fixture has none, so S-c3c
/// CANNOT push this below 1. A provable floor is safe to pin exactly.
///
/// Contrast the branchy-uniqueness fixture in the node-budget group, whose cost
/// IS incidental — S-c3c will move it — and is therefore MEASURED every run,
/// never hardcoded. **Hardcode provable floors; measure incidental costs.** A
/// hardcoded incidental cost is exactly the `>= 4 nodes` assumption S-c3b
/// falsified.
const int kForcedChainNodesAtSc3b = 1;

/// Nodes characterization set A costs at de61f3b.
///
/// Not a sentinel — this one is already known, and known twice over: the
/// harness's `kSetANodesAtSc1a` and the golden corpus both reproduced it at
/// de61f3b from independently built puzzles. Duplicated here by value for the
/// same reason the grids are (no shared test helper in this package).
const int kSetANodesAtDe61f3b = 165;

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

  group('known-unique puzzles are UniqueSolution', () {
    test('6x6: one blanked row is forced by its columns', () {
      final blank = [for (int c = 0; c < 6; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>());
    });

    test('9x9: one blanked row is forced by its columns', () {
      final blank = [for (int c = 0; c < 9; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: const [],
        board: _boardFrom(_nine, _solved9, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>());
    });

    test('9x9: still unique with cages consistent with the solution', () {
      final blank = [for (int c = 0; c < 9; c++) (0, c)];
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: [
          Cage(_nine, [(0, 0), (0, 1)], 8), // 5+3
          Cage(_nine, [(0, 2), (0, 3)], 10), // 4+6
        ],
        board: _boardFrom(_nine, _solved9, blank: blank),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>());
    });

    test('a fully solved board is UniqueSolution', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage(), _nonSeparatingCage()],
        board: Board.fromList(_six, _gridA6),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>());
    });
  });

  group('impossible puzzles are NoSolution', () {
    test('a duplicate in a row is rejected before searching', () {
      final board = Board.empty(_six)
        ..setValue(0, 0, 3)
        ..setValue(0, 4, 3);
      final puzzle =
          KillerPuzzle(config: _six, cages: const [], board: board);
      final r = _solver.countSolutions(puzzle);
      expect(r, isA<NoSolution>());
      expect(r.nodesVisited, 0,
          reason: '_isLegalState rejects it before the search starts');
    });

    test('a completed cage missing its target is rejected', () {
      // (0,0)=1 and (1,0)=4 fill the cage to 5; a target of 7 is unreachable.
      final board = _boardFrom(_six, _gridA6);
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [Cage(_six, [(0, 0), (1, 0)], 7)],
        board: board,
      );
      expect(_solver.countSolutions(puzzle), isA<NoSolution>());
    });

    test('a cage whose target cannot be reached kills the search', () {
      // Blank the rectangle, then demand 11 from {(0,0),(1,0)} where
      // (1,0) is fixed at 4 — (0,0) would have to be 7, impossible on 6x6.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [Cage(_six, [(0, 0), (1, 0)], 11)],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      expect(_solver.countSolutions(puzzle), isA<NoSolution>());
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE CRITICAL TEST — classically ambiguous, Killer-unique BY SUM.
  //
  // The board is grid A with the four rectangle cells blanked. Classically it
  // has exactly two completions (A and B), which the first test proves by
  // counting them.
  //
  // A classic propagator returns MultipleSolutions for every case below.
  // A no-repeat-only checker (cages as units, sums ignored) ALSO returns
  // MultipleSolutions for every case below — including the separating one,
  // because {1,4} and {2,4} are both repeat-free.
  // Only enforcing the cage SUM yields UniqueSolution.
  // ═════════════════════════════════════════════════════════════════════════
  group('classically ambiguous, Killer-unique by SUM', () {
    Board ambiguousBoard() => _boardFrom(_six, _gridA6, blank: _swapped);

    test('with no cages at all: MultipleSolutions — the ambiguity is real', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), isA<MultipleSolutions>(),
          reason: 'A and B are both classically valid completions');
    });

    test('CONTROL — a cage that cannot separate leaves it ambiguous', () {
      // The cage holds both swapped cells, so the transposition preserves its
      // sum. Cage constraints are being applied; they just cannot help here.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_nonSeparatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), isA<MultipleSolutions>(),
          reason: 'a cage whose sum is swap-invariant cannot disambiguate');
    });

    test('THE KEYSTONE — a separating cage sum collapses it to unique', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>(),
          reason: 'target 5 admits only A; a sum-blind checker would say '
              'MultipleSolutions');
    });

    test('both cages together: still unique', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage(), _nonSeparatingCage()],
        board: ambiguousBoard(),
      );
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>());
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

      expect(_solver.countSolutions(withTarget(5)), isA<UniqueSolution>(),
          reason: 'A only');
      expect(_solver.countSolutions(withTarget(6)), isA<UniqueSolution>(),
          reason: 'B only');
      expect(_solver.countSolutions(withTarget(7)), isA<NoSolution>(),
          reason: 'neither');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // SHORT-CIRCUITING — rewritten in Commit S-c1a when `limit` was removed.
  //
  // ⚠️ WHAT WAS DELETED, AND WHY THE DELETION IS THE POINT. This group used
  // to assert `limit 1 returns 1`, `limit 5 returns 5`, and `the default
  // limit is 2`. `limit` had exactly one production caller (the generator,
  // always passing 2) and it carried a live false-uniqueness surface in
  // invariant #1's own file: `countSolutions(p, limit: 1)` returned the
  // integer 1, which is what any caller reads as "unique", while proving only
  // "at least one solution exists". That call is now unrepresentable, so the
  // tests that pinned its behaviour are gone rather than migrated.
  //
  // What replaces them is stronger, not weaker: short-circuiting used to be
  // INFERRED from the returned integer, and is now MEASURED directly via
  // SolutionCount.nodesVisited.
  // ═════════════════════════════════════════════════════════════════════════
  group('short-circuits, and reports what it cost', () {
    KillerPuzzle emptySix() => KillerPuzzle(
          config: _six,
          cages: const [],
          board: Board.empty(_six),
        );

    test('an empty grid has many solutions but stops at the second', () {
      expect(_solver.countSolutions(emptySix()), isA<MultipleSolutions>(),
          reason: 'must stop the instant a second solution is found');
    });

    test('the stop is REAL, measured in nodes — not inferred from a limit',
        () {
      // The derivation, so the bound is not a magic number: a 6x6 grid
      // (2x3 boxes) has 28,200,960 valid completions, and an exhaustive
      // search visits at least one leaf per solution. Visiting fewer than
      // 100,000 nodes is therefore direct proof the search stopped early —
      // with ~280x of margin, so ordinary drift cannot make this flaky.
      final r = _solver.countSolutions(emptySix());
      expect(r, isA<MultipleSolutions>());
      expect(r.nodesVisited, lessThan(100000),
          reason: 'an exhaustive count would visit millions of leaves');
    });

    test('a puzzle with exactly two completions reports MultipleSolutions',
        () {
      // The rectangle puzzle really does have exactly 2 completions. It is
      // the case the old `limit: 50` test covered: the search does not run
      // away looking for a third.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      expect(_solver.countSolutions(puzzle), isA<MultipleSolutions>());
    });
  });

  group('determinism and purity', () {
    // The search has no random choice: digits iterate in config.digits order
    // and cell selection scans in reading order. There is no seed to thread —
    // seeding belongs to the generator (step 7, invariant #6). What matters
    // here is that repeated runs agree.
    test('repeated runs give identical verdicts', () {
      final puzzle = KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      );
      final runs = [
        for (int i = 0; i < 5; i++) _solver.countSolutions(puzzle)
      ];
      expect(runs, everyElement(isA<UniqueSolution>()));
      expect(runs.map((r) => r.nodesVisited).toSet().length, 1,
          reason: 'deterministic down to the node, not just the verdict');
    });

    test('two identically built puzzles agree', () {
      KillerPuzzle build() => KillerPuzzle(
            config: _six,
            cages: [_separatingCage(), _nonSeparatingCage()],
            board: _boardFrom(_six, _gridA6, blank: _swapped),
          );
      final a = _solver.countSolutions(build());
      final b = _solver.countSolutions(build());

      // ⚠️ `expect(a, b)` — which is what this test used to be — does NOT
      // work here and must not be restored. SolutionCount is a sealed class
      // with IDENTITY equality, so two distinct instances never compare
      // equal, and a mechanical migration would leave an assertion failing
      // for a reason that has nothing to do with the solver.
      //
      // The tempting fix is to give SolutionCount `==`/`hashCode`. Do not:
      // see the warning on the sealed class itself. Compare what actually
      // carries meaning instead — the variant AND the cost.
      expect(a.runtimeType, b.runtimeType);
      expect(a.nodesVisited, b.nodesVisited);
      expect(a, isA<UniqueSolution>());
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
      final first = _solver.countSolutions(puzzle);
      final second = _solver.countSolutions(puzzle);

      // Stronger than the `limit: 3` twice it replaced: an identical NODE
      // COUNT is what proves the tally reset, since a leaked counter would
      // change the cost even when the verdict happened to match.
      expect(first, isA<MultipleSolutions>());
      expect(second.runtimeType, first.runtimeType);
      expect(second.nodesVisited, first.nodesVisited,
          reason: 'the tally must reset per call');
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

      expect(count, isA<MultipleSolutions>());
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

      expect(count, isA<UniqueSolution>());
      expect(watch.elapsed, lessThan(const Duration(seconds: 60)),
          reason: 'canary: exhaustive proof with cages should not be slow');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE VERDICT TYPE (Commit S-c1a) — assertion (a): SearchAbandoned is
  // unmistakable for UniqueSolution AT THE TYPE LEVEL.
  //
  // Half of that property is compile-time and `package:test` structurally
  // cannot assert it, so this group does not pretend to. What it does:
  //   * pins that the four variants are mutually exclusive TYPES, so no
  //     caller can read one as another;
  //   * carries an EXHAUSTIVE switch with NO `default:` / `_` arm, which is
  //     the compile-time force made visible — add a fifth variant and this
  //     file stops compiling;
  //   * pins the near-miss the type exists to prevent: one solution found
  //     before the budget tripped is NOT uniqueness.
  //
  // The other half is a review grep, recorded in CLAUDE.md alongside the
  // containment set:  grep -rn "default:" engine/lib   must stay comment-only.
  // ═════════════════════════════════════════════════════════════════════════
  group('the verdict type is unmistakable', () {
    // ⚠️ NO `default:` and no `_` arm, deliberately. This switch is
    // exhaustive over a sealed hierarchy; that is what makes it a test.
    String label(SolutionCount c) => switch (c) {
          UniqueSolution() => 'UniqueSolution',
          MultipleSolutions() => 'MultipleSolutions',
          NoSolution() => 'NoSolution',
          SearchAbandoned() => 'SearchAbandoned',
        };

    const samples = <String, SolutionCount>{
      'UniqueSolution': UniqueSolution(7),
      'MultipleSolutions': MultipleSolutions(7),
      'NoSolution': NoSolution(7),
      'SearchAbandoned': SearchAbandoned(7, 1),
    };

    test('every variant maps to itself and to nothing else', () {
      samples.forEach((name, value) => expect(label(value), name));
    });

    test('the four variants are mutually exclusive types', () {
      final matchers = <String, Matcher>{
        'UniqueSolution': isA<UniqueSolution>(),
        'MultipleSolutions': isA<MultipleSolutions>(),
        'NoSolution': isA<NoSolution>(),
        'SearchAbandoned': isA<SearchAbandoned>(),
      };
      samples.forEach((name, value) {
        matchers.forEach((other, matcher) {
          if (name == other) {
            expect(value, matcher);
          } else {
            expect(value, isNot(matcher), reason: '$name must not be $other');
          }
        });
      });
    });

    test('SearchAbandoned with ONE solution found is NOT a unique verdict',
        () {
      // The near-miss, stated as an assertion. An abandoned search that had
      // already found one solution proves nothing: the second may sit in the
      // subtree the budget stopped it from exploring. Under the old int API
      // this case did not exist — the search simply ran on — and any future
      // refactor that "helpfully" collapses it into UniqueSolution fails
      // here.
      const a = SearchAbandoned(10, 1);
      expect(a, isNot(isA<UniqueSolution>()));
      expect(a.solutionsFound, 1);
    });

    test('every verdict carries its cost', () {
      samples.forEach((_, value) => expect(value.nodesVisited, 7));
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE NODE BUDGET (Commit S-c1a) — that it actually trips, that it is
  // deterministic, and that a proven verdict beats it.
  // ═════════════════════════════════════════════════════════════════════════
  group('the node budget', () {
    // ⚠️ THE FIXTURE IS GENERATED, AND THAT IS DELIBERATE — read this before
    // asking why a solver test imports the generator.
    //
    // These tests need a puzzle that is UNIQUE (so the search can never
    // short-circuit to MultipleSolutions, and abandonment — not a verdict — is
    // what a starved budget must produce) AND costs MORE THAN ONE NODE (so a
    // budget below its cost can trip). On our hand-built solved grids those two
    // properties are MUTUALLY EXCLUSIVE: uniqueness comes from cage-forcing,
    // and cage-forcing is exactly what Commit S-c3b's forced-move cascade
    // collapses — a hand-built unique Killer puzzle solves in ONE node. (This
    // is why the old `uniqueSix()` fixture, four blanks + a separating cage,
    // broke at S-c3b: the cage forced (0,0), which cascaded to the other three,
    // and it now completes in a single node. Its removal is that break, fixed.)
    //
    // A puzzle that is unique but NOT naked-single-solvable is, by definition,
    // one that requires a real technique — which is a GENERATED puzzle. A
    // Medium 6x6 needs the Rule of 45 to GRADE; the branch-and-count uniqueness
    // search has no Rule of 45, so its cascade stalls and it MUST branch to
    // prove uniqueness. Unique by construction (the generator returns only
    // after countSolutions confirms UniqueSolution) and branchy by tier.
    // grader_test.dart's setUpAll generates its fixture the same way and for
    // the same reason.
    //
    // ── SELF-CALIBRATING, NO RECORDED CONSTANT — the lesson from what broke ──
    // The branchy cost is INCIDENTAL: Commit S-c3c will move it. So it is
    // MEASURED into `branchyCost` every run and every budget derives from it —
    // never hardcoded. A hardcoded floor is precisely the `>= 4 nodes`
    // assumption S-c3b falsified. Contrast kForcedChainNodesAtSc3b, a PROVABLE
    // floor that IS hardcoded. Hardcode provable floors; measure incidental
    // costs.
    late final KillerPuzzle branchy;
    late final int branchyCost;

    setUpAll(() {
      const free = KillerSolver(budget: SolverBudget.unlimited);
      try {
        branchy = KillerGenerator()
            .generate(config: _six, difficulty: Difficulty.medium, seed: 7)
            .puzzle;
      } on GenerationFailure catch (e) {
        fail('FIXTURE SELECTION problem, NOT an engine bug: seed 7 failed to '
            'produce a 6x6 Medium puzzle for the budget tests. Pick another '
            'seed and re-run — the tests below need any unique, branchy 6x6. '
            'Underlying: $e');
      }
      branchyCost = free.countSolutions(branchy).nodesVisited;
    });

    KillerPuzzle emptySix() => KillerPuzzle(
          config: _six,
          cages: const [],
          board: Board.empty(_six),
        );

    test('CONTROL — the generated fixture is unique AND branches', () {
      // Without this, the starve tests would pass just as well if the fixture
      // were broken. It establishes both properties the starve tests assume.
      const free = KillerSolver(budget: SolverBudget.unlimited);
      expect(free.countSolutions(branchy), isA<UniqueSolution>(),
          reason: 'the generator only returns UniqueSolution puzzles');
      expect(branchyCost, greaterThan(1),
          reason: 'a Medium puzzle REQUIRES rung 3 (Rule of 45) to grade, and '
              'the uniqueness search has no Rule of 45 — so its cascade must '
              'stall and the search must branch, costing > 1 node. If this '
              'fails, a Medium puzzle became naked-single-solvable, which is a '
              'DISAGREEMENT between the TierTable and the solver about what '
              'Medium means — a grading finding, not a bug in this test.');
    });

    test('a starved budget ABANDONS rather than answering', () {
      // Starve to one node below the MEASURED cost — self-calibrating, so it
      // can never inherit a stale floor the way the removed uniqueSix() did.
      final starved =
          KillerSolver(budget: SolverBudget(maxNodes: branchyCost - 1));
      final r = starved.countSolutions(branchy);
      expect(r, isA<SearchAbandoned>());
      expect(r.nodesVisited, branchyCost - 1,
          reason: 'it tripped ON the budget, not on something else');
      expect((r as SearchAbandoned).solutionsFound, lessThan(2),
          reason: 'unique, so a second solution can never be found — the trip '
              'is always an abandonment, never a MultipleSolutions');
    });

    test('an abandoned search NEVER reports Unique or None', () {
      // THE SAFETY PROPERTY, and the reason this commit exists. Nothing is
      // proven when the budget trips: a second solution may sit in the
      // unexplored subtree, and so may a first. Every budget here is < the
      // measured cost, so every call must abandon.
      for (final n in {1, 2, branchyCost - 1}) {
        final r = KillerSolver(budget: SolverBudget(maxNodes: n))
            .countSolutions(branchy);
        expect(r, isA<SearchAbandoned>(), reason: 'maxNodes: $n');
        expect(r, isNot(isA<UniqueSolution>()), reason: 'maxNodes: $n');
        expect(r, isNot(isA<NoSolution>()), reason: 'maxNodes: $n');
        expect(r.nodesVisited, n);
      }
    });

    test('abandonment is REPRODUCIBLE — the whole argument for nodes', () {
      // A WALL-CLOCK budget could not pass this test, and that is the point.
      // The same call would abandon on a slow machine and complete on a fast
      // one, which would make the GENERATOR machine-dependent: a partition
      // abandoned here is accepted there, so a seeded request yields a
      // different puzzle per machine (invariant #6) and grader_test.dart's
      // seed-7 / 152-attempt ablation fixture is silently un-pinned.
      final starved =
          KillerSolver(budget: SolverBudget(maxNodes: branchyCost - 1));
      final runs = [
        for (int i = 0; i < 5; i++) starved.countSolutions(branchy)
      ];
      expect(runs, everyElement(isA<SearchAbandoned>()));
      expect(runs.map((r) => r.nodesVisited).toSet(), {branchyCost - 1});
    });

    test('two solutions found BEATS the budget — a proof survives it', () {
      // Mirrors _count's ordering: `stop` (which includes "two found") is
      // checked BEFORE `overBudget`, because a solution already found cannot
      // be un-found by an unexplored subtree.
      //
      // Both budgets below are DERIVED from the fixture's own measured cost,
      // not chosen: N is exactly what the unbounded search spent, so a budget
      // of N completes and a budget of N-1 cannot.
      const free = KillerSolver(budget: SolverBudget.unlimited);
      final baseline = free.countSolutions(emptySix());
      expect(baseline, isA<MultipleSolutions>());
      final n = baseline.nodesVisited;

      expect(
          KillerSolver(budget: SolverBudget(maxNodes: n))
              .countSolutions(emptySix()),
          isA<MultipleSolutions>(),
          reason: 'the second solution is found on the last permitted node');

      final justShort = KillerSolver(budget: SolverBudget(maxNodes: n - 1))
          .countSolutions(emptySix());
      expect(justShort, isA<SearchAbandoned>(),
          reason: 'one node fewer and nothing is proven');
      expect(justShort.nodesVisited, n - 1);
    });

    test('unlimited is opt-in — the default carries the standard budget', () {
      expect(const KillerSolver().budget, same(SolverBudget.standard));
      expect(SolverBudget.standard.isUnlimited, isFalse,
          reason: 'the default must be a real ceiling, not a no-op');
      expect(SolverBudget.unlimited.isUnlimited, isTrue);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // [discovery] BUDGET CALIBRATION (Commit S-c1a)
  //
  // The standard budget must be traceable to a MEASUREMENT, not a guess, and
  // this is that measurement for the solver's own fixtures. The generator's
  // in-loop tail — which is the distribution that actually matters — is
  // measured in killer_generator_test.dart and grader_test.dart via
  // GenerationStats.maxUniquenessNodes.
  //
  // These prints are deliberate output noise, same discipline as the perf
  // smoke above. The chosen constant and its margin live in the S-c1a commit
  // message.
  // ═════════════════════════════════════════════════════════════════════════
  group('[discovery] budget calibration', () {
    final fixtures = <String, KillerPuzzle>{
      '6x6 empty (find-2)': KillerPuzzle(
        config: _six,
        cages: const [],
        board: Board.empty(_six),
      ),
      '6x6 rectangle, separating cage (exhausts)': KillerPuzzle(
        config: _six,
        cages: [_separatingCage()],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      ),
      '6x6 rectangle, no cages (exhausts, 2 solutions)': KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6, blank: _swapped),
      ),
      '6x6 blanked row (exhausts)': KillerPuzzle(
        config: _six,
        cages: const [],
        board: _boardFrom(_six, _gridA6,
            blank: [for (int c = 0; c < 6; c++) (0, c)]),
      ),
      '9x9 blanked row (exhausts)': KillerPuzzle(
        config: _nine,
        cages: const [],
        board: _boardFrom(_nine, _solved9,
            blank: [for (int c = 0; c < 9; c++) (0, c)]),
      ),
      '9x9 givens-free, full partition (find-2)': KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: Board.empty(_nine),
      ),
      '9x9 blanked row, full partition (exhausts)': KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: _boardFrom(_nine, _solved9,
            blank: [for (int c = 0; c < 9; c++) (0, c)]),
      ),
    };

    test('node counts for every solver fixture', () {
      const free = KillerSolver(budget: SolverBudget.unlimited);
      for (final entry in fixtures.entries) {
        final r = free.countSolutions(entry.value);
        print('[discovery] ${entry.key}: ${r.nodesVisited} nodes '
            '-> ${r.runtimeType}');
      }
    });

    test('the standard budget never fired on any fixture', () {
      // ⚠️ Run under the STANDARD budget, not unlimited. Without this,
      // "the plumbing works" and "the budget stayed silent" are
      // indistinguishable in the calibration run, and a bug that trips the
      // budget spuriously would read as a clean measurement pass.
      const standard = KillerSolver();
      for (final entry in fixtures.entries) {
        expect(standard.countSolutions(entry.value),
            isNot(isA<SearchAbandoned>()),
            reason: '${entry.key} tripped the standard budget');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // S-c3b — THE CASCADE MUST ACTUALLY FIRE
  //
  // ⚠️ WHY THIS GROUP EXISTS, AND WHY THE GOLDEN CORPUS STRUCTURALLY CANNOT
  // DO ITS JOB. `solver_golden_corpus_test.dart` asserts VERDICT IDENTITY and
  // nothing else, BY DESIGN — node counts are printed there, never asserted,
  // because they are expected to move. The consequence is a blind spot the
  // corpus cannot cover: an S-c3b implementation that never detects the
  // one-legal-digit case leaves EVERY corpus verdict correct while the probe
  // measures nothing. A green suite reporting a no-op as a result is the
  // worst failure mode available here, because it looks exactly like success.
  //
  // These tests are the only thing in the repo that can see that.
  //
  // ── WHAT THE PROBE SAVES, AND WHAT IT DOES NOT ──────────────────────────
  //
  //   forced move            -> saves exactly 1 node (absorbed into parent)
  //   dead end via a chain   -> saves 1 node (rescan finds it pre-recursion)
  //   dead end via a branch  -> saves 0; that node is already spent
  //
  // Total ~= forced placements + dead ends terminating forced chains. The
  // probe does NOT narrow the branching factor at branch points — a cell with
  // five legal digits still spawns five children. That is why it is a
  // MEASUREMENT and cannot become the fix.
  // ═════════════════════════════════════════════════════════════════════════
  group('S-c3b — the cascade must actually fire', () {
    const free = KillerSolver(budget: SolverBudget.unlimited);

    test('the forced-chain fixture is shaped as its derivation claims', () {
      final puzzle = _forcedChainPuzzle();
      var empty = 0;
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          if (puzzle.board.isEmpty(r, c)) empty++;
        }
      }
      expect(empty, 17,
          reason: 'row 0 (9 cells) + column 0 below it (8 more). If this is '
              'wrong the paper derivation above does not describe this '
              'fixture, and its node count means nothing.');
      expect(free.countSolutions(puzzle), isA<UniqueSolution>(),
          reason: 'a solve with no branch point has exactly one completion');
    });

    test('the forced chain costs EXACTLY its post-cascade floor', () {
      final r = free.countSolutions(_forcedChainPuzzle());
      expect(r.nodesVisited, kForcedChainNodesAtSc3b,
          reason: 'pinned EXACTLY, not to a tolerance — the search carries no '
              'randomness. This is the PROVABLE FLOOR (1): the fixture is '
              'entirely forced, so the cascade collapses all 17 placements '
              'into the one node that runs the terminal scan. It was '
              '$kForcedChainNodesAtDe61f3b at de61f3b, before the cascade; the '
              'drop to $kForcedChainNodesAtSc3b is the probe working.');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // S-c3b's TARGET — NOW LIVE. The `skip:` came off in the same diff that
  // built the cascade; these are what proved the probe fires.
  //
  // The tests were written as the SPECIFICATION of what the probe must
  // achieve, BEFORE it existed, and landed SKIPPED in the test-only commit
  // (30800bd) rather than red — a knowingly-red suite across a commit boundary
  // trains everyone to ignore red, the same reason Commit S-b landed its perf
  // group SKIPPED. The implementation commit un-skipped them, which is the
  // moment a skipped test earns its keep: its whole value is realized when the
  // `skip:` comes off, and had it stayed on, the probe would never have been
  // measured.
  //
  // DIRECTION, not a pin. `<` survives S-c3c reducing the count further; an
  // exact value would have to be re-derived twice and would fail the second
  // time for the right reason at the wrong moment. The 1-2 node bar (a weak
  // pass is a finding) lives in the failure messages below, where it is read.
  // ═════════════════════════════════════════════════════════════════════════
  group('S-c3b — the probe reduces node counts', () {
    const free = KillerSolver(budget: SolverBudget.unlimited);

    test('the forced chain collapses', () {
      final r = free.countSolutions(_forcedChainPuzzle());
      expect(r.nodesVisited, lessThan(kForcedChainNodesAtDe61f3b),
          reason: 'every placement in this fixture is forced, so the cascade '
              'should absorb essentially all of them into one node. If this '
              'does not move, the one-legal-digit case is never detected and '
              'the probe is inert.\n'
              '⚠️ A WEAK PASS IS A FINDING, NOT A PASS. de61f3b costs '
              '$kForcedChainNodesAtDe61f3b = 17 forced placements + 1 '
              'terminal scan, so a working cascade lands near 1-2. Landing '
              'at, say, 15 satisfies this `<` while meaning the cascade '
              'fires on some placements and not others — diagnose that, do '
              'not bank it.');
      expect(r, isA<UniqueSolution>(),
          reason: 'and it must still be RIGHT — a faster wrong answer is the '
              'failure this whole series is built to prevent');
    });

    test('characterization set A collapses', () {
      // The same puzzle as the harness's set A and the corpus's Section 3,
      // built independently here. A real 9x9 cage partition, not a hand-built
      // chain — so this is the check that the cascade fires on the shape
      // generation actually produces.
      final puzzle = KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: Board.empty(_nine),
      );
      final r = free.countSolutions(puzzle);
      expect(r.nodesVisited, lessThan(kSetANodesAtDe61f3b),
          reason: 'set A cost $kSetANodesAtDe61f3b nodes at de61f3b, '
              'reproduced by two independent instruments. A probe that fires '
              'on a hand-built chain but not here has not been measured on '
              'anything generation will ever hand it.');
      expect(r, isA<MultipleSolutions>(),
          reason: 'set A is not unique, and staying not-unique is the point');
    });
  });
}
