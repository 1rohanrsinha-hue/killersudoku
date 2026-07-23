import 'board.dart';
import 'cage_sum_rule.dart';
import 'killer_puzzle.dart';

/// The standard per-call node ceiling. **MEASURED, not chosen** — Commit
/// S-c1a landed it from the `[discovery] budget calibration` groups, which
/// exist so this number is re-derivable rather than folded into a transcript.
///
/// ## Per-distribution maxima (the measurement)
///
/// ```
/// standalone solver, 6x6:    41   (6x6 empty, find-2)
/// standalone solver, 9x9:   165   (9x9 givens-free full partition, find-2)
/// 6x6 IN-LOOP:             9042   (hard seed 7, 152 attempts)  <- the driver
///
/// 100000 = 9042 x 11.06, rounded up.
/// ```
///
/// ## Why the 6x6 IN-LOOP distribution is the driver
///
/// Standalone fixtures are the WRONG distribution to calibrate a safety net
/// against: the tail lives in the ~1000 in-loop calls a full generation
/// budget makes, which is what [GenerationStats.maxUniquenessNodes] exposes
/// (cumulative timings cannot tell a hundred fast calls from one catastrophic
/// one).
///
/// The 9x9 standalone number is explicitly NOT the driver, and that INVERTS
/// the concern raised when this was scoped: the worry was that a 9x9 fixture
/// would dominate and force a constant far more generous than 6x6 needs. It
/// is 55x SMALLER than the 6x6 in-loop tail (165 vs 9042), so neither
/// standalone distribution comes near binding. Recorded because a derivation
/// nobody can audit is a guess with better handwriting.
///
/// ## The margin
///
/// 11x, not 5x: 9042 is ONE seed at ONE tier, and a net that fires on
/// legitimate work turns a correct puzzle into a rejected partition. 11x, not
/// 100x: a constant that never trips is a no-op with a doc comment.
///
/// ⚠️ **The wall-clock reading of this number is an ESTIMATE, not a
/// measurement.** From the `9x9 givens-free find-2` fixture (165 nodes in
/// 10 ms) a node costs ~60 us at 9x9, which puts 100000 nodes near 6 s. That
/// is a single-point extrapolation from the very fixture that is structurally
/// uncharacterized against Commit S-b's 4–22 s calls (see the perf note in
/// CLAUDE.md, owed to Commit S-c2's kickoff). Do not cite ~6 s as measured.
///
/// ## ⚠️ PROVISIONAL IN BOTH DIRECTIONS
///
/// Commit S-c2 adds propagation, whose purpose is to narrow the branching
/// factor and therefore visit FEWER nodes per call. If the in-loop tail drops
/// from 9042 to a few hundred, this becomes a ~200x margin — far looser than
/// what was chosen — and must be retuned **DOWN**, not left alone because the
/// suite is still green. Retuning after S-c2 is the second half of choosing
/// this number, not optional cleanup.
const int _standardMaxNodes = 100000;

/// A per-call ceiling on the uniqueness search, measured in SEARCH NODES.
///
/// ## NODES, not wall clock — and that is invariant #6, not a preference
///
/// The search is already deterministic: no randomness anywhere, digits iterate
/// in `config.digits` order and cells scan in reading order. A node count is
/// therefore a pure function of the input, so the same puzzle yields the same
/// verdict on every machine and every run.
///
/// A wall-clock bound would make [SearchAbandoned] machine-dependent, which
/// makes the GENERATOR machine-dependent: a partition abandoned on a slow box
/// is accepted on a fast one, so a seeded request would produce a different
/// puzzle per machine (invariant #6), and `grader_test.dart`'s seed-7 /
/// 152-attempt ablation fixture would be silently un-pinned — it would still
/// pass, while grading a puzzle nobody chose. That is exactly the failure mode
/// that file's "why BOTH the seed AND the attempt count are pinned" note
/// describes, arriving through a different door.
///
/// ## What this does and does not promise
///
/// ⚠️ A node costs O(size^4 x digits) legality checks WORST CASE, because
/// [KillerSolver._mostConstrained] trial-places every digit in every empty
/// cell (O(size^2 x digits) per sweep), and Commit S-c3b's forced-move cascade
/// may run up to size^2 such sweeps within a single node before it branches.
/// The single-sweep O(size^2 x digits) figure this note carried before S-c3b
/// was the pre-cascade cost. This is a SAFETY NET — "nothing runs longer than
/// this, EVER" — not a latency guarantee and not a responsiveness fix. Commit
/// S-c3c measures real per-call cost and retunes it.
///
/// The budget is consulted once per search node, not inside the cascade, so
/// overshoot past the ceiling is at most ONE CASCADE — up to size^2
/// most-constrained sweeps, bounded, so no hang. (Before S-c3b it was at most
/// one sweep; the cascade widened the bound, and the widening is exact, not a
/// softening.) Checking inside the cascade would add a branch to the hottest
/// loop in the engine — the one S-c3c is about to optimise.
final class SolverBudget {
  const SolverBudget({required this.maxNodes});

