import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RuleOf45MultiRegion — rung 5. Combines k adjacent parallel regions (rows or
// columns, k ∈ {2,3}) and runs the Rule of 45 over the union.
//
// SOUNDNESS. The union of k disjoint full lines sums to exactly k × regionSum,
// as an arithmetic identity independent of any cage. So the target is always
// the true total, and the single-cell deduction is sound IFF exactly one cell
// of the union is unaccounted for (|unknowns| == 1 — everything else in a
// contained cage or placed). RegionSum.innie already enforces that, which is
// why it is reused UNCHANGED.
//
// The condition is NOT "at least one constituent region is fully covered" —
// that is stronger than soundness requires and would decline valid deductions.
// The keystone group below proves it: a union where NEITHER row is fully
// covered (every cage straddles the two rows) but exactly one cell is
// uncovered still fires, correctly. The genuine unsound case is TWO+ uncovered
// cells — their sum is known but no individual is forced — and there the rung
// must DECLINE.
//
// ⚠️ 6×6 targets re-derived from regionSum 21: 2×21 = 42, 3×21 = 63. Never
// transferred from 9×9's 90/135.
// ═══════════════════════════════════════════════════════════════════════════

const _multi = RuleOf45MultiRegion();

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

KillerPuzzle _puzzle(GridConfig cfg, List<Cage> cages, {Board? board}) =>
    KillerPuzzle(config: cfg, cages: cages, board: board ?? Board.empty(cfg));

List<Set<int>> _snapshot(CandidateGrid grid) => [
      for (int r = 0; r < grid.config.size; r++)
        for (int c = 0; c < grid.config.size; c++) {...grid.candidates(r, c)},
    ];

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // THE KEYSTONE — |unknowns| == 1, achieved WITHOUT any region fully covered.
  //
  // rows 0-1 union, target 2 × 45 = 90. Every cage straddles both rows, so
  // neither row alone has a single-region deduction (rung 3 finds nothing).
  //   7 vertical pairs (cols 0-6):  5+7+9+11+13+15+8            = 68
  //   3-cell straddler {(0,7),(1,7),(1,8)}: 8 + 2 + 3           = 13
  //   17 of 18 cells covered; (0,8) is the one uncovered cell.
  //   innie(0,8) = 90 − 81 = 9  (= the true row-0 value).
  //
  // A "requires a full region" precondition would WRONGLY decline this. That
  // it fires is the whole point of the rung and of this fork.
  // ═════════════════════════════════════════════════════════════════════════
  group('fires with |unknowns| == 1 and NO region fully covered', () {
    List<Cage> keystoneCages() => [
          Cage(_nine, [(0, 0), (1, 0)], 5),
          Cage(_nine, [(0, 1), (1, 1)], 7),
          Cage(_nine, [(0, 2), (1, 2)], 9),
          Cage(_nine, [(0, 3), (1, 3)], 11),
          Cage(_nine, [(0, 4), (1, 4)], 13),
          Cage(_nine, [(0, 5), (1, 5)], 15),
          Cage(_nine, [(0, 6), (1, 6)], 8),
          Cage(_nine, [(0, 7), (1, 7), (1, 8)], 13),
        ];

    test('9x9: the single uncovered cell is placed, value correct', () {
      final grid = CandidateGrid(_puzzle(_nine, keystoneCages()));
      expect(grid.board.isEmpty(0, 8), isTrue, reason: 'givens-free');

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 8), 9);
    });

    test('9x9: no single row could have produced this (genuinely multi-region)',
        () {
      // Every cage straddles rows 0 and 1, so neither row, taken alone, has any
      // fully-contained cage — rung 3 (single region) is powerless here.
      final puzzle = _puzzle(_nine, keystoneCages());
      final rs = RegionSum();
      for (final r in [0, 1]) {
        expect(rs.containedCages(puzzle.cages, _nine.cellsInRow(r).toSet()),
            isEmpty,
            reason: 'row $r has no contained cage');
        expect(rs.innie(puzzle.cages, puzzle.board,
            _nine.cellsInRow(r).toSet(), 45), isNull);
      }
    });

    test('6x6: re-derived, target 2 × 21 = 42', () {
      // rows 0-1 union, T = 42. All cages straddle both rows.
      //   4 vertical pairs (cols 0-3): 5 + 7 + 9 + 5           = 26
      //   3-cell straddler {(0,4),(1,4),(1,5)}: 5 + 2 + 3       = 10
      //   11 of 12 covered; innie(0,5) = 42 − 36 = 6.
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (1, 0)], 5),
        Cage(_six, [(0, 1), (1, 1)], 7),
        Cage(_six, [(0, 2), (1, 2)], 9),
        Cage(_six, [(0, 3), (1, 3)], 5),
        Cage(_six, [(0, 4), (1, 4), (1, 5)], 10),
      ]));

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 5), 6);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE GENUINE UNSOUND CASE — two uncovered cells. Their SUM is forced, but
  // neither individual is, so the rung must DECLINE. A naive implementation
  // that placed a value here would be guessing.
  // ═════════════════════════════════════════════════════════════════════════
  group('declines with |unknowns| >= 2', () {
    test('9x9: two uncovered cells → no placement', () {
      // rows 0-1, 8 vertical pairs (cols 0-7) = 78, leaving (0,8) AND (1,8).
      // Their sum is 90 − 78 = 12 (= 9 + 3), known — but neither is forced.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (1, 0)], 5),
        Cage(_nine, [(0, 1), (1, 1)], 7),
        Cage(_nine, [(0, 2), (1, 2)], 9),
        Cage(_nine, [(0, 3), (1, 3)], 11),
        Cage(_nine, [(0, 4), (1, 4)], 13),
        Cage(_nine, [(0, 5), (1, 5)], 15),
        Cage(_nine, [(0, 6), (1, 6)], 8),
        Cage(_nine, [(0, 7), (1, 7)], 10),
      ]));

      final before = _snapshot(grid);
      expect(_multi.apply(grid), isFalse,
          reason: 'sum of the two cells is known; neither individual is');
      expect(grid.board.isEmpty(0, 8), isTrue);
      expect(grid.board.isEmpty(1, 8), isTrue);
      expect(_snapshot(grid), before);
    });

    test('6x6: two uncovered cells → no placement (target 42)', () {
      // rows 0-1, 5 vertical pairs (cols 0-4) = 33, leaving (0,5) AND (1,5).
      // Sum 42 − 33 = 9 (= 6 + 3), known; individuals not forced.
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (1, 0)], 5),
        Cage(_six, [(0, 1), (1, 1)], 7),
        Cage(_six, [(0, 2), (1, 2)], 9),
        Cage(_six, [(0, 3), (1, 3)], 5),
        Cage(_six, [(0, 4), (1, 4)], 7),
      ]));

      expect(_multi.apply(grid), isFalse);
      expect(grid.board.isEmpty(0, 5), isTrue);
      expect(grid.board.isEmpty(1, 5), isTrue);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // ORIENTATION — the rung tries COLUMN unions too, not just rows.
  // ═════════════════════════════════════════════════════════════════════════
  group('column unions', () {
    test('9x9: a column-pair innie is found', () {
      // cols 0-1 union, T = 90. Horizontal pairs {(r,0),(r,1)} straddle the two
      // columns; no ROW union can produce this (each row holds only one such
      // pair). 7 pairs (rows 0-6) = 68, 3-cell straddler {(7,0),(7,1),(8,0)} =
      // 8+2+9 = 19; (8,1) uncovered → 90 − 87 = 3.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 5),
        Cage(_nine, [(1, 0), (1, 1)], 7),
        Cage(_nine, [(2, 0), (2, 1)], 9),
        Cage(_nine, [(3, 0), (3, 1)], 11),
        Cage(_nine, [(4, 0), (4, 1)], 13),
        Cage(_nine, [(5, 0), (5, 1)], 15),
        Cage(_nine, [(6, 0), (6, 1)], 8),
        Cage(_nine, [(7, 0), (7, 1), (8, 0)], 19),
      ]));

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(8, 1), 3);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE k=3 RUNG — a deduction reachable only by combining THREE regions, so
  // it proves triples are actually tried (not just pairs).
  // ═════════════════════════════════════════════════════════════════════════
  group('three-region unions (k=3)', () {
    test('9x9: only the rows 0-2 union yields the innie (target 135)', () {
      // Vertical-3 cages span all three rows, so no k=2 window contains them.
      //   8 vertical-3 cages (cols 0-7): 12+15+18+12+15+18+12+15 = 117
      //   {(0,8),(1,8)} = 9 + 3 = 12; (2,8) uncovered → 135 − 129 = 6.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (1, 0), (2, 0)], 12),
        Cage(_nine, [(0, 1), (1, 1), (2, 1)], 15),
        Cage(_nine, [(0, 2), (1, 2), (2, 2)], 18),
        Cage(_nine, [(0, 3), (1, 3), (2, 3)], 12),
        Cage(_nine, [(0, 4), (1, 4), (2, 4)], 15),
        Cage(_nine, [(0, 5), (1, 5), (2, 5)], 18),
        Cage(_nine, [(0, 6), (1, 6), (2, 6)], 12),
        Cage(_nine, [(0, 7), (1, 7), (2, 7)], 15),
        Cage(_nine, [(0, 8), (1, 8)], 12),
      ]));

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(2, 8), 6);
    });

    test('6x6: re-derived, target 3 × 21 = 63', () {
      // 5 vertical-3 cages (cols 0-4): 7+10+13+10+13 = 53
      // {(0,5),(1,5)} = 6 + 3 = 9; (2,5) uncovered → 63 − 62 = 1.
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (1, 0), (2, 0)], 7),
        Cage(_six, [(0, 1), (1, 1), (2, 1)], 10),
        Cage(_six, [(0, 2), (1, 2), (2, 2)], 13),
        Cage(_six, [(0, 3), (1, 3), (2, 3)], 10),
        Cage(_six, [(0, 4), (1, 4), (2, 4)], 13),
        Cage(_six, [(0, 5), (1, 5)], 9),
      ]));

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(2, 5), 1);
    });
  });

  group('multi-region outie', () {
    test('9x9: a cage spilling one cell below the row-pair is deduced', () {
      // rows 0-1, T = 90, fully covered. 8 vertical pairs (cols 0-7) = 78; a
      // straddler {(0,8),(1,8),(2,8)} = 9+3+6 = 18 has TWO in-union cells (so
      // no competing innie) and spills (2,8). Outie = (78 + 18) − 90 = 6.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (1, 0)], 5),
        Cage(_nine, [(0, 1), (1, 1)], 7),
        Cage(_nine, [(0, 2), (1, 2)], 9),
        Cage(_nine, [(0, 3), (1, 3)], 11),
        Cage(_nine, [(0, 4), (1, 4)], 13),
        Cage(_nine, [(0, 5), (1, 5)], 15),
        Cage(_nine, [(0, 6), (1, 6)], 8),
        Cage(_nine, [(0, 7), (1, 7)], 10),
        Cage(_nine, [(0, 8), (1, 8), (2, 8)], 18),
      ]));

      expect(_multi.apply(grid), isTrue);
      expect(grid.board.valueAt(2, 8), 6);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE CAP — k is bounded at 3. A deduction that lives only at k=4 must be
  // left unfound; the boundary is asserted, not silently missed. What is
  // deferred (k≥4, non-adjacent unions, mixed-orientation unions) is documented
  // on the technique.
  // ═════════════════════════════════════════════════════════════════════════
  group('enumeration cap (k <= 3)', () {
    test('9x9: a k=4-only deduction is NOT found', () {
      // Vertical-4 cages span rows 0-3, so they are contained only in a 4-row
      // union — which the rung never forms. The lone innie (3,8) is therefore
      // unreachable, and every k<=3 window has many unknowns.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (1, 0), (2, 0), (3, 0)], 14),
        Cage(_nine, [(0, 1), (1, 1), (2, 1), (3, 1)], 18),
        Cage(_nine, [(0, 2), (1, 2), (2, 2), (3, 2)], 22),
        Cage(_nine, [(0, 3), (1, 3), (2, 3), (3, 3)], 16),
        Cage(_nine, [(0, 4), (1, 4), (2, 4), (3, 4)], 20),
        Cage(_nine, [(0, 5), (1, 5), (2, 5), (3, 5)], 24),
        Cage(_nine, [(0, 6), (1, 6), (2, 6), (3, 6)], 20),
        Cage(_nine, [(0, 7), (1, 7), (2, 7), (3, 7)], 24),
        Cage(_nine, [(0, 8), (1, 8), (2, 8)], 18),
      ]));

      expect(_multi.apply(grid), isFalse,
          reason: 'the only deduction needs a 4-row union; the cap is 3');
      expect(grid.board.isEmpty(3, 8), isTrue);
    });
  });

  group('standard rung shape', () {
    test('returns false with no cages, changing nothing', () {
      final grid = CandidateGrid(_puzzle(_nine, const []));
      final before = _snapshot(grid);
      expect(_multi.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('does not re-place an already-filled innie cell (isEmpty guard)', () {
      final board = Board.empty(_nine)..setValue(0, 8, 9);
      final grid = CandidateGrid(
        _puzzle(_nine, [
          Cage(_nine, [(0, 0), (1, 0)], 5),
          Cage(_nine, [(0, 1), (1, 1)], 7),
          Cage(_nine, [(0, 2), (1, 2)], 9),
          Cage(_nine, [(0, 3), (1, 3)], 11),
          Cage(_nine, [(0, 4), (1, 4)], 13),
          Cage(_nine, [(0, 5), (1, 5)], 15),
          Cage(_nine, [(0, 6), (1, 6)], 8),
          Cage(_nine, [(0, 7), (1, 7), (1, 8)], 13),
        ], board: board),
      );

      expect(_multi.apply(grid), isFalse,
          reason: 'the innie cell is already filled — nothing to deduce');
      expect(grid.board.valueAt(0, 8), 9);
    });

    test('the placement propagates to peers', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (1, 0)], 5),
        Cage(_nine, [(0, 1), (1, 1)], 7),
        Cage(_nine, [(0, 2), (1, 2)], 9),
        Cage(_nine, [(0, 3), (1, 3)], 11),
        Cage(_nine, [(0, 4), (1, 4)], 13),
        Cage(_nine, [(0, 5), (1, 5)], 15),
        Cage(_nine, [(0, 6), (1, 6)], 8),
        Cage(_nine, [(0, 7), (1, 7), (1, 8)], 13),
      ]));
      _multi.apply(grid); // places (0,8) = 9
      expect(grid.candidates(8, 8), isNot(contains(9)), reason: 'column peer');
    });

    test('has a name', () => expect(_multi.name, isNotEmpty));
  });
}
