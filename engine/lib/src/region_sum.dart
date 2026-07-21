import 'board.dart';
import 'cage.dart';

/// Which side of the region boundary a Rule-of-45 deduction lands on.
enum RegionDeductionKind {
  /// A single uncovered cell INSIDE the region.
  innie,

  /// A single cell OUTSIDE the region, spilled by a straddling cage.
  outie,
}

/// A single-cell Rule-of-45 deduction: cell ([row], [col]) must hold [value].
class RegionDeduction {
  final int row;
  final int col;
  final int value;
  final RegionDeductionKind kind;

  const RegionDeduction(this.row, this.col, this.value, this.kind);

  (int, int) get cell => (row, col);

  @override
  String toString() => '${kind.name}($row,$col)=$value';
}

/// The pure Rule-of-45 primitive (SOLVER_DESIGN.md §2 rungs 3 and 5).
///
/// A region (a set of cells) has a known target sum. If everything in it is
/// accounted for except a single cell, that cell's value follows. This class
/// computes the single-cell innie and outie; the rung Techniques wrap it,
/// feeding single regions (rung 3) or unions of regions (rung 5).
///
/// ## Containment is the load-bearing query
///
/// A cage counts toward a region only if EVERY one of its cells lies inside —
/// `cage.cells.every(region.contains)`. This is why the Rule of 45 cannot ride
/// the flat unit list: a plain cell-set cannot answer "which CAGES fall wholly
/// inside this region". `RegionSum` reaches for the cages directly, never
/// `allUnits` (same reason `PointingPair` reads `GridConfig` geometry).
///
/// Pure functions of `List<Cage>` + `Board` + region + target — no
/// `KillerPuzzle` dependency, no state.
class RegionSum {
  const RegionSum();

  /// The cages lying WHOLLY inside [region]. A cage with even one cell outside
  /// is excluded — that is a straddler, and its sum is not the region's to
  /// spend.
  List<Cage> containedCages(List<Cage> cages, Set<(int, int)> region) => [
        for (final cage in cages)
          if (cage.cells.every(region.contains)) cage,
      ];

  /// The single uncovered INNIE cell of [region], or null if there is not
  /// exactly one.
  ///
  /// Every region cell falls in EXACTLY ONE bucket, tested in this order so
  /// nothing is double-counted:
  ///   1. inside a contained cage — accounted for by that cage's target sum;
  ///   2. else placed — a known value contributing directly;
  ///   3. else empty — an unknown.
  /// A placed cell that happens to sit in a contained cage is caught by (1)
  /// and never re-added by (2), because (2) is reached only when (1) is false.
  RegionDeduction? innie(
    List<Cage> cages,
    Board board,
    Set<(int, int)> region,
    int target,
  ) {
    final contained = containedCages(cages, region);
    final containedCells = {for (final cage in contained) ...cage.cells};

    var known = 0;
    for (final cage in contained) {
      known += cage.sum;
    }

    (int, int)? unknown;
    var unknownCount = 0;
    for (final (r, c) in region) {
      if (containedCells.contains((r, c))) continue; // bucket 1
      final v = board.valueAt(r, c);
      if (v != 0) {
        known += v; // bucket 2 — placed, outside any contained cage
      } else {
        unknownCount++; // bucket 3
        if (unknownCount > 1) return null;
        unknown = (r, c);
      }
    }
    if (unknownCount != 1) return null;

    final value = target - known;
    if (value < 1 || value > board.config.size) return null;

    final (r, c) = unknown!;
    return RegionDeduction(r, c, value, RegionDeductionKind.innie);
  }

  /// The single spilled OUTIE cell for [region], or null if the region does
  /// not reduce to exactly one outside cell.
  ///
  /// Requires exactly one straddling cage, spilling exactly one cell outside
  /// the region, with every region cell otherwise accounted for (contained
  /// cage, that straddler's in-region cells, or placed). Then the outside cell
  /// = (contained sums + the straddler's sum + placed values) − target, which
  /// reduces to the outside cell's own value.
  RegionDeduction? outie(
    List<Cage> cages,
    Board board,
    Set<(int, int)> region,
    int target,
  ) {
    final straddlers = [
      for (final cage in cages)
        if (cage.cells.any(region.contains) &&
            cage.cells.any((cell) => !region.contains(cell)))
          cage,
    ];
    if (straddlers.length != 1) return null;
    final straddler = straddlers.single;

    final outsideCells = [
      for (final cell in straddler.cells)
        if (!region.contains(cell)) cell,
    ];
    if (outsideCells.length != 1) return null;

    final contained = containedCages(cages, region);
    final containedCells = {for (final cage in contained) ...cage.cells};
    final straddlerInCells = {
      for (final cell in straddler.cells)
        if (region.contains(cell)) cell,
    };

    var known = 0;
    for (final cage in contained) {
      known += cage.sum;
    }
    known += straddler.sum; // covers its in-region cells AND the outside cell

    for (final (r, c) in region) {
      if (containedCells.contains((r, c))) continue; // via a contained target
      if (straddlerInCells.contains((r, c))) continue; // via the straddler sum
      final v = board.valueAt(r, c);
      if (v != 0) {
        known += v; // placed, outside every cage here
      } else {
        return null; // an uncovered empty region cell — not a clean outie
      }
    }

    final value = known - target;
    if (value < 1 || value > board.config.size) return null;

    final (r, c) = outsideCells.single;
    return RegionDeduction(r, c, value, RegionDeductionKind.outie);
  }
}
