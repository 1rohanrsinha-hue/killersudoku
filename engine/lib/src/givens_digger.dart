import 'dart:math';

import 'board.dart';
import 'killer_puzzle.dart';
import 'killer_solver.dart';

/// Bounds on a single [GivensDigger.dig] request.
///
/// ## ⚠️ A COUNT, NEVER A CLOCK — and that is invariant #6, not a preference
///
/// [SolverBudget] measures its ceiling in search NODES rather than wall clock
/// because a clock makes the verdict machine-dependent, and a machine-
/// dependent verdict makes a SEEDED request produce different puzzles on
/// different boxes. A `maxDuration` here would reintroduce exactly that one
/// level up: a dig abandoned on a slow machine would succeed on a fast one, so
/// a seeded sweep row would stop being reproducible and the givens sweep's
/// dig-abandonment tail would be a fact about the hardware rather than about
/// the puzzle population.
///
/// So the retry bound is a PASS COUNT. Total work is already bounded without a
/// clock: at most `maxPasses * totalCells` uniqueness calls, each of them
/// bounded by the solver's own [SolverBudget].
class DigLimits {
  const DigLimits({this.maxPasses = 8});

  /// How many times to re-dig from the fully-revealed grid, each with a fresh
  /// removal ORDER, before giving up on reaching the target.
  ///
  /// ⚠️ **8 IS ARBITRARY, AND SAYING SO IS THE POINT.** Unlike
  /// `SolverBudget.standard` — which is a measured number with its derivation
  /// recorded — nothing has been measured here, because the thing that would
  /// measure it is the givens sweep this class was written to feed. It is a
  /// SAFETY NET that stops an unattended run from re-digging an impossible
  /// target forever; the sweep sets the real value, and the count of digs that
  /// exhaust it is the sweep's own Bar-2 tail. Do not cite it as calibrated.
  final int maxPasses;
}

/// Where a dig's work went.
///
/// ⚠️ **THE TWO EXHAUSTIONS ARE DIFFERENT AND ARE NEVER MERGED.**
/// [removalsAbandoned] is "the solver ran out of nodes on ONE removal
/// question, so nothing was proven and the given was kept"; [DigExhausted] is
/// "the whole dig never reached its target". A fact about the budget and a
/// fact about the puzzle. They imply opposite fixes — raise the node ceiling
/// versus change the target or the partition — so a single blended number
/// cannot be acted on, which is exactly what `docs/givens_sweep.md`'s B2d
/// reporting bar exists to prevent.
class DigStats {
  /// Dig attempts made — fresh removal orders tried from the full grid.
  int passes = 0;

  /// Removals the uniqueness gate allowed.
  int removalsAccepted = 0;

  /// **The gate firing.** The removal was refused because it was PROVEN to
  /// leave more than one solution. A fact about the puzzle.
  int removalsRejected = 0;

  /// The uniqueness call ran out of its node budget, so the removal was
  /// refused as UNPROVEN. A fact about the budget — see the class note.
  int removalsAbandoned = 0;

  /// Every [KillerSolver.countSolutions] call this dig made, including the
  /// one-off precondition check on the fully-revealed board.
  int uniquenessCalls = 0;

  /// ⚠️ A MAX, not a cumulative — the same distinction
  /// `GenerationStats.maxUniquenessNodes` draws, for the same reason: a total
  /// cannot tell a hundred cheap calls from one catastrophic one.
  int maxUniquenessNodes = 0;

  /// DIAGNOSTIC ONLY. Recorded so the sweep can break the dig's cost out from
  /// draw+partition+adjudicate (B2d); never read as a control input, because
  /// nothing in this class may branch on wall clock (see [DigLimits]).
  Duration uniquenessTime = Duration.zero;

  @override
  String toString() => 'DigStats(passes: $passes, '
      'accepted: $removalsAccepted, rejected: $removalsRejected, '
      'abandoned: $removalsAbandoned, calls: $uniquenessCalls, '
      'maxNodes: $maxUniquenessNodes, '
      'uniqueness: ${uniquenessTime.inMilliseconds}ms)';
}

