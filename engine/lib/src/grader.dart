import 'board.dart';
import 'candidate_grid.dart';
import 'inherited_techniques.dart';
import 'killer_puzzle.dart';
import 'killer_techniques.dart';
import 'technique.dart';

/// The outcome of grading a puzzle by simulating a human solver.
///
/// The generator consumes this: [Solved] is servable (its [Solved.hardestRung]
/// feeds the tier table), while [Stalled] and [Contradiction] are rejected.
sealed class GradeResult {
  const GradeResult();
}

/// The puzzle was solved by pure deduction. [hardestRung] is the hardest rung
/// the solve REQUIRED — the difficulty signal. [board] is the completed
/// solution.
final class Solved extends GradeResult {
  final int hardestRung;
  final Board board;
  Solved(this.hardestRung, this.board);
}

/// No rung could make progress and the puzzle is unsolved — it needs guessing
/// (SOLVER_DESIGN.md §4.2). The generator must reject this: a human-solvable
/// Killer puzzle completes by deduction alone.
final class Stalled extends GradeResult {
  const Stalled();
}

/// A cell was left with no possible digit — the puzzle is inconsistent. Should
/// not arise for a puzzle that passed the uniqueness gate, but the grader
/// reports it rather than lying.
final class Contradiction extends GradeResult {
  const Contradiction();
}

/// Grades a puzzle by running the technique ladder to a fixpoint, tracking the
/// hardest rung fired (SOLVER_DESIGN.md §4.2, grading mode: pure logic, no
/// branching).
///
/// This is one of the engine's two Killer-aware solvers. `KillerSolver`
/// (uniqueness) branches and counts on a `Board`; this one never branches,
/// running deductive techniques on a `CandidateGrid` and reporting the hardest
/// one needed. They do not share a core — a deliberate step-4 choice, since
/// branch-and-count wants mutate-in-place undo and grading wants the candidate
/// model — but both apply the same cage constraints, so their verdicts agree.
class Grader {
  /// The standard ladder, rungs 1–5, cheapest first. Rung 6 (chains, advanced)
  /// is deferred, so a puzzle needing it Stalls — which is why 9×9 Expert
  /// cannot yet be generated (an Amit-tracked launch-scope item). Exposed so
  /// the generator can build a standard grader and tests can ablate by rung.
  static final List<(int, Technique)> defaultLadder = [
    (1, const CageMaskElimination()),
    (2, const NakedSingle()),
    (2, const HiddenSingle()),
    (3, const RuleOf45SingleRegion()),
    (4, const NakedPair()),
    (4, const HiddenPair()),
    (4, const PointingPair()),
    (5, const RuleOf45MultiRegion()),
  ];

  /// The (rung, technique) list this grader runs, cheapest first. Defaults to
  /// [defaultLadder]; a custom ladder drives tests (stub techniques, or a
  /// rung-limited slice to prove a hard rung is required).
  final List<(int, Technique)> ladder;

  Grader({List<(int, Technique)>? ladder})
      : ladder = ladder ?? defaultLadder;

  /// Every rung this grader can REPORT as the hardest one required.
  ///
  /// Derived from THIS instance's [ladder], never a hardcoded list, so an
  /// ablated or extended ladder answers truthfully — which is what a test
  /// proving a rung is REQUIRED (rather than merely fired) depends on.
  ///
  /// The generator's unsatisfiable-tier pre-check intersects this with
  /// `TierTable.rungsFor`: empty means the requested tier cannot be produced
  /// by the ladder that exists, and the request must fail fast instead of
  /// looping. With the default ladder this is `{0, 1, 2, 3, 4, 5}` — rung 6
  /// is absent, which is precisely why 9×9 Expert cannot be generated yet.
  ///
  /// **Rung 0 is always present, and it is NOT a ladder entry** — no technique
  /// carries rung 0. It is here because [grade] can genuinely return
  /// `Solved(0, ...)`: an already-complete puzzle satisfies `isSolved` before
  /// any technique is consulted, leaving the running max at 0. This set is
  /// "what can be reported", not "what is implemented as a technique", and
  /// omitting 0 would make it lie about the grader's own output.
  Set<int> get implementedRungs => {0, for (final (rung, _) in ladder) rung};

  /// Grades [puzzle] without mutating it (the work runs on a copy).
  GradeResult grade(KillerPuzzle puzzle) {
    final grid = CandidateGrid(puzzle);
    var hardest = 0;

    while (true) {
      // A technique may have emptied a cell — check before declaring solved.
      if (grid.hasContradiction) return const Contradiction();
      if (grid.isSolved) return Solved(hardest, grid.board);

      // Cheapest-first; on the first success, record the rung and RESTART from
      // the top. Restarting is what makes "hardest fired = hardest required":
      // a harder rung only ever fires when everything cheaper is exhausted.
      var fired = false;
      for (final (rung, technique) in ladder) {
        if (technique.apply(grid)) {
          // RUNNING MAX across the whole fixpoint — not the last-fired rung.
          // Break-and-restart resumes cheap rungs after a hard one fires, so
          // the last technique to run is usually cheap; only the max captures
          // the hardest rung the puzzle actually needed.
          if (rung > hardest) hardest = rung;
          fired = true;
          break;
        }
      }

      // Nothing progressed and we are not solved: the puzzle needs guessing.
      if (!fired) return const Stalled();
    }
  }
}
