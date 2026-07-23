import 'dart:math';

import 'board.dart';
import 'cage_partitioner.dart';
import 'cage_size_profile.dart';
import 'grader.dart';
import 'grid_config.dart';
import 'killer_puzzle.dart';
import 'killer_solver.dart';
import 'solved_grid_builder.dart';
import 'tier_table.dart';

/// Why an attempt was thrown away, and how much work it cost.
///
/// Rides in [GenerationFailure] so a failed request says WHICH knob to turn:
/// a run drowning in `wrongTier` is a cage-size-profile problem, one drowning
/// in `notUnique` is a partitioning problem, one drowning in `stalled` is a
/// puzzle-too-hard-for-the-ladder problem, and one drowning in `abandoned` is
/// a per-call solver-cost problem (Commit S-c2).
class GenerationStats {
  int attempts = 0;
  int solvedGridsUsed = 0;
  int partitionRejected = 0;
  int notUnique = 0;

  /// The uniqueness search ran out of its node budget, so NOTHING was proven
  /// about the partition and it was rejected. Distinct from [notUnique],
  /// which is a decided verdict: this one is an undecided one.
  int abandoned = 0;

  int stalled = 0;
  int contradiction = 0;

  /// Graded fine, but to the wrong tier — keyed by the tier it ACTUALLY
  /// graded to. The requested tier can never appear here.
  final Map<Difficulty, int> wrongTier = {};

  /// Passive diagnostics: where the wall-clock went. Recorded so a failure
  /// can say "29 of 30 seconds were inside countSolutions". These are
  /// DIAGNOSTIC FIELDS, not a benchmark — Commit S-b did the measuring and
  /// Commit S-c2 does the fixing.
  Duration uniquenessTime = Duration.zero;
  Duration gradingTime = Duration.zero;

  /// ⚠️ A MAX, not a cumulative — deliberately kept apart from
  /// [uniquenessTime] in [toString] so neither is ever read as a proxy for
  /// the other. [uniquenessTime] cannot distinguish a hundred fast
  /// `countSolutions` calls from one catastrophic one; this can, and the
  /// catastrophic one is what justifies (and calibrates) the node budget.
  ///
  /// Added in Commit S-c1a, discharging the field
  /// `killer_generator_test.dart`'s S-b perf-smoke header names as owed to a
  /// lib commit.
  int maxUniquenessNodes = 0;

  @override
  String toString() => 'GenerationStats(attempts: $attempts, '
      'solvedGrids: $solvedGridsUsed, partitionRejected: $partitionRejected, '
      'notUnique: $notUnique, abandoned: $abandoned, stalled: $stalled, '
      'contradiction: $contradiction, wrongTier: $wrongTier, '
      'uniqueness: ${uniquenessTime.inMilliseconds}ms, '
      'grading: ${gradingTime.inMilliseconds}ms, '
      'maxUniquenessNodes: $maxUniquenessNodes)';
}

/// Bounds on a single [KillerGenerator.generate] request.
///
/// ⚠️ [maxDuration] bounds the LOOP, not a single solver call — see
/// [KillerGenerator]'s "guarantee boundary" note.
class GenerationLimits {
  const GenerationLimits({
    this.maxPartitionAttempts = 200,
    this.maxSolvedGrids = 5,
    this.maxDuration = const Duration(seconds: 30),
  });

  /// Re-partition attempts allowed per solved grid.
  final int maxPartitionAttempts;

  /// How many solved grids to draw before giving up. A fresh grid is drawn
  /// when a grid's partition budget is exhausted, because some solved grids
  /// are structurally awkward for a given tier and retrying only the
  /// partition would spend the whole budget on one bad grid.
  final int maxSolvedGrids;

  /// Wall-clock ceiling on the LOOP. First cut; Commit S's numbers may move
  /// it.
  final Duration maxDuration;
}

/// A puzzle that passed every gate: unique, graded, and of the tier asked for.
class GeneratedPuzzle {
  GeneratedPuzzle({
    required this.puzzle,
    required this.seed,
    required this.difficulty,
    required this.hardestRung,
    required this.stats,
  });

  /// Cages + empty board + the solution. Serializes as one unit.
  final KillerPuzzle puzzle;

  /// The seed this puzzle came from — ALWAYS populated, including when the
  /// caller passed none (one is drawn and recorded). Re-running with it
  /// reproduces this puzzle exactly, which is what makes a bug reported from
  /// a player's save reproducible (invariant #6).
  final int seed;

  /// The tier, which is EXACTLY what was requested. There is no path that
  /// returns any other tier.
  final Difficulty difficulty;

  /// The hardest rung the solve required — the raw difficulty signal behind
  /// [difficulty].
  final int hardestRung;