/// The outcome of a dig.
///
/// **SEALED so every caller is compiler-forced to handle [DigExhausted].**
/// A dig that could not reach its target is an ordinary, COUNTED outcome —
/// it is the very quantity the givens sweep's Bar 2 measures — not an
/// exceptional one, so it is a verdict rather than a thrown exception. The
/// same reasoning makes [SolutionCount] sealed: a return shape that lets
/// "nothing was achieved" be mistaken for success is where the bug hides.
sealed class DigOutcome {
  const DigOutcome(this.stats);

  final DigStats stats;
}

/// The dig reached exactly the requested given count, and every removal along
/// the way was proven to preserve uniqueness.
final class DigSucceeded extends DigOutcome {
  const DigSucceeded(this.puzzle, this.givens, super.stats);

  /// Cages + the dug board + the solution. Detached from the digger's working
  /// state, so a later dig cannot mutate it.
  final KillerPuzzle puzzle;

  /// Equal to the requested `targetGivens`, recorded so callers need not
  /// recount the board.
  final int givens;

  @override
  String toString() => 'DigSucceeded($givens givens, $stats)';
}

/// Every pass ended above the requested given count.
final class DigExhausted extends DigOutcome {
  const DigExhausted(this.bestEffort, this.givensRemaining, super.stats);

  /// The fewest-givens board any pass reached.
  ///
  /// ⚠️ **UNIQUE, BUT NOT AT THE REQUESTED N; MUST NOT BE RECORDED AS AN
  /// N-GIVEN KEEPER.** Every removal in it was gated, so it is a perfectly
  /// sound puzzle — which is exactly what makes it a trap. Counting it as a
  /// result for the requested N corrupts the per-tier givens count the sweep
  /// exists to set, because it is a puzzle at a DIFFERENT N wearing the label
  /// of the one that was asked for. Serve it under its own
  /// [givensRemaining] or not at all.
  final KillerPuzzle bestEffort;

  /// The given count of [bestEffort] — strictly greater than the target.
  final int givensRemaining;

  @override
  String toString() =>
      'DigExhausted($givensRemaining givens remaining, $stats)';
}

/// Removes givens from a solved grid down to a target count, never crossing
/// from a uniquely-solvable puzzle to an ambiguous one.
///
/// This is the hole-digging `docs/TRANSFER_MANIFEST.md` deleted from the
/// Splendid port — *"Killer has no givens ... there are no holes to dig"* —
/// returning CAGE-AWARE, because givens turned out to be the difficulty dial
/// the easier tiers need (`docs/givens_sweep.md`). Nothing of Splendid's
/// version was copied; the gate below is Killer's own.
///
/// ## Why dig DOWN rather than place UP
///
/// Removing a given can only ever ADD solutions, never remove one: the
/// solution set under a given-set `B` grows monotonically as `B` shrinks. That
/// makes each removal a single yes/no uniqueness question with a monotone
/// invariant — *never cross from unique to multiple* — whereas placing givens
/// upward from an empty board would have to ask "is it unique YET", a question
/// with no such structure.
///
/// ## ⚠️ One pass is COMPLETE; a retry must RE-SHUFFLE
///
/// The same monotonicity says a re-scan of the same board is provably wasted
/// work. If removing cell X was DECIDED [MultipleSolutions] at some point in a
/// pass, then for every sparser board later in that pass `S(B) ⊆ S(B')`, so X
/// is still non-removable — a second look can only reach the same verdict.
/// What actually changes the outcome is the ORDER, which decides WHICH
/// locally-minimal given set the pass lands in. So a retry re-reveals the whole
/// grid and re-shuffles, and [DigLimits.maxPasses] bounds those retries.
///
/// (The argument covers DECIDED rejections only. A [SearchAbandoned] removal
/// proved nothing, so retrying it later would be legitimate — but strictly
/// worse-valued, since later boards are sparser and cost more to adjudicate.
/// It is left to the next pass, which starts from a full grid.)
///
/// ## Uniqueness is decided by ONE thing
///
/// [KillerSolver.countSolutions] — the Killer-aware branch-and-count, which
/// applies no-repeat across all four unit kinds AND cage sums (CLAUDE.md
/// invariant #1). This file imports no classic path: `SolvedGridBuilder` is
/// not reachable from it, and `Board.peersOf` / `Board.isValidPlacement` are
/// never called. A cage-blind gate here would approve removals that leave a
/// puzzle with several cage-legal completions, which is precisely the false
/// uniqueness the invariant is about.
class GivensDigger {
  const GivensDigger({this.solver = const KillerSolver()});

