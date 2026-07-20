/// The four kinds of unit in Killer Sudoku.
///
/// Rows, columns and boxes come from grid geometry; cages come from the
/// puzzle. All four share the no-repeat constraint, which is what makes them
/// interchangeable to the techniques that care only about distinct digits.
enum UnitKind { row, column, box, cage }

/// A set of cells that must contain distinct digits.
///
/// A [Unit] is PURELY the no-repeat abstraction. It carries no sum: a cage's
/// target lives on `Cage`, and the combination engine (SOLVER_DESIGN.md rung 1)
/// joins back to it by [index] when [kind] is [UnitKind.cage]. Keeping the sum
/// out of here is what lets singles, naked subsets and hidden subsets treat all
/// four kinds identically.
///
/// ⚠️ NOT EVERY TECHNIQUE BELONGS ON THIS ABSTRACTION. A [Unit] is a flat set
/// of cells with no internal geometry, so it cannot express questions like
/// "which cells of this box lie in row 3?". The geometry-dependent techniques —
/// pointing pairs, box-line reduction, and the Rule of 45's region↔cage
/// containment — must query `GridConfig`/`Board` geometry directly instead of
/// being routed through the unit list. Forcing them through a flat cell set
/// does not simplify them; it breaks them. Techniques that iterate [Unit] are
/// the distinct-digit family only: naked/hidden singles, naked/hidden subsets.
///
/// See TRANSFER_MANIFEST.md (the unit-abstraction finding) and
/// SOLVER_DESIGN.md §1.1.
class Unit {
  final UnitKind kind;

  /// Position within its kind: the row index, column index, box index, or the
  /// index into the puzzle's `cages` list.
  final int index;

  /// The cells of this unit. Unmodifiable.
  final List<(int, int)> cells;

  Unit(this.kind, this.index, List<(int, int)> cells)
      : cells = List.unmodifiable(cells);

  int get size => cells.length;

  /// Whether this unit must contain EVERY digit exactly once.
  ///
  /// ⚠️ THE SECOND AXIS. The note above is about GEOMETRY — whether a
  /// technique can be expressed on a flat cell set at all. This is about
  /// COMPLETENESS, and it cuts differently: a cage IS flat-set-expressible but
  /// is NOT complete.
  ///
  /// Rows, columns and boxes hold `gridSize` cells and therefore every digit.
  /// A cage holds 1–5 cells, so most digits are simply absent from it, and a
  /// cage returns false here unless it happens to span the whole grid.
  ///
  /// Techniques whose justification is PIGEONHOLE — "digit v must be somewhere
  /// in this unit, and only one cell can hold it, therefore it goes there" —
  /// are INVALID on units where this is false, and must filter on it. That is
  /// the hidden family (hidden single, hidden pair) and locked candidates
  /// (pointing pair / box-line).
  ///
  /// Worked counterexample: a 2-cell cage summing to 3 must be {1,2}. If its
  /// candidates are {1,2} and {1,2,3}, digit 3 sits in exactly one cage cell —
  /// and concluding "therefore that cell is 3" places a digit the cage
  /// forbids. The puzzle is then silently wrong.
  ///
  /// The NAKED family needs only no-repeat ("these two cells consume a and b
  /// between them"), which cages do satisfy, so it does NOT filter on this.
  bool holdsEveryDigit(int gridSize) => size == gridSize;

  bool contains(int row, int col) => cells.contains((row, col));

  @override
  bool operator ==(Object other) =>
      other is Unit && kind == other.kind && index == other.index;

  @override
  int get hashCode => Object.hash(kind, index);

  @override
  String toString() => '${kind.name}[$index]';
}