  /// The provisional ceiling every [KillerSolver] uses unless told otherwise.
  static const SolverBudget standard =
      SolverBudget(maxNodes: _standardMaxNodes);

  /// No ceiling at all. OPT-IN ONLY, and deliberately never a default: it
  /// restores exactly the unbounded behaviour this type exists to bound. Used
  /// by tests that must exhaust, and by the calibration measurement.
  static const SolverBudget unlimited = SolverBudget(maxNodes: -1);

  /// The ceiling in search nodes. Negative means unlimited.
  final int maxNodes;

  bool get isUnlimited => maxNodes < 0;

  @override
  String toString() =>
      isUnlimited ? 'SolverBudget(unlimited)' : 'SolverBudget($maxNodes nodes)';
}

/// The verdict of a uniqueness check.
///
/// **SEALED so every caller is compiler-forced to handle [SearchAbandoned].**
/// This replaced an `int` return deliberately: a caller writing `count != 1`
/// mishandles an abandoned search, and this is CLAUDE.md invariant #1's own
/// file, where a wrong result compiles cleanly and ships broken.
///
/// The `limit` parameter that used to shape the old integer answer is gone
/// with it. It had exactly one production caller, always passing 2 — and it
/// carried a live hazard: `countSolutions(p, limit: 1)` returned the integer
/// `1`, which reads as "unique", while proving only "at least one exists".
/// That is now unrepresentable.
///
/// ⚠️ **DO NOT ADD `==` / `hashCode` TO THIS HIERARCHY.** Equality here is
/// IDENTITY on purpose. The next person to write `expect(a, b)` on two
/// verdicts will find it fails and reach for value equality as the fix — but
/// `UniqueSolution(5) == UniqueSolution(9)` would then have to either compare
/// [nodesVisited] (making equality fail for two runs that agree on the verdict
/// and disagree on cost, which is confusing) or ignore it (papering over a
/// node-count divergence, which is a real determinism regression this type is
/// meant to expose). Compare `runtimeType` and [nodesVisited] explicitly
/// instead — see `killer_solver_test.dart`'s
/// `two identically built puzzles agree`.
sealed class SolutionCount {
  const SolutionCount(this.nodesVisited);

  /// Search nodes visited before the verdict was reached.
  ///
  /// Deterministic — see [SolverBudget]. Carried on EVERY verdict, not just
  /// [SearchAbandoned], because it is the unit Commit S-c2's speedup is
  /// measured in and the direct evidence that the search short-circuits.
  final int nodesVisited;
}

/// Exactly one solution, search EXHAUSTED. The only servable verdict.
final class UniqueSolution extends SolutionCount {
  const UniqueSolution(super.nodesVisited);

  @override
  String toString() => 'UniqueSolution($nodesVisited nodes)';
}

/// Two solutions found — proven NOT unique.
///
/// Sound even when the budget later trips: a solution already found cannot be
/// un-found by an unexplored subtree. This is why [KillerSolver] checks
/// "two found" BEFORE it checks the budget.
final class MultipleSolutions extends SolutionCount {
  const MultipleSolutions(super.nodesVisited);

  @override
  String toString() => 'MultipleSolutions($nodesVisited nodes)';
}

