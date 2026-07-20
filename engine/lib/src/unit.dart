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

  bool contains(int row, int col) => cells.contains((row, col));

  @override
  bool operator ==(Object other) =>
      other is Unit && kind == other.kind && index == other.index;

  @override
  int get hashCode => Object.hash(kind, index);

  @override
  String toString() => '${kind.name}[$index]';
}
