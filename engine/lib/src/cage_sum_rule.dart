import 'board.dart';
import 'cage.dart';

/// The minimal cage-SUM legality predicate used by Killer uniqueness checking.
///
/// [CandidateGrid] enforces no-repeat across all four unit kinds but knows
/// nothing about sums. This rule supplies the missing half, and the two
/// together are what make branch-and-count Killer-aware rather than classic
/// (CLAUDE.md invariant #1).
///
/// The predicate answers one question — given what is already placed in this
/// cage, can it still reach its target?
///
/// * **cage full (no empty cells)** — legal iff the total is EXACTLY the
///   target. This half is what makes the solution COUNT correct: branch-and-
///   count only tallies complete assignments, and every cage is complete in a
///   complete assignment, so no wrong solution can be counted.
/// * **cells remaining** — legal iff `remaining` falls between the smallest
///   and largest totals the empty cells could still contribute. This half is
///   pure pruning. It is SOUND — a state that can extend to a valid solution
///   always passes it — so it never discards a real solution; it only ends
///   hopeless branches sooner.
///
/// Everything is COMPUTED from cage size, target, and the digits still
/// available. There is no `sum -> digits` lookup table anywhere (invariant #2).
///
/// ## What this deliberately does NOT catch
///
/// The interval check verifies `remaining` lies WITHIN the achievable range;
/// it does not verify that some subset of the available digits sums EXACTLY to
/// it. Bounds are necessary, not sufficient. A 5-cell cage targeting 21 with
/// 4, 5 and 6 placed needs 6 more across two cells from {1,2,3,7,8,9} — the
/// bounds (3..17) accept it, though no two of those digits sum to 6.
///
/// The cost is wasted search, never a wrong count: the dead branch is explored
/// and then rejected by the exact check at completion.
///
/// Three gaps close in rung 1 / step 6, when the combination engine computes
/// exact digit-sets from size + sum:
///   1. exact subset-sum feasibility (the case above),
///   2. assignability of surviving combinations to specific cells
///      (SOLVER_DESIGN.md §3's matching question),
///   3. DEDUCTION rather than rejection — this rule only refuses illegal
///      placements; rung 1 eliminates candidates, which is what makes a
///      givens-free puzzle tractable at all.
///
/// See `cage_sum_rule_test.dart`'s `documented gap` group, which proves the
/// gap rather than asserting it and is meant to FLIP (not be deleted) when
/// rung 1 lands.
class CageSumRule {
  const CageSumRule();

  /// The distinct digits currently placed in [cage].
  ///
  /// A set, so a cage holding the same digit twice reports it once. That is
  /// deliberate: this is the "which digits are spent" question, and no-repeat
  /// is enforced elsewhere, through `KillerPuzzle.unitPeersOf`.
  Set<int> placedDigits(Board board, Cage cage) {
    final digits = <int>{};
    for (final (r, c) in cage.cells) {
      final v = board.valueAt(r, c);
      if (v != 0) digits.add(v);
    }
    return digits;
  }

  /// The arithmetic total of the values placed in [cage].
  ///
  /// Sums VALUES, not distinct digits — a duplicated digit counts twice, which
  /// is what makes the exact check reject it on sum grounds when it matters.
  /// Empty cells hold 0 and contribute nothing.
  int placedSum(Board board, Cage cage) {
    var total = 0;
    for (final (r, c) in cage.cells) {
      total += board.valueAt(r, c);
    }
    return total;
  }

  /// How many of [cage]'s cells are still empty.
  int emptyCellCount(Board board, Cage cage) {
    var count = 0;
    for (final (r, c) in cage.cells) {
      if (board.isEmpty(r, c)) count++;
    }
    return count;
  }

  /// Whether [cage] can still reach its target given the current board.
  ///
  /// This is the predicate the branch-and-count search calls. It reads board
  /// state and cage geometry only — it does not touch `CandidateGrid` or any
  /// combination machinery.
  bool canStillReachTarget(Board board, Cage cage) {
    final remaining = cage.sum - placedSum(board, cage);
    final empty = emptyCellCount(board, cage);

    // Cage complete: the total must be exactly right. This is the check that
    // makes the count correct.
    if (empty == 0) return remaining == 0;

    // ── The narrowed available set ───────────────────────────────────────
    // The bound must fold over the digits STILL AVAILABLE TO THIS CAGE —
    // config.digits minus the digits it has already spent — not over the raw
    // digit range by cage size (which is what Cage.minSumFor/maxSumFor do at
    // construction time, when nothing is placed yet).
    //
    // The difference is load-bearing. A 3-cell cage targeting 21 holding 9 and
    // 3 needs 9 more from one cell; bounding over the raw range caps at 9 and
    // wrongly accepts, because it cannot see that this cage already spent its
    // 9. Narrowing caps at 8 and correctly rejects.
    //
    // config.digits is ascending, and this preserves that order, so `take`
    // yields the smallest available and `reversed.take` the largest.
    final spent = placedDigits(board, cage);
    final available = [
      for (final d in board.config.digits)
        if (!spent.contains(d)) d,
    ];

    // Defensive: a cage can never have more empty cells than available digits
    // (a cage holds at most `size` cells), but guard so `take` is always safe.
    if (available.length < empty) return false;

    // ── The fold, over `available` — NOT over the raw digit range ─────────
    final minPossible = available.take(empty).fold(0, (a, b) => a + b);
    final maxPossible = available.reversed.take(empty).fold(0, (a, b) => a + b);

    return remaining >= minPossible && remaining <= maxPossible;
  }
}