  /// The uniqueness gate. A CONSTRUCTOR field, as on [KillerSolver] itself, so
  /// a starved solver is a one-line injection for the tests that prove an
  /// unproven verdict never licenses a removal.
  final KillerSolver solver;

  /// Digs [puzzle]'s solved grid down to [targetGivens] givens.
  ///
  /// The board carried by [puzzle] is IGNORED — the dig reveals the solution
  /// itself and removes from there, so the natural input is exactly what the
  /// generator produces (cages + solution, empty board).
  ///
  /// [rng] is consumed, not re-seeded, so a caller threading one `Random`
  /// through several digs gets a different-but-reproducible sequence — the
  /// same discipline `KillerGenerator.generate` uses (invariant #6).
  ///
  /// Throws [ArgumentError] if the puzzle carries no solution, if
  /// [targetGivens] is not a reachable given count, or if [DigLimits.maxPasses]
  /// is below 1. Throws [StateError] if the solution and the cages disagree —
  /// see the precondition below.
  DigOutcome dig({
    required KillerPuzzle puzzle,
    required int targetGivens,
    required Random rng,
    DigLimits limits = const DigLimits(),
  }) {
    final config = puzzle.config;
    final total = config.totalCells;
    final solution = puzzle.solution;

    if (solution == null) {
      throw ArgumentError.value(
        puzzle,
        'puzzle',
        'A dig needs the solved grid the cage sums were computed from; this '
            'puzzle carries no solution',
      );
    }
    if (targetGivens < 0 || targetGivens > total) {
      throw RangeError.range(targetGivens, 0, total, 'targetGivens');
    }
    if (limits.maxPasses < 1) {
      throw ArgumentError.value(
        limits.maxPasses,
        'limits.maxPasses',
        'A dig needs at least one pass',
      );
    }

    // ONE puzzle, mutated in place across every trial removal. Rebuilding a
    // KillerPuzzle per trial would rebuild its cage index and its unitPeersOf
    // tables each time — hundreds of times per dig — and countSolutions
    // already documents that it searches a COPY and never touches the board it
    // is handed, so in-place mutation here is safe.
    final board = solution.copy();
    final working = KillerPuzzle(
      config: config,
      cages: puzzle.cages,
      board: board,
      solution: solution,
    );

    final stats = DigStats();
    final watch = Stopwatch()..start();

    // ── PRECONDITION ─────────────────────────────────────────────────────
    // A complete, correct board is TRIVIALLY unique — there is nothing left to
    // choose — so anything but UniqueSolution here means the solution and the
    // cages disagree: the sums were computed from a different grid. That is an
    // ENGINE BUG of the same class as KillerGenerator's cross-solver
    // disagreement, not a puzzle that happens to be undiggable, so it throws
    // rather than returning a verdict. StateError, not assert: asserts are
    // stripped in release AOT and this must hold in production.
    //
    // It also makes every question the loop below asks meaningful. Digging a
    // mismatched pair would produce a stream of confident, worthless verdicts.
    final opening = _count(working, stats, watch);
    if (opening is! UniqueSolution) {
      throw StateError(
        'The fully-revealed grid does not adjudicate as uniquely solvable '
        '($opening). The solution and the cages disagree — the cage sums were '
        'computed from a different grid.',
      );
    }

    // Reading order, shuffled per pass. Built as a LIST, never iterated out of
    // a Set or Map: hash iteration order would make the dig depend on
    // something other than the seed, silently breaking invariant #6.
    final order = <(int, int)>[
      for (int r = 0; r < config.size; r++)
        for (int c = 0; c < config.size; c++) (r, c),
    ];

    Board? bestBoard;
    var bestGivens = total + 1;

    for (int pass = 0; pass < limits.maxPasses; pass++) {
      stats.passes++;

      // Re-reveal. A retry digs the whole grid again in a NEW order — see the
      // class note on why re-scanning the same board cannot help.
      for (int r = 0; r < config.size; r++) {
        for (int c = 0; c < config.size; c++) {
          board.setValue(r, c, solution.valueAt(r, c));
        }
      }
      var givens = total;
      order.shuffle(rng);

      for (final (row, col) in order) {
        if (givens == targetGivens) break;

        final digit = board.valueAt(row, col);
        board.setValue(row, col, 0);

        // EXHAUSTIVE, and note the absence of a `default:` / `_` arm — the
        // compiler is what forces SearchAbandoned to be handled. The sloppy
        // gate this shape rules out is `verdict is! MultipleSolutions`, which
        // reads "the budget ran out" as "still unique" and removes the cell
        // anyway: invariant #1 failing in the only direction that ships a
        // playable puzzle with two solutions.
        switch (_count(working, stats, watch)) {
          case UniqueSolution():
            givens--;
            stats.removalsAccepted++;
          case MultipleSolutions():
            // THE GATE. Proven ambiguous, so the given goes back and stays.
            board.setValue(row, col, digit);
            stats.removalsRejected++;
          case SearchAbandoned():
            // NOTHING WAS PROVEN. Not unique, not ambiguous. The only sound
            // move is to keep the given — an unproven removal must never be
            // accepted.
            board.setValue(row, col, digit);
            stats.removalsAbandoned++;
          case NoSolution():
            // Impossible by construction: the solved grid still satisfies
            // every remaining given and every cage, so a solution demonstrably
            // exists. Reaching this means the solver and the fixture disagree
            // — an engine bug, not a bad puzzle.
            throw StateError(
              'Removing the given at ($row,$col) left NO solution, but the '
              'grid it was removed from is itself a solution. The solver and '
              'the puzzle disagree.',
            );
        }
      }

      if (givens == targetGivens) {
        assert(_givensMatchSolution(board, solution, config.size),
            'a dug board holds a digit that is not in the solution');
        return DigSucceeded(_detach(working, board), givens, stats);
      }
      if (givens < bestGivens) {
        bestGivens = givens;
        bestBoard = board.copy();
      }
    }

    // Every pass ended above the target. Hand back the best one, loudly
    // labelled — see DigExhausted.bestEffort.
    final best = bestBoard!;
    assert(_givensMatchSolution(best, solution, config.size),
        'a dug board holds a digit that is not in the solution');
    return DigExhausted(_detach(working, best), bestGivens, stats);
  }

