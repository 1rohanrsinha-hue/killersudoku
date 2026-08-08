// The cage perimeter pipeline — pure geometry, no Flutter.
//
// Implements docs/CAGE_BOARD_DESIGN.md §1: emission (§1.2), the three-predicate
// validity check (§1.3), and the ordered pipeline (§1.4). Grounded on the
// throwaway spike at spike/cage_perimeter/, which is where every edge count in
// §1 and §6 was measured.
//
// It lives in app/ rather than engine/ because its only consumer is the paint
// layer: nothing headless needs a perimeter, and the engine's standing claims
// (zero runtime dependencies, never dart:io) have no reason to grow
// paint-adjacent geometry. It is nonetheless pure Dart — no flutter import
// belongs in this file.
//
// ⛔ LATTICE COORDINATES ONLY — NO PIXELS AND NO cellSize. A lattice point
// (row, col) is the pixel corner (col * cs, row * cs), but cs belongs to paint
// time. §1.1 records that cs is already derived twice and warns against a
// third derivation, so this layer never sees one.

import 'package:killer_engine/engine.dart';

/// A pixel corner in cell units. `(row, col)` maps to `(col * cs, row * cs)`.
typedef Lattice = (int row, int col);

/// One segment of a cage outline, in lattice coordinates.
///
/// Unit-length as emitted; [mergeRuns] produces longer ones spanning several
/// cells.
class PerimeterEdge {
  const PerimeterEdge(this.a, this.b);

  final Lattice a;
  final Lattice b;

  bool get isHorizontal => a.$1 == b.$1;

  /// Canonical form: `a` before `b` in (row, col) order.
  ///
  /// Lets an edge be compared without caring which way it was emitted, which
  /// is what makes one cage's `top` equal its neighbour's `bottom` in
  /// [dedupeEdges] (§1.4).
  PerimeterEdge get canonical {
    final aFirst = a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 <= b.$2);
    return aFirst ? this : PerimeterEdge(b, a);
  }

  @override
  bool operator ==(Object other) =>
      other is PerimeterEdge && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);

  @override
  String toString() => '(${a.$1},${a.$2})->(${b.$1},${b.$2})';
}

/// Every cell-edge of [cells] whose neighbour across it is NOT in [cells].
///
/// ⭐ TAKES ONLY THE CELL SET — NO [GridConfig], AND THAT IS NOT AN OVERSIGHT
/// (§1.2). A cell on the grid boundary has an out-of-grid neighbour, which is
/// simply absent from the set, so a boundary edge emits from the *same* test
/// that handles a neighbouring cage. Geometry is needed to PAINT the result,
/// never to DERIVE it. Do not "fix" the signature by passing a config it
/// cannot use.
///
/// Iterates a row-then-column-sorted copy so output order is stable regardless
/// of the caller's set ordering. `Cage.cells` is already in that order, but the
/// emitter must not depend on its caller having used a [Cage].
List<PerimeterEdge> perimeterOf(Set<Lattice> cells) {
  final edges = <PerimeterEdge>[];
  final ordered = cells.toList()
    ..sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2));

  for (final (r, c) in ordered) {
    if (!cells.contains((r - 1, c))) {
      edges.add(PerimeterEdge((r, c), (r, c + 1))); // top
    }
    if (!cells.contains((r, c + 1))) {
      edges.add(PerimeterEdge((r, c + 1), (r + 1, c + 1))); // right
    }
    if (!cells.contains((r + 1, c))) {
      edges.add(PerimeterEdge((r + 1, c), (r + 1, c + 1))); // bottom
    }
    if (!cells.contains((r, c - 1))) {
      edges.add(PerimeterEdge((r, c), (r + 1, c))); // left
    }
  }
  return edges;
}

/// How many edges of [edges] touch each lattice point.
Map<Lattice, int> vertexDegrees(List<PerimeterEdge> edges) {
  final degrees = <Lattice, int>{};
  for (final e in edges) {
    degrees[e.a] = (degrees[e.a] ?? 0) + 1;
    degrees[e.b] = (degrees[e.b] ?? 0) + 1;
  }
  return degrees;
}