/// No solution exists, search EXHAUSTED.
final class NoSolution extends SolutionCount {
  const NoSolution(super.nodesVisited);

  @override
  String toString() => 'NoSolution($nodesVisited nodes)';
}

/// The budget ran out. **NOTHING IS PROVEN.**
///
/// Not unique — a second solution may sit in the unexplored subtree. Not
/// unsolvable — a first one may sit there too. Any caller treating this as an
/// answer is precisely the bug the sealed type prevents.
final class SearchAbandoned extends SolutionCount {
  const SearchAbandoned(super.nodesVisited, this.solutionsFound);

  /// DIAGNOSTIC ONLY — 0 or 1 by construction, since finding a second
  /// solution short-circuits to [MultipleSolutions] before the budget is ever
  /// consulted. Deliberately NOT a count anyone can compare to 1: one
  /// solution found before abandonment is not uniqueness.
  final int solutionsFound;

  @override
  String toString() =>
      'SearchAbandoned($nodesVisited nodes, $solutionsFound found)';
}

/// Branch-and-count uniqueness checking for Killer Sudoku.
///
/// **This is the file CLAUDE.md invariant #1 is about.** The generator serves
/// no puzzle without exactly one solution, and this is what decides that. A
/// checker that applied only classic row/column/box rules would compile, pass
/// shallow tests, and report uniqueness that is simply false.
///
/// Killer-awareness comes from two things, and a placement is legal only if it
/// violates NEITHER:
///
/// * **no-repeat** via [KillerPuzzle.unitPeersOf] — row, column, box AND cage.
///   `Board.peersOf` (classic, cage-blind) is never called here.
/// * **sums** via [CageSumRule] — exact at cage completion, sound interval
///   pruning before it.
///
/// See [_isLegalPlacement], which is the only legality gate in this file and
/// which Commit S-c1a did not touch.
///
/// The search skeleton (branch on the most-constrained cell, recurse, count,
/// short-circuit) is copy-adapted from Splendid's classic solver; the
/// propagation inside it is entirely replaced. It mutates one board in place
/// and undoes on backtrack rather than copying per node.
///
/// There is no randomness: digits iterate in `config.digits` order and cells
/// are scanned in reading order, so the result — including whether the
/// [budget] trips — is deterministic without a seed. Seeding belongs to the
/// generator (step 7, invariant #6).
class KillerSolver {
  const KillerSolver({this.budget = SolverBudget.standard});

  /// The per-call ceiling. A CONSTRUCTOR field rather than a per-call
  /// parameter on purpose: [KillerPuzzle]-level callers should not each carry
  /// a budget knob, and a starved solver is then a one-line injection into
  /// `KillerGenerator(solver: ...)` for the tests that prove an abandoned
  /// search is never accepted.
  final SolverBudget budget;

  static const CageSumRule _sumRule = CageSumRule();

  /// Counts the solutions of [puzzle] and returns the uniqueness verdict,
  /// stopping the instant a second solution is found or [budget] runs out.
  ///
  /// * [UniqueSolution] — exactly one, search exhausted. The only servable
  ///   verdict.
  /// * [MultipleSolutions] — two found; the search stopped there and the true
  ///   total is neither computed nor needed.
  /// * [NoSolution] — none, search exhausted.
  /// * [SearchAbandoned] — the budget tripped. **Nothing is proven.**
  ///
  /// Does not mutate [puzzle] or its board: the search runs on a copy.
  SolutionCount countSolutions(KillerPuzzle puzzle) {
    // Work on a copy — the caller's board is never touched.
    final board = puzzle.board.copy();

    if (!_isLegalState(puzzle, board)) return const NoSolution(0);

    final tally = _Tally(budget);
    _count(puzzle, board, tally);
    return tally.verdict();
  }

