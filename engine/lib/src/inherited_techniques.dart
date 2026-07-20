/// The classic Sudoku techniques, copy-adapted from Splendid and rewired onto
/// the unit abstraction.
///
/// Splendid hand-rolled three inline sweeps per technique ("for rows... for
/// cols... for boxes..."). These iterate `puzzle.allUnits` instead, so the cage
/// becomes a fourth unit surface via one list entry rather than five separate
/// edits — WHERE THAT IS VALID. It is not always valid: see
/// [Unit.holdsEveryDigit] and the filter in [HiddenSingle].
///
/// These are the inherited rungs (SOLVER_DESIGN.md §2 rungs 2 and 4). The
/// Killer-native rungs — cage combination math, the Rule of 45 — are written
/// fresh in a later step, as is the ladder that orders any of this.
///
/// ⚠️ On a real Killer puzzle these deduce NOTHING on their own. A generated
/// puzzle has no givens, so every cell starts with every digit and no
/// technique here can fire until the combination engine (rung 1) seeds the
/// first eliminations. That is expected, and it is why the tests use contrived
/// boards with placed values.
library;

import 'candidate_grid.dart';
import 'technique.dart';

/// Rung 2a — a cell with exactly one remaining candidate must hold it.
///
/// Cell-local: it asks nothing about units, so no unit iteration and no
/// completeness question arise. Killer-awareness comes from propagation —
/// [CandidateGrid.place] eliminates through `unitPeersOf`, cages included.
class NakedSingle implements Technique {
  const NakedSingle();

  @override
  String get name => 'naked single';

  @override
  bool apply(CandidateGrid grid) {
    final size = grid.config.size;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        // ── isEmpty GUARD ──────────────────────────────────────────────────
        // CandidateGrid seeds a PLACED cell as the singleton {value} (Commit
        // F, deliberately unlike Splendid's empty set). So every placed cell
        // has exactly one candidate and would look like a naked single.
        // Without this guard the technique re-places filled cells forever and
        // the grader's fixpoint loop never terminates.
        if (!grid.board.isEmpty(r, c)) continue;

        final candidates = grid.candidates(r, c);
        if (candidates.length == 1) {
          final digit = candidates.first;
          grid.place(r, c, digit);
          return true;
        }
      }
    }
    return false;
  }
}

/// Rung 2b — if a digit can go in only one cell of a unit, it goes there.
///
/// ⚠️ PIGEONHOLE, SO COMPLETE UNITS ONLY. The reasoning is "v must be
/// somewhere in this unit". That holds for a row, column or box, which contain
/// every digit exactly once. It is FALSE for a cage: a 3-cell cage holds three
/// of the nine digits, so v may not belong to it at all, and concluding
/// otherwise writes a digit the puzzle forbids.
///
/// The filter below is the guard. See [Unit.holdsEveryDigit] for the worked
/// counterexample, and `inherited_techniques_test.dart`'s
/// `HiddenSingle must NOT fire on a partial cage` group for the behavioural
/// check — a version of this method without the filter passes every other test
/// in that file and fails only there.
class HiddenSingle implements Technique {
  const HiddenSingle();

  @override
  String get name => 'hidden single';

  @override
  bool apply(CandidateGrid grid) {
    final size = grid.config.size;

    for (final unit in grid.puzzle.allUnits) {
      // ── COMPLETENESS FILTER ────────────────────────────────────────────
      // Skips cages (and anything else not spanning the full digit range).
      // Removing this line is the false-placement bug.
      if (!unit.holdsEveryDigit(size)) continue;

      for (final digit in grid.config.digits) {
        (int, int)? onlyHolder;
        var holders = 0;

        for (final (r, c) in unit.cells) {
          if (!grid.candidates(r, c).contains(digit)) continue;
          holders++;
          if (holders > 1) break;
          onlyHolder = (r, c);
        }

        if (holders != 1) continue;

        final (r, c) = onlyHolder!;

        // ── isEmpty GUARD ────────────────────────────────────────────────
        // Same non-termination trap as NakedSingle, reached differently: a
        // placed digit is eliminated from every unit peer, so within its unit
        // it is a candidate in exactly one cell — the placed one. Re-placing
        // it would report progress forever.
        if (!grid.board.isEmpty(r, c)) continue;

        grid.place(r, c, digit);
        return true;
      }
    }
    return false;
  }
}