/// [edges] split into connected components — one per closed loop.
///
/// ⚠️ COMPONENT COUNT, NOT DEGREE, IS THE TEST OF "ONE OUTLINE". A ring-shaped
/// cage has every vertex at degree 2 and is still TWO loops (outer rim plus the
/// hole's rim), so a degree check alone passes it.
List<List<PerimeterEdge>> loops(List<PerimeterEdge> edges) {
  final byVertex = <Lattice, List<int>>{};
  for (var i = 0; i < edges.length; i++) {
    byVertex.putIfAbsent(edges[i].a, () => []).add(i);
    byVertex.putIfAbsent(edges[i].b, () => []).add(i);
  }

  final seen = List<bool>.filled(edges.length, false);
  final out = <List<PerimeterEdge>>[];
  for (var i = 0; i < edges.length; i++) {
    if (seen[i]) continue;
    final component = <PerimeterEdge>[];
    final stack = <int>[i];
    seen[i] = true;
    while (stack.isNotEmpty) {
      final j = stack.removeLast();
      component.add(edges[j]);
      for (final v in [edges[j].a, edges[j].b]) {
        for (final k in byVertex[v]!) {
          if (!seen[k]) {
            seen[k] = true;
            stack.add(k);
          }
        }
      }
    }
    out.add(component);
  }
  return out;
}

/// Asserts that [edges] is one closed, hole-free, unpinched outline (§1.3).
///
/// THREE predicates, and all three are required because each of two real
/// malformed shapes is caught by exactly the one the other passes:
///
///  1. **Closure** — no odd-degree lattice point.
///  2. **No hole** — exactly one connected component. An 8-cell ring is closed
///     and unpinched, and is TWO loops; only this catches it.
///  3. **No pinch** — no degree-4 lattice point. Two diagonally-touching cells
///     are closed, and the loop count says 1 *wrongly* (the two squares meet at
///     one lattice point, so the edge graph is vertex-connected there); only
///     this catches them.
///
/// Runs PER CAGE on that cage's COMPLETE perimeter, before the boundary drop
/// and before dedupe — both of which destroy the completeness predicates 1 and
/// 2 are about (§1.4).
///
/// [cells] is diagnostic only: it names the offending cage in the message and
/// is never read as geometry.
void validatePerimeter(List<PerimeterEdge> edges, {Iterable<Lattice>? cells}) {
  final degrees = vertexDegrees(edges);
  final odd = <Lattice>[];
  final pinch = <Lattice>[];
  degrees.forEach((v, d) {
    if (d.isOdd) odd.add(v);
    if (d == 4) pinch.add(v);
  });

  if (odd.isEmpty && pinch.isEmpty && loops(edges).length == 1) return;

  // ⛔ StateError, NOT FormatException, and the lane is the point.
  //
  // `Cage`'s factory already threw FormatException at decode time on bad bytes,
  // so anything reaching here is a well-formed Cage object. What this tripwire
  // catches is a geometrically impossible cage — a ring, or a diagonal pair —
  // which can only arise from a future CagePartitioner change breaking an
  // internal guarantee its own code makes (`_neighbours` is strictly N/E/S/W;
  // holes need 8 cells against a max cage size of 5). That is "cannot happen
  // given the partitioner's contract", which is this repo's StateError lane
  // (CagePartitioner._pickSeed, PoolLoader.serve), not the bad-bytes lane.
  //
  // And it THROWS rather than rendering: a malformed cage paints a leaking
  // border — ink that starts and stops mid-side — which reads as a rendering
  // glitch rather than as the data defect it is.
  final where = cells == null ? '' : ' (cells: ${cells.toList()})';
  int cmp(Lattice x, Lattice y) =>
      x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2);

  if (odd.isNotEmpty) {
    odd.sort(cmp);
    throw StateError(
      'cage outline is not closed: odd-degree lattice point(s) $odd$where',
    );
  }
  if (pinch.isNotEmpty) {
    pinch.sort(cmp);
    throw StateError(
      'cage outline pinches: degree-4 lattice point(s) $pinch$where',
    );
  }
  throw StateError(
    'cage outline is not a single loop: ${loops(edges).length} '
    'components$where',
  );
}