  final GenerationStats stats;

  /// The solved grid the cage sums were computed from. Non-null by
  /// construction: the generator always attaches it.
  Board get solution => puzzle.solution!;

  @override
  String toString() => 'GeneratedPuzzle($difficulty, rung $hardestRung, '
      'seed $seed, ${puzzle.cages.length} cages)';
}

/// The requested tier cannot be produced by the ladder that exists — a
/// STRUCTURAL impossibility, detected before any work is done.
///
/// Distinct from [GenerationFailure] on purpose: that one means "the budget
/// ran out", which a caller might retry with a bigger budget or a new seed.
/// This one means "no budget would ever help", and retrying is pointless.
class UnsatisfiableDifficulty implements Exception {
  UnsatisfiableDifficulty({
    required this.config,
    required this.difficulty,
    required this.requiredRungs,
    required this.implementedRungs,
  });

  final GridConfig config;
  final Difficulty difficulty;

  /// The rungs that would grade to [difficulty] at this grid size.
  final Set<int> requiredRungs;

  /// The rungs the grader can actually report.
  final Set<int> implementedRungs;

  @override
  String toString() =>
      'UnsatisfiableDifficulty: $difficulty on ${config.size}x${config.size} '
      'needs one of $requiredRungs, but the grader implements '
      '$implementedRungs. '
      '(9x9 Expert needs rung 6, which is not built; 6x6 clamps to Hard, so '
      'it has no Expert rungs at all.)';
}

/// The budget ran out before a puzzle of the requested tier was found.
///
/// Carries the full [stats] histogram, which says which knob to turn, and the
/// [seed], so the exact failing run can be replayed.
class GenerationFailure implements Exception {
  GenerationFailure({
    required this.config,
    required this.difficulty,
    required this.seed,
    required this.stats,
    required this.reason,
  });

  final GridConfig config;
  final Difficulty difficulty;
  final int seed;
  final GenerationStats stats;

  /// Which bound tripped: the clock or the attempt budget.
  final String reason;

  @override
  String toString() =>
      'GenerationFailure ($reason): $difficulty on ${config.size}x'
      '${config.size}, seed $seed. $stats';
}

/// Generates Killer puzzles: solved grid → cage partition → **uniqueness** →
/// grading → tier match.
///
/// This is the keystone of the engine. Everything before it produced parts;
/// this is the pipeline.
///
/// ## ⚠️ A green R2 suite is itself the proof the gate is cage-aware
///
/// CLAUDE.md invariant #1 warns that a classic (cage-blind) uniqueness
/// checker "looks done and ships false results". In THIS loop it cannot,
/// and the reason is worth stating precisely, because it inverts the usual
/// danger:
///
/// Every generated puzzle has an EMPTY board — Killer has no givens. A
/// classic counter handed a givens-free grid finds a second solution almost
/// immediately, so every attempt would come back [MultipleSolutions], every
/// attempt would be rejected, and this method would throw
/// [GenerationFailure] for every seed and every tier. A classic gate here
/// does not produce subtly wrong puzzles — it produces NO puzzles. The trap
/// is a loud can't-generate failure rather than a silent falsehood.
///
/// That is belt-and-suspenders alongside the verify-by-absence greps, not a
/// replacement for them. This file is the FIRST in the repo to import both
/// the classic [SolvedGridBuilder] and the Killer-aware [KillerSolver], which
/// is exactly why it is the highest-review point in the engine. The seam:
/// the classic builder is called ONCE per solved grid, at the top of the
/// outer loop, BEFORE any cage exists — it takes a [GridConfig] and a
/// [Random] and cannot be handed a cage. Uniqueness is decided only by
/// [KillerSolver.countSolutions], which takes a [KillerPuzzle] and therefore
/// sees the cages.
///
/// ## Ordering contract: pre-check → clock → loop body
///
/// The unsatisfiable-tier pre-check sits ABOVE the clock. A structurally
/// impossible request must report WHY it is impossible, not "you ran out of
/// time" — so even with a zero budget, Expert throws
/// [UnsatisfiableDifficulty] rather than [GenerationFailure]. Inside the
/// loop, the clock is checked at the top of each attempt.
///
/// ## Uniqueness BEFORE grading — a CORRECTNESS ordering, not a tuning knob
///
/// [Grader]'s verdict is only DEFINED on inputs pure deduction can complete.
/// On a non-unique puzzle no sound technique can ever place a digit that
/// differs between two valid solutions, so grading returns `Stalled`
/// regardless of what the cages say. Running uniqueness first is the only
/// order in which the grader's output means anything; reversed, a
/// not-unique puzzle would be miscounted as "stalled" and the histogram
/// would lie about which knob to turn. **Do not reorder these two gates.**
///
/// ## ⚠️ Guarantee boundary — what maxDuration does and does not promise
///
/// [GenerationLimits.maxDuration] bounds the LOOP: it guarantees the
/// generator cannot spin unboundedly. It does **NOT** guarantee that
/// [generate] returns within that duration, and it is not a wall-clock
/// ceiling.
///
/// **This note used to say the per-call bound was unknown, and that the fix
/// would be a node budget inside [KillerSolver]. Commit S-b measured it —
/// 4–22 s for a single givens-free 9x9 call — and Commit S-c1a built that
/// budget.** [SolverBudget] is now the per-call bound, so the worst-case
/// overshoot past `maxDuration` is one BUDGETED `countSolutions` call rather
/// than one unbounded one. The two bounds remain deliberately separate and
/// answer different questions: `maxDuration` bounds how long the LOOP may
/// spin, [SolverBudget] bounds how long ONE search may run. Neither
/// substitutes for the other, and `maxDuration` was not touched by S-c1a.
///
/// The budget is a SAFETY NET, not a speed fix: it converts an unbounded
/// call into a bounded rejection, which is why [GenerationStats.abandoned]
/// exists. Making 9x9 generation actually affordable is Commit S-c2.
///
/// ## Deliberate limitation: accept-wrong-tier waste
///
/// A puzzle that grades to a tier other than the one requested is REJECTED
/// and re-partitioned — including a perfectly good Hard puzzle produced
/// while Medium was asked for. That is thrown-away work, and it is the right
/// trade for a single-request API where the caller asked for one specific
/// tier. A pool builder (step 8) may well want a different mode —
/// "generate anything, file it under whatever tier it grades to" — which
/// would recover that waste. **Recorded as a decision so step 8 inherits it
/// rather than rediscovering it as a bug.**
class KillerGenerator {
  KillerGenerator({
    Grader? grader,
    this.partitioner = const CagePartitioner(),
    this.tierTable = const TierTable(),
    this.solver = const KillerSolver(),
  }) : grader = grader ?? Grader();

