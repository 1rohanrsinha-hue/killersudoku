import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ───────────────────────────────────────────────────────────────────────────
// CageSumRule is the MINIMAL sum-legality predicate the branch-and-count
// uniqueness search calls. It answers one question: given what is already
// placed in this cage, can the cage still reach its target?
//
//   e == 0 (cage full)  → legal iff the total is EXACTLY the target
//   e >  0 (cells left) → legal iff  minSum(e smallest available digits)
//                                     ≤ remaining ≤
//                                    maxSum(e largest available digits)
//
// "available" = config.digits minus the digits already placed IN THIS CAGE.
// Everything is COMPUTED from cage size + target + remaining cells. There is
// no sum→digits lookup table (CLAUDE.md invariant #2).
//
// The exact check is what makes the solution COUNT correct; the interval check
// is sound pruning that never rejects a reachable solution. See the
// `documented gap` group at the bottom for what it deliberately does NOT
// catch — that is rung 1 / step 6 territory.
// ───────────────────────────────────────────────────────────────────────────

const _rule = CageSumRule();

final _nine = GridConfig.classic9();
final _six = GridConfig.six();

/// A board with specific cells pre-set. Deliberately does NOT check global
/// Sudoku legality — CageSumRule is about sums alone, and the solver applies
/// no-repeat separately via unitPeersOf.
Board _boardWith(GridConfig cfg, Map<(int, int), int> values) {
  final board = Board.empty(cfg);
  values.forEach((cell, v) => board.setValue(cell.$1, cell.$2, v));
  return board;
}

/// A cage occupying the first [size] cells of row 0.
Cage _rowCage(GridConfig cfg, int size, int sum) =>
    Cage(cfg, [for (int c = 0; c < size; c++) (0, c)], sum);

