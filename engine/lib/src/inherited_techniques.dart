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
import 'unit.dart';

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

/// Rung 4a — two cells of a unit locked to the same two digits consume both,
/// so no other cell of that unit can hold either.
///
/// ✅ VALID ON CAGES, and deliberately unfiltered. The justification is
/// "these two cells consume a and b between them", which needs only NO-REPEAT.
/// Cages have no-repeat, so [Unit.holdsEveryDigit] is irrelevant here and this
/// technique sweeps every unit including cages. Filtering would break the
/// cage-as-fourth-unit surface — see the KEYSTONE group in
/// `inherited_techniques_test.dart`, where the locked pair shares ONLY a cage
/// and nothing else can explain the elimination.
///
/// Contrast [HiddenPair], which is pigeonhole and must filter.
class NakedPair implements Technique {
  const NakedPair();

  @override
  String get name => 'naked pair';

  @override
  bool apply(CandidateGrid grid) {
    // NO completeness filter — see the class doc. Cages are swept.
    for (final unit in grid.puzzle.allUnits) {
      if (_applyToUnit(grid, unit)) return true;
    }
    return false;
  }

  bool _applyToUnit(CandidateGrid grid, Unit unit) {
    // A placed cell holds exactly one candidate, so it can never enter this
    // list — the two-candidate test already excludes it.
    final pairCells = [
      for (final (r, c) in unit.cells)
        if (grid.candidateCount(r, c) == 2) (r, c),
    ];

    for (int i = 0; i < pairCells.length; i++) {
      for (int j = i + 1; j < pairCells.length; j++) {
        final first = pairCells[i];
        final second = pairCells[j];

        // Both sets have size 2, so containsAll implies equality.
        if (!grid
            .candidates(first.$1, first.$2)
            .containsAll(grid.candidates(second.$1, second.$2))) {
          continue;
        }

        // Snapshot before mutating: candidates() is a live view.
        final locked = {...grid.candidates(first.$1, first.$2)};

        var changed = false;
        for (final (r, c) in unit.cells) {
          if ((r, c) == first || (r, c) == second) continue;

          // Redundant in a consistent grid — a placed cell holding one of the
          // locked digits would already have cleared it from the pair. Kept so
          // "placed implies singleton" holds unconditionally rather than by
          // an argument a future caller could invalidate.
          if (!grid.board.isEmpty(r, c)) continue;

          for (final digit in locked) {
            if (grid.eliminate(r, c, digit)) changed = true;
          }
        }
        if (changed) return true;
      }
    }
    return false;
  }
}

/// Rung 4b — two digits confined to the same two cells of a unit own those
/// cells, so every other candidate can be stripped from them.
///
/// ⚠️ PIGEONHOLE, SO COMPLETE UNITS ONLY — exactly as [HiddenSingle]. The
/// reasoning assumes both digits MUST appear in the unit, which is false for a
/// cage: a 3-cell cage summing to 6 holds {1,2,3}, so digits 7 and 8 cornered
/// in two of its cells prove nothing, and stripping those cells to {7,8}
/// writes digits the cage arithmetically forbids.
///
/// The filter below is the guard. Behavioural check:
/// `HiddenPair must NOT fire on a partial cage` in the test file.
class HiddenPair implements Technique {
  const HiddenPair();

  @override
  String get name => 'hidden pair';

  @override
  bool apply(CandidateGrid grid) {
    final size = grid.config.size;
    for (final unit in grid.puzzle.allUnits) {
      // ── COMPLETENESS FILTER ────────────────────────────────────────────
      // Skips cages. Removing this line strips cells down to digits the cage
      // cannot contain.
      if (!unit.holdsEveryDigit(size)) continue;

      if (_applyToUnit(grid, unit)) return true;
    }
    return false;
  }

  bool _applyToUnit(CandidateGrid grid, Unit unit) {
    final digits = grid.config.digits;

    // Digits appearing in exactly two cells of the unit. Holder lists are all
    // built in unit.cells order, so two digits share a cell-pair iff their
    // lists match element-wise.
    final cornered = <int, List<(int, int)>>{};
    for (final digit in digits) {
      final holders = [
        for (final (r, c) in unit.cells)
          if (grid.candidates(r, c).contains(digit)) (r, c),
      ];
      if (holders.length == 2) cornered[digit] = holders;
    }

    final keys = cornered.keys.toList();
    for (int i = 0; i < keys.length; i++) {
      for (int j = i + 1; j < keys.length; j++) {
        final first = keys[i];
        final second = keys[j];
        final a = cornered[first]!;
        final b = cornered[second]!;
        if (a[0] != b[0] || a[1] != b[1]) continue;

        var changed = false;
        for (final (r, c) in a) {
          if (!grid.board.isEmpty(r, c)) continue;
          for (final digit in digits) {
            if (digit == first || digit == second) continue;
            if (grid.eliminate(r, c, digit)) changed = true;
          }
        }
        if (changed) return true;
      }
    }
    return false;
  }
}

/// Rung 4c — if every candidate for a digit inside one box lies on a single
/// row (or column), the digit must fall on that segment, so it can be cleared
/// from the rest of that row (or column) OUTSIDE the box.
///
/// ⚠️ GEOMETRY, NOT THE FLAT UNIT LIST. This technique asks "which cells of
/// THIS box lie in row 3?" — a question a flat `List<(int,int)>` cannot answer
/// meaningfully, since the answer must then be related back to a line that
/// extends beyond the box. It therefore reads `GridConfig` directly
/// (`cellsInBox`, `boxIndex`, `boxCount`) and **never touches
/// `puzzle.allUnits`**. Routing it through the unit list does not simplify it;
/// it breaks it.
///
/// Its general form — locked candidates over ANY two intersecting units, which
/// would deliver cage-line interactions — is deferred to step 6. Clearing `v`
/// from `B \ A` requires knowing `v` MUST appear in `A`, and for a cage that is
/// unknowable without combination analysis (rung 1). It is also pigeonhole
/// reasoning, so it inherits the same completeness requirement.
class PointingPair implements Technique {
  const PointingPair();

  @override
  String get name => 'pointing pair';

  @override
  bool apply(CandidateGrid grid) {
    final config = grid.config;

    for (int box = 0; box < config.boxCount; box++) {
      for (final digit in config.digits) {
        // Geometry from config — cellsInBox, never a unit lookup.
        final holders = [
          for (final (r, c) in config.cellsInBox(box))
            if (grid.candidates(r, c).contains(digit)) (r, c),
        ];

        // One holder is a hidden single, a different (cheaper) rung.
        if (holders.length < 2) continue;

        final row = holders.first.$1;
        if (holders.every((cell) => cell.$1 == row)) {
          var changed = false;
          for (int c = 0; c < config.size; c++) {
            if (config.boxIndex(row, c) == box) continue; // inside the box
            if (!grid.board.isEmpty(row, c)) continue;
            if (grid.eliminate(row, c, digit)) changed = true;
          }
          if (changed) return true;
        }

        final col = holders.first.$2;
        if (holders.every((cell) => cell.$2 == col)) {
          var changed = false;
          for (int r = 0; r < config.size; r++) {
            if (config.boxIndex(r, col) == box) continue; // inside the box
            if (!grid.board.isEmpty(r, col)) continue;
            if (grid.eliminate(r, col, digit)) changed = true;
          }
          if (changed) return true;
        }
      }
    }
    return false;
  }
}