  final Grader grader;
  final CagePartitioner partitioner;
  final TierTable tierTable;
  final KillerSolver solver;

  /// The classic solved-grid builder is deliberately NOT an injectable
  /// constructor parameter: it is not exported from `engine.dart`, and taking
  /// it as a public parameter would leak the cage-blind builder into the
  /// engine's public API. Containment seam 3 stays intact.
  static const SolvedGridBuilder _builder = SolvedGridBuilder();

  /// Generates one puzzle of exactly [difficulty], or throws.
  ///
  /// Never downgrades: if the requested tier cannot be produced, this throws
  /// [UnsatisfiableDifficulty] (structurally impossible) or
  /// [GenerationFailure] (budget exhausted). It never returns a puzzle of a
  /// different tier.
  GeneratedPuzzle generate({
    required GridConfig config,
    required Difficulty difficulty,
    int? seed,
    GenerationLimits limits = const GenerationLimits(),
  }) {
    // ── 1. PRE-CHECK, above the clock and before any work ────────────────
    // Derived from R1's two queries, so no tier is special-cased: 9x9 Expert
    // has required rung {6} which the ladder lacks, and 6x6 Expert has NO
    // required rungs because everything clamps to Hard. When rung 6 is built,
    // the intersection stops being empty on its own and nothing here changes.
    final required = tierTable.rungsFor(difficulty, config);
    final implemented = grader.implementedRungs;
    if (required.intersection(implemented).isEmpty) {
      throw UnsatisfiableDifficulty(
        config: config,
        difficulty: difficulty,
        requiredRungs: required,
        implementedRungs: implemented,
      );
    }

    // Drawn when absent so EVERY puzzle is reproducible, not just explicitly
    // seeded ones. Recorded on the result and on any failure.
    final usedSeed = seed ?? Random().nextInt(1 << 32);
    final rng = Random(usedSeed);
    final profile = CageSizeProfile.forDifficulty(difficulty, config);
    final stats = GenerationStats();
    final watch = Stopwatch()..start();

    Never fail(String reason) => throw GenerationFailure(
          config: config,
          difficulty: difficulty,
          seed: usedSeed,
          stats: stats,
          reason: reason,
        );

    // ── 2. THE LOOP ──────────────────────────────────────────────────────
    for (int grid = 0; grid < limits.maxSolvedGrids; grid++) {
      // ONE rng, threaded. build() CONSUMES the stream rather than re-seeding
      // it, so each redraw yields a different grid while the whole sequence
      // stays a pure function of the seed.
      final solution = _builder.build(config, rng);
      stats.solvedGridsUsed++;

      for (int attempt = 0; attempt < limits.maxPartitionAttempts; attempt++) {
        if (watch.elapsed >= limits.maxDuration) fail('timeout');
        stats.attempts++;

        // partition() also CONSUMES the shared stream, so attempt N is
        // reproducible: the whole attempt sequence follows from the seed.
        final cages = partitioner.partition(config, solution, profile, rng);
        if (cages == null) {
          stats.partitionRejected++;
          continue; // cheapest rejection: no solver work spent
        }

        final puzzle = KillerPuzzle(
          config: config,
          cages: cages,
          board: Board.empty(config),
          solution: solution,
        );

        // ── GATE 1: UNIQUENESS. Killer-aware, and FIRST — see the
        //    correctness ordering above.
        final beforeUnique = watch.elapsed;
        final verdict = solver.countSolutions(puzzle);
        stats.uniquenessTime += watch.elapsed - beforeUnique;
        if (verdict.nodesVisited > stats.maxUniquenessNodes) {
          stats.maxUniquenessNodes = verdict.nodesVisited;
        }

        // EXHAUSTIVE — and note the absence of a `default:` / `_` arm. That
        // absence is the point: [SolutionCount] is sealed, so the compiler
        // FORCES the SearchAbandoned case to be handled here. The integer
        // this replaced could not do that, and `count != 1` would have
        // silently swept an undecided search in with the decided ones.
        //
        // ⚠️ There is NO path from any arm but UniqueSolution to the
        // GeneratedPuzzle construction below — it is the single construction
        // site in this library, and it sits inside `case Solved(...)` inside
        // this `case UniqueSolution()`. An unproven puzzle cannot reach a
        // caller as unique.
        switch (verdict) {
          case SearchAbandoned():
            // The budget ran out, so NOTHING was proven about this partition
            // — not that it is unique, not that it is not. Rejected, exactly
            // like any other unusable attempt, and counted in its own bucket
            // so a failure says the per-call cost is the knob.
            stats.abandoned++;
            continue;
          case MultipleSolutions() || NoSolution():
            // Both are decided verdicts that disqualify the partition. They
            // share a bucket deliberately: splitting them would change the
            // histogram semantics Commit S-b's finding is written against.
            // (NoSolution is in fact impossible here — the solved grid the
            // cage sums came from IS a solution — which makes it an engine
            // bug of the same class as the cross-solver disagreement below.
            // Discharging that is a later commit's job, tracked in
            // CLAUDE.md; folding it in here changes no behaviour.)
            stats.notUnique++;
            continue;
          case UniqueSolution():
            break; // the only verdict that reaches GATE 2
        }

        // ── GATE 2: GRADING. Only reached for a puzzle with exactly one
        //    solution, which is the only input whose grade is defined.
        final beforeGrade = watch.elapsed;
        final graded = grader.grade(puzzle);
        stats.gradingTime += watch.elapsed - beforeGrade;

        switch (graded) {
          case Stalled():
            stats.stalled++; // needs guessing — never servable
            continue;
          case Contradiction():
            stats.contradiction++;
            continue;
          case Solved(:final hardestRung, :final board):
            // CROSS-SOLVER AGREEMENT. The two Killer-aware solvers do not
            // share a core, so this is where their verdicts are checked
            // against each other: the grader's completed board must be the
            // solved grid the cage sums were computed from. A mismatch is an
            // ENGINE BUG, not a bad puzzle, so it throws rather than
            // rejecting the attempt. StateError, not assert — asserts are
            // stripped in release AOT, and this must hold in production.
            if (!_sameBoard(board, solution)) {
              throw StateError(
                'Cross-solver disagreement: the grader solved a puzzle whose '
                'uniqueness was proven against a different grid. seed '
                '$usedSeed, ${config.size}x${config.size}, $difficulty.',
              );
            }

            final tier = tierTable.tierFor(hardestRung, config);
            if (tier != difficulty) {
              // NEVER DOWNGRADE (and never silently upgrade): a puzzle of the
              // wrong tier is counted and discarded, never returned.
              stats.wrongTier[tier] = (stats.wrongTier[tier] ?? 0) + 1;
              continue;
            }

            return GeneratedPuzzle(
              puzzle: puzzle,
              seed: usedSeed,
              difficulty: tier,
              hardestRung: hardestRung,
              stats: stats,
            );
        }
      }
    }

    fail('exhausted');
  }

  bool _sameBoard(Board a, Board b) {
    final x = a.toCellList();
    final y = b.toCellList();
    if (x.length != y.length) return false;
    for (int i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }
}
