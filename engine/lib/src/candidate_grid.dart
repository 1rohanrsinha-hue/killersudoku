import 'dart:collection';

import 'board.dart';
import 'grid_config.dart';
import 'killer_puzzle.dart';

/// The candidate-propagation core: the set of digits still possible in each
/// cell, kept consistent as digits are placed.
///
/// This is layer 1 and layer 3 of SOLVER_DESIGN.md §1 — cell candidates, and
/// unit no-repeat constraints applied as ordinary peer elimination. Both solver
/// modes wrap it: uniqueness adds branching, grading adds the technique ladder.
///
/// Candidates are `Set<int>` per cell, not bitmasks — the representation
/// decision recorded in TRANSFER_MANIFEST.md. Bitmasks remain a later,
/// localized perf option if grading proves a bottleneck.
///
/// **Killer-aware by construction:** elimination walks
/// [KillerPuzzle.unitPeersOf], which spans all four unit kinds INCLUDING the
/// cage. It never calls `Board.peersOf` — that is the classic row/col/box peer
/// set, and using it here would silently drop every cage constraint
/// (CLAUDE.md invariant #1).
///
/// **What this class does NOT do:** cage SUMS. It applies the cage's no-repeat
/// constraint only. Cage combination math — layer 2 of §1, and the cells↔
/// combinations feedback loop of §1.3 — is the combination engine, built in a
/// later step. See [eliminate] for where it attaches.
///
/// A consequence worth stating plainly: a real Killer puzzle has no givens, so
/// on a freshly generated puzzle every cell starts with every digit and this
/// class alone deduces NOTHING. It becomes productive only once the combination
/// engine seeds the first eliminations. Green tests here are not evidence the
/// engine can solve Killer.
class CandidateGrid {
  final KillerPuzzle puzzle;

  /// The working board. Mutated by [place].
  final Board board;

  final List<Set<int>> _candidates;

  GridConfig get config => puzzle.config;

  /// Builds a candidate grid for [puzzle].
  ///
  /// Works on a COPY of the puzzle's board by default, so grading and
  /// uniqueness never mutate the puzzle they were handed. Pass [board]
  /// explicitly to work on a specific working copy.
  ///
  /// Every cell is seeded with the full digit range, then narrowed by the
  /// board's existing values: each placed cell becomes a singleton and its
  /// digit is eliminated from its unit peers.
  CandidateGrid(this.puzzle, {Board? board})
      : board = board ?? puzzle.board.copy(),
        _candidates = List.generate(
          puzzle.config.totalCells,
          (_) => <int>{...puzzle.config.digits},
        ) {
    assert(this.board.config == puzzle.config,
        'Board geometry must match the puzzle');
    for (int r = 0; r < config.size; r++) {
      for (int c = 0; c < config.size; c++) {
        final v = this.board.valueAt(r, c);
        if (v != 0) _propagate(r, c, v);
      }
    }
  }

  int _index(int row, int col) => row * config.size + col;

  /// The digits still possible at ([row], [col]), as an unmodifiable view.
  ///
  /// A placed cell reads as the singleton of its value. An EMPTY set means a
  /// contradiction — the cell can hold nothing.
  Set<int> candidates(int row, int col) =>
      UnmodifiableSetView(_candidates[_index(row, col)]);

  int candidateCount(int row, int col) => _candidates[_index(row, col)].length;

  /// Removes [digit] from the candidates of ([row], [col]).
  ///
  /// Returns true if something actually changed — techniques use this as their
  /// progress signal, and the propagation loop runs to fixpoint on it.
  ///
  /// ── THE SINGLE MUTATION CHOKE POINT ──────────────────────────────────────
  /// Every candidate change in the engine passes through here, including
  /// [place]'s. That is deliberate: it is the one place the combination engine
  /// needs to observe.
  ///
  /// SEAM (SOLVER_DESIGN.md §1.3, cells→combinations): when a cell's candidates
  /// shrink, any cage combination requiring a now-impossible digit dies, the
  /// cage mask shrinks, and that pushes back on the cage's other cells. The
  /// hook belongs at the `changed` branch below — mark this cell's cage dirty,
  /// re-filter its surviving combinations, cascade the resulting eliminations
  /// back through this same method.
  ///
  /// NOT BUILT HERE. This file contains no sum or combination logic; that is
  /// the combination engine's job in a later step. The boundary is this method
  /// — no other code touches `_candidates`.
  /// ─────────────────────────────────────────────────────────────────────────
  bool eliminate(int row, int col, int digit) {
    final changed = _candidates[_index(row, col)].remove(digit);
    if (changed) {
      // ← combination-engine hook attaches here (see SEAM above).
    }
    return changed;
  }

  /// Places [digit] at ([row], [col]) and propagates the consequences.
  ///
  /// The cell is reduced to the singleton [digit], and [digit] is eliminated
  /// from every cell sharing ANY unit with it — row, column, box AND cage.
  /// This one loop over [KillerPuzzle.unitPeersOf] is what makes propagation
  /// Killer-aware rather than classic.
  void place(int row, int col, int digit) {
    assert(digit >= 1 && digit <= config.size);
    board.setValue(row, col, digit);
    _propagate(row, col, digit);
  }

  /// Reduces the cell to [digit] and clears [digit] from its unit peers.
  ///
  /// Every mutation routes through [eliminate], including collapsing the cell
  /// itself — the cell keeps [digit] by having all OTHER digits eliminated.
  void _propagate(int row, int col, int digit) {
    for (final d in config.digits) {
      if (d != digit) eliminate(row, col, d);
    }
    for (final (pr, pc) in puzzle.unitPeersOf(row, col)) {
      eliminate(pr, pc, digit);
    }
  }

  /// True when every cell holds a value.
  bool get isSolved => board.isComplete;

  /// True when some cell has no possible digit left.
  ///
  /// Normal and expected mid-search: branching hits contradictions constantly,
  /// and that is how wrong branches are pruned.
  bool get hasContradiction =>
      _candidates.any((candidates) => candidates.isEmpty);

  /// The empty cells, in reading order.
  List<(int, int)> get unsolvedCells => [
        for (int r = 0; r < config.size; r++)
          for (int c = 0; c < config.size; c++)
            if (board.isEmpty(r, c)) (r, c),
      ];

  /// An independent copy — its own board and its own candidate sets.
  ///
  /// Shares the [puzzle] (immutable geometry and cages) by reference.
  CandidateGrid copy() {
    final clone = CandidateGrid(puzzle, board: board.copy());
    for (int i = 0; i < _candidates.length; i++) {
      clone._candidates[i]
        ..clear()
        ..addAll(_candidates[i]);
    }
    return clone;
  }

  @override
  String toString() =>
      'CandidateGrid(${config.size}x${config.size}, '
      '${unsolvedCells.length} unsolved'
      '${hasContradiction ? ', CONTRADICTION' : ''})';
}
