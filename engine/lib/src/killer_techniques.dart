/// The Killer-native technique rungs — the deductions with no classic
/// analogue, written fresh rather than copy-adapted.
///
/// These are what make the engine work on a REAL puzzle. Everything in
/// `inherited_techniques.dart` needs some candidate already eliminated before
/// it can fire, and a generated Killer puzzle has no givens — every cell starts
/// with every digit. Rung 1 below is the entry point: it deduces from cage
/// sums alone, on an empty board.
library;

import 'cage_combinations.dart';
import 'candidate_grid.dart';
import 'region_sum.dart';
import 'technique.dart';

/// Rung 1 — narrow every cell of a cage to the digits some surviving
/// combination can still use.
///
/// For each cage: enumerate the digit-sets that sum to its target (COMPUTED,
/// never tabled — invariant #2), discard those its cells can no longer supply,
/// union what remains into a mask, and eliminate every digit outside that mask
/// from every cage cell. This is the combinations→cells half of
/// SOLVER_DESIGN.md §1.3.
///
/// The cells→combinations half needs no separate machinery. Candidates only
/// ever shrink, so the operations are monotone and the order they run in cannot
/// change where they converge: re-running this technique after a cell narrows
/// re-derives the smaller combination set and contracts the mask again. The
/// grader's fixpoint loop supplies the iteration, which is why
/// `CandidateGrid.eliminate`'s documented hook is deliberately left unused —
/// an event-driven version would reach the same answer, and cost cache
/// invalidation to do it.
///
/// **ELIMINATES ONLY, NEVER PLACES.** A one-cell cage narrows to a singleton
/// and rung 2's naked single places it. Duplicating that here would let this
/// rung claim credit for a cheaper deduction and inflate every puzzle's graded
/// difficulty (invariant #3).
///
/// **Iterates `puzzle.cages`, not `allUnits`.** The deduction needs the cage's
/// SUM, which `Unit` deliberately does not carry — units are the no-repeat
/// abstraction. Like `PointingPair`, this technique goes to the structure that
/// actually holds what it needs.
class CageMaskElimination implements Technique {
  const CageMaskElimination();

  static const CageCombinations _combinations = CageCombinations();

  @override
  String get name => 'cage combinations';

  @override
  bool apply(CandidateGrid grid) {
    for (final cage in grid.puzzle.cages) {
      // Cage-cell order, exactly `cage.size` entries — the contract
      // CageCombinations.survivors documents.
      //
      // Snapshotted rather than passed as live views. The mask is fully
      // computed before any elimination runs, so views would be safe today;
      // copying removes an ordering dependency a later edit could quietly
      // break, the same reason NakedPair snapshots its locked digits.
      final cellCandidates = [
        for (final (r, c) in cage.cells) {...grid.candidates(r, c)},
      ];

      final mask = _combinations.mask(
        grid.config,
        cage.size,
        cage.sum,
        cellCandidates,
      );

      var changed = false;
      for (final (r, c) in cage.cells) {
        // Elimination-side isEmpty guard. Redundant in a consistent grid — a
        // placed cell's digit is forced into every survivor by the per-cell
        // check, so it is never outside the mask — but kept so "placed implies
        // singleton" holds unconditionally rather than by an argument a future
        // caller could invalidate.
        if (!grid.board.isEmpty(r, c)) continue;

        for (final digit in grid.config.digits) {
          if (mask.contains(digit)) continue;
          if (grid.eliminate(r, c, digit)) changed = true;
        }
      }

      // One cage's worth of work per call, matching every other Technique.
      // Cages are disjoint and eliminate() is cell-local, so stopping here
      // reaches the same fixpoint a full sweep would — this is contract
      // consistency, not correctness.
      if (changed) return true;
    }

    return false;
  }
}

/// Rung 3 — the Rule of 45 over a single region.
///
/// Sweeps every row, column and box (target = `regionSum`), and PLACES the
/// value the region sum forces when exactly one cell is unaccounted for — an
/// innie (inside the region) or an outie (spilled outside by a straddling
/// cage). The arithmetic lives in [RegionSum]; this Technique feeds it regions
/// and applies the result.
///
/// ⚠️ GEOMETRY-DEPENDENT, so it reads `GridConfig`'s region enumeration
/// directly and never touches `allUnits` — a flat cell-set cannot answer
/// "which cages fall wholly inside this region". Same reason as [PointingPair].
///
/// It PLACES (the deduced value is exact), so it inherits the `isEmpty`
/// placement guard — the singleton-seeding consequence. Like rung 1 it works on
/// a GIVENS-FREE grid: the deduction is from cage sums, not from candidate
/// narrowing, so it can fire at move zero.
///
/// Innie is tried before outie per region. That ordering is load-bearing for
/// grading credit and for test fixtures: a single-in-cell straddler produces
/// BOTH a valid innie (its in-cell) and an outie, and innie-first means the
/// in-cell is placed rather than the spill — so an outie-only fixture needs a
/// straddler with two in-cells.
class RuleOf45SingleRegion implements Technique {
  const RuleOf45SingleRegion();

  static const RegionSum _region = RegionSum();

  @override
  String get name => 'rule of 45';

  @override
  bool apply(CandidateGrid grid) {
    final config = grid.config;
    final cages = grid.puzzle.cages;
    final target = config.regionSum;

    for (final region in config.regions()) {
      final cells = region.toSet();

      final deduction = _region.innie(cages, grid.board, cells, target) ??
          _region.outie(cages, grid.board, cells, target);
      if (deduction == null) continue;

      final (r, c) = deduction.cell;

      // isEmpty guard. Innie always returns an empty cell, so this bites only
      // for an outie whose spilled cell is already placed — placing again
      // would be wrong, and re-placing at all breaks the grader's fixpoint.
      if (!grid.board.isEmpty(r, c)) continue;

      // Defensive: for a consistent puzzle the deduced value is always still a
      // candidate. If it is not, the region is inconsistent — skip rather than
      // place an illegal value.
      if (!grid.candidates(r, c).contains(deduction.value)) continue;

      grid.place(r, c, deduction.value);
      return true;
    }

    return false;
  }
}