  /// The recursive search: exhaust forced moves in place (the Commit S-c3b
  /// cascade), then branch on the surviving most-constrained cell, recurse,
  /// undo.
  void _count(KillerPuzzle puzzle, Board board, _Tally tally) {
    // ⚠️ ORDER IS LOAD-BEARING, and it is the whole point of Commit S-c1a.
    // The stop check (which includes "two solutions already found") runs
    // BEFORE the budget check: two solutions is a proof of non-uniqueness
    // that no unexplored subtree can overturn, so MultipleSolutions must win
    // over an abandonment. Reversed, a cheaply-proven-ambiguous puzzle would
    // report SearchAbandoned and the generator would discard a correct
    // verdict as unproven.
    if (tally.stop) return;
    if (tally.overBudget) {
      tally.abandoned = true;
      return;
    }
    tally.nodes++;

    // Cells THIS node wrote while collapsing its forced-move chain. Unwound
    // unconditionally by the `finally` below, on EVERY exit from this node.
    final cascade = <(int, int)>[];
    try {
      _ScanBranch? branch;
      // ── TERMINATION ────────────────────────────────────────────────────
      // Every iteration that `continue`s (the forced-move case) writes a
      // digit into a cell that was EMPTY, and nothing in this loop ever
      // un-writes. So the empty-cell count strictly decreases on every such
      // iteration, is bounded below by 0 and above by config.totalCells, and
      // the loop runs at most totalCells times before it MUST reach
      // _ScanSolved, _ScanDead, or a branch with >= 2 legal digits. It cannot
      // spin.
      //
      // tally.stop is deliberately NOT re-checked in this loop: `found` and
      // `abandoned` change ONLY on a recursive descent, and this loop never
      // descends — it only scans and writes forced cells. The stop check that
      // matters guards the branch loop below.
      // ────────────────────────────────────────────────────────────────────
      while (branch == null) {
        final scan = _mostConstrained(puzzle, board);
        switch (scan) {
          case _ScanSolved():
            // No empty cells remain. Every digit was checked by
            // _isLegalPlacement as it was written (forced cells here, branch
            // cells on the way in, pre-existing ones by _isLegalState), so a
            // complete board is necessarily a valid solution — every cage
            // hitting its target exactly, since CageSumRule demands exactness
            // the moment a cage's last cell is filled.
            //
            // ⚠️ THE `return` IS LOAD-BEARING. Without it, control falls
            // through to the branch loop and counts this same solution a
            // second time — UniqueSolution reported as MultipleSolutions,
            // making the generator discard a correct puzzle. The `finally`
            // still unwinds `cascade` on the way out; do NOT turn this into a
            // fallthrough to "share" the branch loop.
            tally.found++;
            return;
          case _ScanDead():
            // A cell with zero legal digits: this subtree is refuted. Reached
            // from inside the cascade, this also saves the child node that the
            // pre-S-c3b search spent to discover the same dead end.
            return;
          case _ScanBranch(:final cell, :final legal):
            if (legal.length > 1) {
              branch = scan; // >= 2 digits: a real branch point. Leave the loop.
              break;
            }
            // Exactly one legal digit — a FORCED move. Place it and rescan,
            // costing ZERO search nodes. This is the whole of S-c3b.
            board.setValue(cell.$1, cell.$2, legal.single);
            cascade.add(cell);
        }
      }

      final (row, col) = branch.cell;
      for (final v in branch.legal) {
        // stop, not isFull: an abandonment must unwind immediately too, rather
        // than re-descending into every remaining sibling for a cheap return.
        if (tally.stop) return;

        board.setValue(row, col, v);
        // ⚠️ REDUNDANT BY CONSTRUCTION, and kept deliberately. `branch.legal`
        // was produced by a scan against THIS board state, and the digit loop
        // restores the cell on every iteration, so _isLegalPlacement can only
        // return true here. It is kept because it is the SOLE legality gate
        // (invariant #1), and because a disagreement would be a detectable
        // ENGINE BUG rather than a fact about the puzzle.
        //
        // The assert's precondition is an ORDERING fact, stated here so it can
        // be maintained: `branch` is assigned only on the loop's FINAL
        // iteration (the one that does not `continue`), so the scan that built
        // `branch.legal` is the LAST scan before this point. Between that scan
        // and this `setValue` the board is not written — the cascade's writes
        // all happened on earlier, `continue`ing iterations. So `legal` is
        // current for the board the gate sees.
        final ok = _isLegalPlacement(puzzle, board, row, col);
        assert(ok, 'scan/gate disagreement at ($row,$col)=$v: '
            '_mostConstrained returned it as legal, _isLegalPlacement rejects '
            'it. The two are out of sync — an engine bug, not a bad puzzle.');
        if (ok) _count(puzzle, board, tally);
        board.setValue(row, col, 0); // ← UNDO the branch write
      }
    } finally {
      // ⚠️ THE UNWIND. FOUR textual exits reach here, and `finally` is what
      // makes it impossible to miss one:
      //   1. the _ScanSolved `return`
      //   2. the _ScanDead `return`
      //   3. the `if (tally.stop) return` in the branch loop — this ONE
      //      statement covers both a locally-full tally AND an abandonment
      //      surfacing from a child, since tally.stop is `isFull || abandoned`
      //   4. normal completion, falling off the end of the branch loop
      // The two early `return`s above the try (stop, overBudget) write nothing
      // and so do not reach here at all.
      //
      // Unwinding by hand at each `return` is exactly where the bug hides, and
      // it is NOT a crash: the parent would resume its own digit loop against
      // the phantom digits this node left on the board, wrongly reject legal
      // placements, leave branches unexplored, and report a NON-UNIQUE puzzle
      // as UniqueSolution — invariant #1 failing in the only direction that
      // ships a broken puzzle.
      //
      // Order is irrelevant: every cascade cell was EMPTY when written, so no
      // scan could have returned it twice and the cells are pairwise distinct.
      for (final (r, c) in cascade) {
        board.setValue(r, c, 0);
      }
    }
  }

