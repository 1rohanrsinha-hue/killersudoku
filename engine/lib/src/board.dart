import 'grid_config.dart';

/// Mutable cell state for a Sudoku grid.
///
/// Deliberately CLASSIC-ONLY: [peersOf] and [isValidPlacement] apply row,
/// column and box constraints and nothing else. Cage-sum and no-repeat-within-
/// cage constraints live at the solver/grader layer, and cages themselves live
/// on `KillerPuzzle` — never here. See TRANSFER_MANIFEST.md (board.dart) and
/// CLAUDE.md invariant #5.
///
/// A `Board` intentionally has NO serialization. Only `KillerPuzzle`
/// serializes, so a save without its cages is not expressible.
class Board {
  final GridConfig config;
  final List<int> _cells;

  Board.empty(this.config) : _cells = List.filled(config.totalCells, 0);

  Board.fromList(this.config, List<int> cells)
      : assert(
          cells.length == config.totalCells,
          'Expected ${config.totalCells} cells, got ${cells.length}',
        ),
        assert(cells.every((v) => v >= 0 && v <= config.size)),
        _cells = List.of(cells);

  Board._copy(this.config, List<int> cells) : _cells = cells;

  int _index(int row, int col) => row * config.size + col;

  int valueAt(int row, int col) => _cells[_index(row, col)];

  void setValue(int row, int col, int v) {
    assert(v >= 0 && v <= config.size);
    _cells[_index(row, col)] = v;
  }

  bool isEmpty(int row, int col) => valueAt(row, col) == 0;

  /// The row, column and box peers of a cell — NOT its cage mates.
  Set<(int, int)> peersOf(int row, int col) {
    final peers = <(int, int)>{};
    final size = config.size;

    for (int c = 0; c < size; c++) {
      if (c != col) peers.add((row, c));
    }
    for (int r = 0; r < size; r++) {
      if (r != row) peers.add((r, col));
    }

    final r0 = config.boxOriginRow(row, col);
    final c0 = config.boxOriginCol(row, col);
    for (int r = r0; r < r0 + config.boxRows; r++) {
      for (int c = c0; c < c0 + config.boxCols; c++) {
        if (r != row || c != col) peers.add((r, c));
      }
    }

    return peers;
  }

  bool isValidPlacement(int row, int col, int v) {
    for (final (r, c) in peersOf(row, col)) {
      if (valueAt(r, c) == v) return false;
    }
    return true;
  }

  bool get isComplete => !_cells.contains(0);

  bool get isSolved {
    if (!isComplete) return false;
    for (int r = 0; r < config.size; r++) {
      for (int c = 0; c < config.size; c++) {
        final v = valueAt(r, c);
        for (final (pr, pc) in peersOf(r, c)) {
          if (valueAt(pr, pc) == v) return false;
        }
      }
    }
    return true;
  }

  /// The cell values, row-major. Used by `KillerPuzzle` serialization.
  List<int> toCellList() => List.of(_cells);

  Board copy() => Board._copy(config, List.of(_cells));
}
