/// Immutable geometry descriptor for a Sudoku grid.
///
/// Everything is derived from the box shape (`boxRows` x `boxCols`) — grid
/// size, digit range, region sum, box layout. Nothing is hardcoded to 9x9.
/// See CLAUDE.md invariant #4.
class GridConfig {
  final int boxRows;
  final int boxCols;
  final int size;
  final List<int> digits;
  final int totalCells;

  GridConfig(this.boxRows, this.boxCols)
      : assert(boxRows > 0 && boxCols > 0),
        size = boxRows * boxCols,
        digits = List.unmodifiable(
          List.generate(boxRows * boxCols, (i) => i + 1),
        ),
        totalCells = (boxRows * boxCols) * (boxRows * boxCols);

  factory GridConfig.classic9() => GridConfig(3, 3);
  factory GridConfig.six() => GridConfig(2, 3);

  /// The sum every row, column and box must total — the "Rule of 45" target.
  ///
  /// Derived as the sum of `digits`, so it follows the grid size: 21 on 6x6,
  /// 45 on 9x9. Load-bearing for the innie/outie rungs (SOLVER_DESIGN.md §2).
  int get regionSum => size * (size + 1) ~/ 2;

  /// The number of boxes in the grid — equal to `size` for any box shape.
  int get boxCount => size;

  /// How many boxes sit side by side across one row of boxes.
  int get boxesPerRow => size ~/ boxCols;

  int boxIndex(int row, int col) =>
      (row ~/ boxRows) * (size ~/ boxCols) + (col ~/ boxCols);

  int boxOriginRow(int row, int col) => (row ~/ boxRows) * boxRows;

  int boxOriginCol(int row, int col) => (col ~/ boxCols) * boxCols;

  /// Top-left row of box [box] — the inverse of [boxIndex].
  int boxOriginRowOf(int box) => (box ~/ boxesPerRow) * boxRows;

  /// Top-left column of box [box] — the inverse of [boxIndex].
  int boxOriginColOf(int box) => (box % boxesPerRow) * boxCols;

  late final List<List<(int, int)>> _rows = List.unmodifiable(
    List.generate(size, (r) => List<(int, int)>.unmodifiable(
      List.generate(size, (c) => (r, c)),
    )),
  );

  late final List<List<(int, int)>> _cols = List.unmodifiable(
    List.generate(size, (c) => List<(int, int)>.unmodifiable(
      List.generate(size, (r) => (r, c)),
    )),
  );

  late final List<List<(int, int)>> _boxes = List.unmodifiable(
    List.generate(size, (b) {
      final originRow = boxOriginRowOf(b);
      final originCol = boxOriginColOf(b);
      return List<(int, int)>.unmodifiable([
        for (var r = 0; r < boxRows; r++)
          for (var c = 0; c < boxCols; c++) (originRow + r, originCol + c),
      ]);
    }),
  );

  late final List<List<(int, int)>> _regions = List.unmodifiable([
    ..._rows,
    ..._cols,
    ..._boxes,
  ]);

  /// The cells of row [row], left to right.
  List<(int, int)> cellsInRow(int row) {
    assert(row >= 0 && row < size);
    return _rows[row];
  }

  /// The cells of column [col], top to bottom.
  List<(int, int)> cellsInCol(int col) {
    assert(col >= 0 && col < size);
    return _cols[col];
  }

  /// The cells of box [box], in reading order from its top-left corner.
  List<(int, int)> cellsInBox(int box) {
    assert(box >= 0 && box < boxCount);
    return _boxes[box];
  }

  /// All rows, as cell lists.
  List<List<(int, int)>> rows() => _rows;

  /// All columns, as cell lists.
  List<List<(int, int)>> cols() => _cols;

  /// All boxes, as cell lists.
  List<List<(int, int)>> boxes() => _boxes;

  /// Every region in the grid — all rows, then all columns, then all boxes.
  ///
  /// Flat and kind-agnostic: the multi-region Rule of 45 (SOLVER_DESIGN.md
  /// rung 5) combines regions without caring which kind they are. Use
  /// [rows]/[cols]/[boxes] when only one kind is wanted.
  List<List<(int, int)>> regions() => _regions;

  @override
  bool operator ==(Object other) =>
      other is GridConfig &&
      boxRows == other.boxRows &&
      boxCols == other.boxCols;

  @override
  int get hashCode => Object.hash(boxRows, boxCols);

  @override
  String toString() => 'GridConfig(${size}x$size, box=${boxRows}x$boxCols)';
}