  /// Whether the digit CURRENTLY SITTING at ([row], [col]) is legal there.
  ///
  /// Call this after writing the digit — the search writes, tests, then undoes.
  /// Evaluating the board as it stands avoids a speculative
  /// write/check/unwrite inside the predicate itself.
  ///
  /// This is the ONLY legality gate in the search, and it applies BOTH Killer
  /// constraints. Removing either one silently turns this into a checker that
  /// reports false uniqueness.
  bool _isLegalPlacement(KillerPuzzle puzzle, Board board, int row, int col) {
    final v = board.valueAt(row, col);

    // (1) NO-REPEAT across all four unit kinds. unitPeersOf spans row, column,
    //     box AND cage — this is what Board.peersOf would miss.
    for (final (pr, pc) in puzzle.unitPeersOf(row, col)) {
      if (board.valueAt(pr, pc) == v) return false;
    }

    // (2) CAGE SUM. Exact once the cage is full; interval-bounded before that.
    final cage = puzzle.cageOf(row, col);
    if (cage != null && !_sumRule.canStillReachTarget(board, cage)) {
      return false;
    }

    return true;
  }

  /// Whether the starting board is already consistent.
  ///
  /// Checks every filled cell through the same [_isLegalPlacement] gate the
  /// search uses, so givens are held to exactly the standard placements are.
  ///
  /// No separate sweep over [KillerPuzzle.cages] is needed: a cage holding at
  /// least one filled cell is checked when that cell is tested, and a cage
  /// holding none is trivially satisfiable — `Cage`'s constructor already
  /// rejected any target outside the achievable range.
  bool _isLegalState(KillerPuzzle puzzle, Board board) {
    final size = puzzle.config.size;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board.isEmpty(r, c)) continue;
        if (!_isLegalPlacement(puzzle, board, r, c)) return false;
      }
    }
    return true;
  }

  /// Scans for the most-constrained empty cell and reports one of three
  /// outcomes (see [_Scan]): the board is complete, some cell is dead, or a
  /// branch cell and the digits legal there.
  ///
  /// "Legal" means Killer-legal — [_isLegalPlacement], so cage sums shape the
  /// branching order, not just row/column/box pressure.
  ///
  /// Breaks early at a running count of 1 or 0: 1 is a forced move (nothing
  /// beats it) and 0 is a dead end (no branch can be worse). The caller acts
  /// on both — [_ScanBranch] with a single digit is a forced move it places
  /// without spending a node, [_ScanDead] refutes the subtree — so unlike the
  /// pre-S-c3b `(int,int)?`, neither is re-discovered by a wasted digit loop.
  ///
  /// Leaves the board exactly as it found it — every trial write is undone.
  ///
  /// ⚠️ This sweep is what makes a node expensive — O(size^2 x digits)
  /// legality checks — and it is where Commit S-b's 4–22 s givens-free 9x9
  /// cost lives. Commit S-c3c is about the branching factor this method feeds;
  /// S-c3b consumes its richer result but does not change the sweep itself.
  _Scan _mostConstrained(KillerPuzzle puzzle, Board board) {
    final size = puzzle.config.size;
    (int, int)? best;
    var bestCount = size + 1;

    outer:
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (!board.isEmpty(r, c)) continue;

        var count = 0;
        for (final v in puzzle.config.digits) {
          board.setValue(r, c, v);
          if (_isLegalPlacement(puzzle, board, r, c)) count++;
          board.setValue(r, c, 0); // ← UNDO every trial
        }

        if (count < bestCount) {
          bestCount = count;
          best = (r, c);
          if (bestCount <= 1) break outer;
        }
      }
    }

    if (best == null) return const _ScanSolved();
    if (bestCount == 0) return const _ScanDead();

    // Re-derive the legal set for the WINNER ONLY — one list per node, not one
    // per empty cell. O(size x digits) legality checks at a single cell.
    final (r, c) = best;
    final legal = <int>[];
    for (final v in puzzle.config.digits) {
      board.setValue(r, c, v);
      if (_isLegalPlacement(puzzle, board, r, c)) legal.add(v);
      board.setValue(r, c, 0); // ← UNDO every trial
    }
    return _ScanBranch(best, legal);
  }
}