/// Discards the edges of [edges] lying on the grid boundary — lattice row or
/// column `0` or [gridSize] (§1.4, resolution #5).
///
/// The board's outer border already delimits those cells, so a cage run there
/// would be a second stroke on the same pixels — and the two disagree at the
/// four corners, where the board border is rounded and a cage run is square.
///
/// ⚠️ THE CONSEQUENCE IS DELIBERATE AND IS NOT A BUG: a cage touching the grid
/// edge has an OPEN outline on that side, closed visually by the board border
/// rather than by its own ink. Which is exactly why this runs AFTER
/// [validatePerimeter] — closure is asserted on the true perimeter first.
///
/// Takes a plain [gridSize] rather than a [GridConfig] so it stays callable
/// without building one, and so it cannot quietly grow a second config read.
List<PerimeterEdge> dropGridBoundary(
  List<PerimeterEdge> edges,
  int gridSize,
) {
  bool onBoundary(PerimeterEdge e) {
    if (e.isHorizontal) {
      final row = e.a.$1;
      return row == 0 || row == gridSize;
    }
    final col = e.a.$2;
    return col == 0 || col == gridSize;
  }

  return [
    for (final e in edges)
      if (!onBoundary(e)) e,
  ];
}

/// Collapses coincident unit edges to ONE, on their [PerimeterEdge.canonical]
/// form (§1.4).
///
/// Two adjacent cages each emit the border between them, so a shared side
/// arrives twice; canonical form is what makes one cage's `top` compare equal
/// to its neighbour's `bottom`. Keeps the first occurrence of each — it does
/// not delete both copies.
///
/// ⚠️ The four segment forms [perimeterOf] emits happen to be row-then-col
/// ordered already, so `canonical` is an identity on emitted edges. It is NOT
/// on hand-built or reversed ones, and this must not come to depend on that
/// accident of the emitter.
List<PerimeterEdge> dedupeEdges(Iterable<PerimeterEdge> edges) {
  final seen = <PerimeterEdge>{};
  final out = <PerimeterEdge>[];
  for (final e in edges) {
    final c = e.canonical;
    if (seen.add(c)) out.add(c);
  }
  return out;
}

/// Joins collinear, end-to-end edges into maximal straight runs (§1.4).
///
/// ⚠️ NOT A MICRO-OPTIMISATION. A dash pattern restarts at the beginning of
/// every stroke, so N unit edges along one side give N independent dash
/// sequences and the dashes visibly re-phase at every cell boundary. Merging
/// makes one dash run flow along the whole side.
///
/// ⛔ RUN THIS AFTER [dedupeEdges], NEVER BEFORE. Merging duplicated unit edges
/// runs the interval arithmetic over each shared side twice and emits
/// overlapping garbage runs.
///
/// ⚠️ Merging is not guaranteed to reduce anything — a plus-pentomino is
/// 12 edges to 12 runs, because every side of a plus is a single unit edge with
/// nothing to join.
List<PerimeterEdge> mergeRuns(List<PerimeterEdge> edges) {
  final horizontal = <int, List<int>>{}; // lattice row -> start cols
  final vertical = <int, List<int>>{}; // lattice col -> start rows

  for (final raw in edges) {
    final e = raw.canonical;
    if (e.isHorizontal) {
      horizontal.putIfAbsent(e.a.$1, () => []).add(e.a.$2);
    } else {
      vertical.putIfAbsent(e.a.$2, () => []).add(e.a.$1);
    }
  }

  final merged = <PerimeterEdge>[];

  final hKeys = horizontal.keys.toList()..sort();
  for (final row in hKeys) {
    final starts = horizontal[row]!..sort();
    var runStart = starts.first;
    var runEnd = starts.first + 1;
    for (var i = 1; i < starts.length; i++) {
      if (starts[i] == runEnd) {
        runEnd = starts[i] + 1;
      } else {
        merged.add(PerimeterEdge((row, runStart), (row, runEnd)));
        runStart = starts[i];
        runEnd = starts[i] + 1;
      }
    }
    merged.add(PerimeterEdge((row, runStart), (row, runEnd)));
  }

  final vKeys = vertical.keys.toList()..sort();
  for (final col in vKeys) {
    final starts = vertical[col]!..sort();
    var runStart = starts.first;
    var runEnd = starts.first + 1;
    for (var i = 1; i < starts.length; i++) {
      if (starts[i] == runEnd) {
        runEnd = starts[i] + 1;
      } else {
        merged.add(PerimeterEdge((runStart, col), (runEnd, col)));
        runStart = starts[i];
        runEnd = starts[i] + 1;
      }
    }
    merged.add(PerimeterEdge((runStart, col), (runEnd, col)));
  }

  return merged;
}

