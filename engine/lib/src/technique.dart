import 'candidate_grid.dart';

/// A single deductive step the grading solver can apply.
///
/// Techniques are PURE LOGIC — they deduce, never guess. No branching, no
/// trial-and-error, no recursion into hypothetical boards (SOLVER_DESIGN.md
/// §4.2). Guessing belongs to the uniqueness search (`KillerSolver`), which is
/// a different job with a different correctness standard.
///
/// ## Contract
///
/// [apply] performs AT MOST ONE productive deduction and returns whether it
/// changed anything. Returning false must mean the grid is byte-identical —
/// the grader relies on that to detect a fixpoint and stop.
///
/// Applying one step per call (rather than looping internally) is what lets
/// the grader re-try cheaper techniques after every success, so a puzzle is
/// graded by the hardest technique it genuinely REQUIRES rather than the
/// hardest one that happened to fire.
///
/// ## What a technique does not know
///
/// A technique knows its own [name] and nothing else about the ladder. It
/// carries no rung index and no tier: ordering is a property of the ladder,
/// and rung→tier is a tunable table. Both live with the grader (step 6), so
/// recalibrating difficulty never means touching these classes.
///
/// ## Mutation
///
/// All changes go through [CandidateGrid.eliminate] and [CandidateGrid.place].
/// Techniques never touch candidate sets directly, which keeps the single
/// choke point intact — and means the combination engine's hook (step 6) will
/// observe technique-driven eliminations without any of these classes
/// changing.
///
/// ## Two axes govern which units a technique may sweep
///
/// See `unit.dart`: geometry (can it be expressed on a flat cell set?) and
/// completeness ([Unit.holdsEveryDigit] — does its justification assume the
/// unit holds every digit?). Cages are flat-set-expressible but NOT complete.
abstract class Technique {
  /// Human-readable identity, used in grading output and test failures.
  String get name;

  /// Applies at most one deduction. Returns true iff something changed.
  bool apply(CandidateGrid grid);
}