void main() {
  group('placed / empty accounting', () {
    test('an untouched cage has nothing placed', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = Board.empty(_nine);
      expect(_rule.placedDigits(board, cage), isEmpty);
      expect(_rule.placedSum(board, cage), 0);
      expect(_rule.emptyCellCount(board, cage), 3);
    });

    test('a partially filled cage reports only its own cells', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {
        (0, 0): 4,
        (0, 1): 6,
        (0, 5): 9, // outside the cage — must be ignored
      });
      expect(_rule.placedDigits(board, cage), {4, 6});
      expect(_rule.placedSum(board, cage), 10);
      expect(_rule.emptyCellCount(board, cage), 1);
    });

    test('a full cage has no empty cells', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {(0, 0): 4, (0, 1): 5, (0, 2): 6});
      expect(_rule.placedSum(board, cage), 15);
      expect(_rule.emptyCellCount(board, cage), 0);
    });
  });

  group('untouched cages are always legal', () {
    // Cage's own constructor already rejects impossible targets, so an
    // untouched cage can always still reach its target by construction.
    test('9x9: every legal target passes on an empty board', () {
      final board = Board.empty(_nine);
      for (int size = 1; size <= 5; size++) {
        final min = Cage.minSumFor(_nine, size);
        final max = Cage.maxSumFor(_nine, size);
        for (int target = min; target <= max; target++) {
          expect(_rule.canStillReachTarget(board, _rowCage(_nine, size, target)),
              isTrue,
              reason: 'size $size target $target');
        }
      }
    });

    test('6x6: every legal target passes on an empty board', () {
      final board = Board.empty(_six);
      for (int size = 1; size <= 4; size++) {
        final min = Cage.minSumFor(_six, size);
        final max = Cage.maxSumFor(_six, size);
        for (int target = min; target <= max; target++) {
          expect(_rule.canStillReachTarget(board, _rowCage(_six, size, target)),
              isTrue,
              reason: 'size $size target $target');
        }
      }
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // EXACTNESS — the half that makes the solution count CORRECT. A complete
  // assignment has every cage at e == 0, so every cage is verified to hit its
  // target exactly. No wrong solution can be counted.
  // ─────────────────────────────────────────────────────────────────────────
  group('full cage: exact target required', () {
    test('exact total passes', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {(0, 0): 4, (0, 1): 5, (0, 2): 6});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });

    test('total one over fails', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {(0, 0): 4, (0, 1): 5, (0, 2): 7});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });

    test('total one under fails', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {(0, 0): 4, (0, 1): 5, (0, 2): 5});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });

    test('single-cell cage: only its exact digit passes', () {
      final cage = Cage(_nine, [(4, 4)], 5);
      expect(
          _rule.canStillReachTarget(_boardWith(_nine, {(4, 4): 5}), cage), isTrue);
      expect(_rule.canStillReachTarget(_boardWith(_nine, {(4, 4): 4}), cage),
          isFalse);
      expect(_rule.canStillReachTarget(_boardWith(_nine, {(4, 4): 6}), cage),
          isFalse);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // BOUNDS PRUNING — sound but not complete. Never rejects a state that could
  // extend to a valid solution; may accept a dead one (see `documented gap`).
  // ─────────────────────────────────────────────────────────────────────────
  group('partial cage: overshoot is rejected', () {
    test('a single digit already past the target fails', () {
      // 3-cell cage targeting 8; placing 9 overshoots outright.
      final cage = _rowCage(_nine, 3, 8);
      final board = _boardWith(_nine, {(0, 0): 9});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });

    test('remaining below the minimum the empty cells can contribute fails', () {
      // Target 7, placed 6 → remaining 1, but two cells must contribute >= 1+2.
      final cage = _rowCage(_nine, 3, 7);
      final board = _boardWith(_nine, {(0, 0): 6});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });
  });

  group('partial cage: undershoot is rejected', () {
    test('remaining above the maximum the empty cells can contribute fails', () {
      // Target 24 (= 7+8+9), placed 1 → remaining 23, but two cells cap at 8+9.
      final cage = _rowCage(_nine, 3, 24);
      final board = _boardWith(_nine, {(0, 0): 1});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });
  });

  group('partial cage: feasible states pass', () {
    test('mid-range remaining passes', () {
      final cage = _rowCage(_nine, 3, 15);
      final board = _boardWith(_nine, {(0, 0): 5});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });

    test('remaining exactly at the minimum passes', () {
      // Target 6 (= 1+2+3), placed 1 → remaining 5, and 2+3 = 5 exactly.
      final cage = _rowCage(_nine, 3, 6);
      final board = _boardWith(_nine, {(0, 0): 1});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });

    test('remaining exactly at the maximum passes', () {
      // Target 24, placed 9 → remaining 15, and 7+8 = 15 exactly.
      final cage = _rowCage(_nine, 3, 24);
      final board = _boardWith(_nine, {(0, 0): 9});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // AVAILABILITY NARROWING — the bound uses config.digits MINUS the digits
  // already placed in this cage, not the raw digit range. These are the tests
  // that fail if the rule naively bounds with all digits.
  //
  // Note: the narrowing binds mostly on the MAX side. It rarely binds on the
  // min side because Cage's constructor already rejects any target below
  // minSumFor, so "remaining too small" shows up as plain overshoot (covered
  // above) rather than as a narrowing effect.
  // ─────────────────────────────────────────────────────────────────────────
  group('bounds narrow by digits already used in the cage', () {
    test('9x9: needing 9 again fails once 9 is spent', () {
      // Target 21, placed 9 and 3 → remaining 9 with ONE cell left. Only a 9
      // would do, and 9 is already used in this cage.
      // A naive bound over all digits would cap at 9 and wrongly accept.
      final cage = _rowCage(_nine, 3, 21);
      final board = _boardWith(_nine, {(0, 0): 9, (0, 1): 3});
      expect(_rule.placedDigits(board, cage), {9, 3});
      expect(_rule.canStillReachTarget(board, cage), isFalse,
          reason: 'the only digit that fits is 9, which this cage already used');
    });

    test('9x9: the same remaining passes when the big digit is still free', () {
      // Control for the test above: target 21, placed 8 and 4 → remaining 9,
      // and 9 is untouched, so it fits.
      final cage = _rowCage(_nine, 3, 21);
      final board = _boardWith(_nine, {(0, 0): 8, (0, 1): 4});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });

    test('6x6: needing 6 again fails once 6 is spent', () {
      // Target 13, placed 6 and 1 → remaining 6 with one cell left; 6 is gone.
      final cage = _rowCage(_six, 3, 13);
      final board = _boardWith(_six, {(0, 0): 6, (0, 1): 1});
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });

    test('6x6: control — remaining reachable with a free digit passes', () {
      // Target 13, placed 6 and 2 → remaining 5, and 5 is free.
      final cage = _rowCage(_six, 3, 13);
      final board = _boardWith(_six, {(0, 0): 6, (0, 1): 2});
      expect(_rule.canStillReachTarget(board, cage), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // The bound must come from config.digits, so the SAME cage shape and target
  // behaves differently on 6x6 and 9x9. This is invariant #4 (geometry from
  // config, never a literal) applied to sums.
  // ─────────────────────────────────────────────────────────────────────────
  group('bounds are config-derived, not hardcoded', () {
    test('a 2-cell cage needing 9 passes on 9x9 and fails on 6x6', () {
      final nineCage = Cage(_nine, [(0, 0), (0, 1)], 11);
      final sixCage = Cage(_six, [(0, 0), (0, 1)], 11);

      expect(
          _rule.canStillReachTarget(_boardWith(_nine, {(0, 0): 2}), nineCage),
          isTrue,
          reason: '9 is a legal 9x9 digit');
      expect(_rule.canStillReachTarget(_boardWith(_six, {(0, 0): 2}), sixCage),
          isFalse,
          reason: '6x6 has no 9; the largest remaining digit is 6');
    });

    test('6x6 exactness still holds', () {
      final cage = _rowCage(_six, 3, 15); // 4+5+6, the 6x6 maximum
      expect(
          _rule.canStillReachTarget(
              _boardWith(_six, {(0, 0): 4, (0, 1): 5, (0, 2): 6}), cage),
          isTrue);
      expect(
          _rule.canStillReachTarget(
              _boardWith(_six, {(0, 0): 3, (0, 1): 5, (0, 2): 6}), cage),
          isFalse);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // SEPARATION OF CONCERNS — this rule polices SUMS ONLY. Cage no-repeat is
  // enforced by the solver through unitPeersOf, not here. A cage holding a
  // duplicate is not this predicate's business to reject.
  // ─────────────────────────────────────────────────────────────────────────
  group('no-repeat is not this rule\'s job', () {
    test('a duplicated digit does not by itself make the cage illegal', () {
      // Target 7, placed 2 and 2 → remaining 3 with one cell left. Arithmetic
      // is satisfiable, so the SUM rule says yes. The duplicate is rejected
      // elsewhere, by unit no-repeat.
      final cage = _rowCage(_nine, 3, 7);
      final board = _boardWith(_nine, {(0, 0): 2, (0, 1): 2});
      expect(_rule.canStillReachTarget(board, cage), isTrue,
          reason: 'sum arithmetic is fine; no-repeat is enforced elsewhere');
    });

    test('placedSum counts values, placedDigits deduplicates', () {
      final cage = _rowCage(_nine, 3, 7);
      final board = _boardWith(_nine, {(0, 0): 2, (0, 1): 2});
      expect(_rule.placedSum(board, cage), 4, reason: 'arithmetic total');
      expect(_rule.placedDigits(board, cage), {2}, reason: 'set of digits used');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // THE DOCUMENTED GAP — what step 4 deliberately does NOT catch.
  //
  // The interval check verifies `remaining` lies WITHIN the achievable range;
  // it does not verify that some subset of the available digits sums EXACTLY
  // to it. Bounds are necessary, not sufficient. A dead state can survive and
  // be explored, costing time.
  //
  // This never produces a wrong COUNT: a state is only tallied when every cage
  // is complete, and completion runs the exact check. The cost is wasted
  // search, not a false solution.
  //
  // ⚠️ RUNG 1 DOES NOT CLOSE THIS, and an earlier version of this comment was
  // wrong to say it would. `CageCombinations` computes exact digit-sets, but
  // rung 1 consumes them through `CandidateGrid` on the GRADING path.
  // CageSumRule is consumed by `KillerSolver` on the UNIQUENESS path, which
  // uses Board + mutate-in-place and touches neither CandidateGrid nor any
  // Technique. The two subsystems never meet, so the gap persists.
  //
  // It closes only if CageSumRule is deliberately routed through
  // CageCombinations — exact subset-sum feasibility instead of interval
  // bounds. That is a PERF DECISION, not an automatic consequence: enumeration
  // would run inside the solver's inner loop, and the measured numbers
  // (exhaustive 9x9 uniqueness proof <1ms) say bounds are currently
  // sufficient. Revisit only if generation proves slow AND profiling points
  // here.
  //
  // So this test does NOT flip on rung 1. It flips if and when that routing
  // decision is taken — rewrite it then, do not delete it.
  // ─────────────────────────────────────────────────────────────────────────
  group('documented gap: bounds accept some unreachable states', () {
    test('in-range but no pair of available digits actually sums to it', () {
      // 5-cell cage targeting 21, with 4, 5 and 6 placed (sum 15).
      // remaining = 6 across TWO cells; available = {1,2,3,7,8,9}.
      // Bounds: min 1+2 = 3, max 8+9 = 17, so 3 <= 6 <= 17 → accepted.
      // But the reachable 2-subset sums are {3,4,5,8,9,10,11,12,15,16,17}
      // and 6 is not among them. The state is dead and the rule cannot see it.
      final cage = _rowCage(_nine, 5, 21);
      final board = _boardWith(_nine, {(0, 0): 4, (0, 1): 5, (0, 2): 6});

      expect(_rule.emptyCellCount(board, cage), 2);
      expect(_rule.placedSum(board, cage), 15);

      // Prove the state really is unreachable, rather than asserting it.
      final available = {..._nine.digits}..removeAll({4, 5, 6});
      final reachable = <int>{};
      for (final a in available) {
        for (final b in available) {
          if (a != b) reachable.add(a + b);
        }
      }
      expect(reachable, isNot(contains(6)),
          reason: 'no two distinct available digits sum to 6');

      // ...and yet the rule accepts it. This is the gap, stated honestly.
      expect(_rule.canStillReachTarget(board, cage), isTrue,
          reason: 'bounds-only pruning cannot see subset-sum infeasibility');
    });

    test('the exact check still rejects the dead state at completion', () {
      // The safety net: however the search fills those two cells, the cage
      // total cannot equal 21, so the exact check refuses to count it.
      final cage = _rowCage(_nine, 5, 21);
      final board = _boardWith(_nine, {
        (0, 0): 4,
        (0, 1): 5,
        (0, 2): 6,
        (0, 3): 1,
        (0, 4): 2, // total 18, not 21
      });
      expect(_rule.emptyCellCount(board, cage), 0);
      expect(_rule.canStillReachTarget(board, cage), isFalse);
    });
  });
}