  /// One uniqueness question, with its cost recorded.
  SolutionCount _count(KillerPuzzle working, DigStats stats, Stopwatch watch) {
    final before = watch.elapsed;
    final verdict = solver.countSolutions(working);
    stats.uniquenessTime += watch.elapsed - before;
    stats.uniquenessCalls++;
    if (verdict.nodesVisited > stats.maxUniquenessNodes) {
      stats.maxUniquenessNodes = verdict.nodesVisited;
    }
    return verdict;
  }

  /// A puzzle detached from the digger's working state — its board and
  /// solution are copies, so a later pass cannot mutate a result already
  /// handed out.
  KillerPuzzle _detach(KillerPuzzle working, Board board) => KillerPuzzle(
        config: working.config,
        cages: working.cages,
        board: board.copy(),
        solution: working.solution!.copy(),
      );

  /// Every revealed cell holds the solution's digit.
  ///
  /// True by construction — the dig starts from a copy of the solution and
  /// only ever writes 0 — and asserted anyway, because "never reveals a digit
  /// not in the solution" is a stated gate of the sweep and a gate nobody
  /// checks is a gate nobody has.
  bool _givensMatchSolution(Board board, Board solution, int size) {
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board.isEmpty(r, c)) continue;
        if (board.valueAt(r, c) != solution.valueAt(r, c)) return false;
      }
    }
    return true;
  }
}
