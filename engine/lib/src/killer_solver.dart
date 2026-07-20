import 'board.dart';
import 'cage_sum_rule.dart';
import 'killer_puzzle.dart';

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
/// See [_isLegalPlacement], which is the only legality gate in this file.
///
/// The search skeleton (branch on the most-constrained cell, recurse, count,
/// short-circuit at a limit) is copy-adapted from Splendid's classic solver;
/// the propagation inside it is entirely replaced. It mutates one board in
/// place and undoes on backtrack rather than copying per node.
///
/// There is no randomness: digits iterate in `config.digits` order and cells
/// are scanned in reading order, so the result is deterministic without a
/// seed. Seeding belongs to the generator (step 7, invariant #6).
class KillerSolver {
  const KillerSolver();

  static const CageSumRule _sumRule = CageSumRule();

  /// Counts the solutions of [puzzle], stopping the instant [limit] is
  /// reached.
  ///
  /// With the default `limit: 2` the result is the uniqueness verdict:
  /// 0 = unsolvable, 1 = unique, 2 = more than one (search abandoned early —
  /// the true total is not computed and is not needed).
  ///
  /// Does not mutate [puzzle] or its board: the search runs on a copy.
  int countSolutions(KillerPuzzle puzzle, {int limit = 2}) {
    if (limit <= 0) return 0;

    // Work on a copy — the caller's board is never touched.
    final board = puzzle.board.copy();

    if (!_isLegalState(puzzle, board)) return 0;

    final tally = _Tally(limit);
    _count(puzzle, board, tally);
    return tally.found;
  }

  /// The recursive search: pick the most constrained empty cell, try each
  /// digit, recurse, undo.
  void _count(KillerPuzzle puzzle, Board board, _Tally tally) {
    if (tally.isFull) return;

    final cell = _mostConstrained(puzzle, board);
    if (cell == null) {
      // No empty cells remain. Every digit on this board was checked by
      // _isLegalPlacement as it was written (and the pre-existing ones by
      // _isLegalState), so a complete board here is necessarily a valid
      // solution — including every cage hitting its target exactly, because
      // CageSumRule demands exactness the moment a cage's last cell is filled.
      tally.found++;
      return;
    }

    final (row, col) = cell;
    for (final v in puzzle.config.digits) {
      if (tally.isFull) return;

      board.setValue(row, col, v);
      if (_isLegalPlacement(puzzle, board, row, col)) {
        _count(puzzle, board, tally);
      }
      board.setValue(row, col, 0); // ← UNDO: restores the cell unconditionally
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

  /// The empty cell with the fewest legal digits (MRV).
  ///
  /// "Legal" here means Killer-legal — [_isLegalPlacement], so cage sums shape
  /// the branching order, not just row/column/box pressure.
  ///
  /// Breaks early at a count of 1 or 0: 1 is a forced move (nothing beats it)
  /// and 0 is a dead end the caller's digit loop will discover immediately.
  ///
  /// Leaves the board exactly as it found it — every trial write is undone.
  (int, int)? _mostConstrained(KillerPuzzle puzzle, Board board) {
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
    return best;
  }
}

/// Solution counter with a hard ceiling.
///
/// [KillerSolver] is const and holds no mutable state, so the running count
/// travels with the recursion instead of living on the solver. That also means
/// concurrent calls cannot interfere with each other.
class _Tally {
  _Tally(this.limit);

  final int limit;
  int found = 0;

  /// True once [limit] solutions have been found. Checked at every recursive
  /// entry and before every recursive descent, so the search unwinds
  /// immediately and [found] can never exceed [limit].
  bool get isFull => found >= limit;
}
