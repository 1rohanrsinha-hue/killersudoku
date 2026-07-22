import 'dart:math';

import 'board.dart';
import 'grid_config.dart';

/// Builds a full, valid, CLASSIC solved grid — step 1 of the Killer
/// generation pipeline (TRANSFER_MANIFEST.md, `generator.dart`: "copies
/// clean").
///
/// A solved grid is just a filled Latin-square-plus-boxes; it has no cages
/// and needs no cage awareness. The cages are derived FROM this grid
/// afterwards by the partitioner, which reads each cell's digit to compute
/// cage sums and to enforce no-duplicate-digit-within-a-cage.
///
/// ## ⚠️ This is the engine's only classic (cage-blind) solving code
///
/// CLAUDE.md invariant #1: a classic Sudoku solver produces FALSE results on
/// the Killer uniqueness and grading paths. Through Commit O that was true by
/// deferral — no classic solver existed. This file ends that, so containment
/// is now ACTIVE and rests on four seams, strongest first:
///
/// 1. **The signature cannot express misuse.** [build] takes a [GridConfig]
///    and a [Random]. It accepts no `KillerPuzzle`, no `Cage`, no cage list —
///    it is structurally incapable of being handed a cage, so it cannot be
///    silently substituted for `KillerSolver` on a Killer path. This seam is
///    compiler-enforced and is the primary guarantee.
/// 2. **No classic solution COUNTER was ported.** Generation needs only this
///    random fill, so Splendid's classic `countSolutions` was deliberately
///    left behind. `grep -rn "countSolutions" engine/lib` reaches only
///    `killer_solver.dart` and the generator's one call site — there is no
///    classic counter in this repo to call by accident.
/// 3. **Not exported from `engine.dart`.** Only the generator imports it, and
///    only by naming `src/` explicitly. App code cannot reach it at all.
/// 4. **Classic primitives stay confined.** `Board.peersOf` /
///    `Board.isValidPlacement` (row/column/box only) appear in `board.dart`
///    and this file and nowhere else; every Killer path uses
///    `KillerPuzzle.unitPeersOf`, which spans the cage as a fourth unit. The
///    deliberately distinct naming is what makes that grep decisive.
///
/// ## Provenance
///
/// Copy-adapted from Splendid's `generator.dart` (`_solveRandom` + `_mrv`):
/// shuffled digit order over a most-constrained-variable search. The
/// hole-digging half of that file is NOT ported — Killer has no holes to dig
/// (TRANSFER_MANIFEST.md), and cage partitioning replaces it entirely.
class SolvedGridBuilder {
  const SolvedGridBuilder();

  /// Builds a solved grid for [config], drawing every random choice from
  /// [rng].
  ///
  /// [rng] is CONSUMED, not re-seeded: calling this twice with the same
  /// `Random` object yields two different grids, while two `Random`s built
  /// from the same seed yield the same one. The generator depends on both
  /// halves — it threads a single seeded `Random` through solved-grid
  /// construction and every cage-partition attempt so that attempt N is
  /// reproducible (CLAUDE.md invariant #6).
  ///
  /// Throws [StateError] if no grid could be built. Unreachable for a valid
  /// [GridConfig] — an empty grid always admits a solution — but reported
  /// rather than returning a half-filled board.
  Board build(GridConfig config, Random rng) {
    final board = Board.empty(config);
    if (!_fill(board, rng)) {
      throw StateError('No solved grid exists for $config');
    }
    return board;
  }

  /// Backtracking fill: take the most constrained empty cell, try digits in
  /// shuffled order, recurse, undo.
  ///
  /// The shuffle is the ONLY source of randomness, and it happens at every
  /// node rather than once at the root — otherwise the reachable grid space
  /// would collapse to a handful of shapes and the generator's re-draw of a
  /// fresh solved grid would buy it nothing.
  bool _fill(Board board, Random rng) {
    final cell = _mostConstrained(board);
    // No empty cell remains. Every digit on the board was written through
    // isValidPlacement, so completeness IS validity here — unlike Splendid,
    // which re-ran a full isSolved sweep at this base case.
    if (cell == null) return board.isComplete;

    final (row, col) = cell;
    final digits = List.of(board.config.digits)..shuffle(rng);
    for (final v in digits) {
      if (board.isValidPlacement(row, col, v)) {
        board.setValue(row, col, v);
        if (_fill(board, rng)) return true;
        board.setValue(row, col, 0); // ← UNDO on backtrack
      }
    }
    return false;
  }

  /// The empty cell with the fewest legal digits (MRV).
  ///
  /// "Legal" here is CLASSIC-legal — row, column and box only. That is
  /// correct and complete for this file's job: a solved grid predates any
  /// cage. Every other search in this engine must be Killer-legal instead.
  ///
  /// Breaks early at a count of 1 or 0: 1 is forced (nothing beats it), 0 is
  /// a dead end the caller's digit loop discovers immediately.
  (int, int)? _mostConstrained(Board board) {
    final size = board.config.size;
    (int, int)? best;
    var bestCount = size + 1;

    outer:
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (!board.isEmpty(r, c)) continue;

        var count = 0;
        for (final v in board.config.digits) {
          if (board.isValidPlacement(r, c, v)) count++;
        }

        if (count < bestCount) {
          bestCount = count;
          best = (r, c);
          if (bestCount <= 1) break outer;
        }
      }
    }
    return best;
  }
}