/// The finished base outline for a whole puzzle: the full pipeline of §1.4.
///
/// ```
/// emit -> validate PER CAGE -> drop grid-boundary edges
///      -> dedupe GLOBALLY -> merge collinear runs
/// ```
///
/// ⛔ THE ORDER IS A SPEC CLAUSE, not an implementation detail. Validation is a
/// property of a cage's complete outline, and both the drop and the dedupe
/// destroy that completeness; and merging before deduping double-counts every
/// shared run.
///
/// ⭐ CAGES ARE IMMUTABLE FOR THE LIFE OF A GAME, so this is computed ONCE per
/// puzzle and handed to the painter as a finished list of runs — never per
/// paint (§1.5).
///
/// [config] is read for exactly one thing, `size`, which only the boundary drop
/// needs; every other stage is geometry-free.
///
/// ⚠️ THE OVERLAY OUTLINES OF §1.5 ARE NOT THIS FUNCTION. A selected or
/// conflicting cage runs the same pipeline for that ONE cage MINUS the dedupe,
/// deliberately, because an overlay's job is to overdraw the shared edges this
/// pass collapsed. That belongs with the painter it serves.
List<PerimeterEdge> cageOutlineRuns(GridConfig config, Iterable<Cage> cages) {
  final gridSize = config.size;
  final all = <PerimeterEdge>[];

  for (final cage in cages) {
    // One Set per cage: the emitter needs O(1) membership, and `Cage.cells` is
    // a List whose `contains` is linear.
    final cells = cage.cells.toSet();
    final edges = perimeterOf(cells);
    validatePerimeter(edges, cells: cage.cells);
    all.addAll(dropGridBoundary(edges, gridSize));
  }

  return mergeRuns(dedupeEdges(all));
}

/// The cell a cage's sum label is anchored in: `cage.cells.first` (§1.6).
///
/// ⭐ IT IS FREE FROM THE TYPE, AND THAT MATTERS MORE THAN THE SAVING.
/// `Cage`'s factory sorts its cells row-then-column and stores them
/// `List.unmodifiable`, so `cells.first` IS the min-row, then-min-col cell —
/// no scan, and no SECOND definition of the convention that could drift from
/// the one the engine already commits to.
///
/// ⚠️ THAT IS THE TOP-LEFT CELL IN READING ORDER, NOT THE LEFTMOST CELL. A
/// plus-pentomino's leftmost cell sits in the middle row; its label cell is the
/// one on the top row. The row comparison wins before the column is consulted.
///
/// ⭐ THE ANCHOR IS ALWAYS A PERIMETER CORNER, AND THIS IS PROVABLE RATHER THAN
/// OBSERVED: the cell has the minimum row over the whole cage, so no cage cell
/// sits at `row - 1` and [perimeterOf] always emits its TOP edge; and it has
/// the minimum column within that row, so no cage cell sits at `col - 1` and
/// the LEFT edge always emits. Both hold for ANY cell set, connected or not —
/// which is why the sum label and the border stroke contend for that corner by
/// construction, and why §2 reserves space for it in every cell.
Lattice labelCell(Cage cage) => cage.cells.first;