/// The outcome of one [KillerSolver._mostConstrained] sweep.
///
/// **SEALED so the caller is compiler-forced to handle all three cases.**
/// `(int, int)?` could express "no empty cell" and "here is a cell" but NOT
/// "this cell is dead" — the same shape of defect Commit S-c1a removed from
/// this file when an `int` return could not express "the search ran out of
/// budget". Same fix, same reason: a scalar that cannot say what happened
/// forces the caller to re-derive it, and re-derivation is where the bug hides.
sealed class _Scan {
  const _Scan();
}

/// No empty cell remains — the board is complete, hence a solution.
final class _ScanSolved extends _Scan {
  const _ScanSolved();
}

/// Some empty cell has ZERO legal digits — the subtree is refuted.
final class _ScanDead extends _Scan {
  const _ScanDead();
}

/// The most-constrained empty cell and the digits legal there.
final class _ScanBranch extends _Scan {
  const _ScanBranch(this.cell, this.legal);

  final (int, int) cell;

  /// Non-empty, in `config.digits` order. Length 1 is a FORCED move.
  final List<int> legal;
}

/// Solution counter with a hard ceiling on solutions AND on search nodes.
///
/// [KillerSolver] is const and holds no mutable state, so the running count
/// travels with the recursion instead of living on the solver. That also means
/// concurrent calls cannot interfere with each other.
class _Tally {
  _Tally(this.budget);

  final SolverBudget budget;
  int found = 0;
  int nodes = 0;
  bool abandoned = false;

  /// True once two solutions have been found. Two is the uniqueness question's
  /// whole answer: the true total is never needed.
  bool get isFull => found >= 2;

  /// Either reason to unwind. Checked at every recursive entry and before
  /// every recursive descent, so [found] can never exceed 2 and an
  /// abandonment propagates straight to the top.
  bool get stop => isFull || abandoned;

  bool get overBudget => !budget.isUnlimited && nodes >= budget.maxNodes;

  /// The verdict, in the same precedence order [KillerSolver._count] uses:
  /// proven non-uniqueness first, then abandonment, then the exhausted answer.
  SolutionCount verdict() {
    if (isFull) return MultipleSolutions(nodes);
    if (abandoned) return SearchAbandoned(nodes, found);
    return found == 1 ? UniqueSolution(nodes) : NoSolution(nodes);
  }
}
