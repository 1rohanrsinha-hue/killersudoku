// THROWAWAY SPIKE — cage perimeter derivation.
//
// De-risks the algorithm the Killer cage board needs before the board design
// doc is written. Nothing here is production code, nothing imports it, and it
// writes only under spike/cage_perimeter/out/.
//
// Run:  dart pub get && dart run --enable-asserts cage_perimeter_spike.dart
//
// Coordinate convention is the render recon's, unchanged:
//   cell (row, col) occupies Rect.fromLTWH(col * cs, row * cs, cs, cs)
//   origin top-left, row = y, col = x.
// A LATTICE POINT (row, col) is therefore the pixel corner (col * cs, row * cs).
//
// No dart:math anywhere in the algorithm — the emitter, the merge and the
// loop trace are all deterministic. The one Random in this file is the seeded
// one CagePartitioner requires for the realistic-corpus check, and its seed is
// a literal.

import 'dart:io';
import 'dart:math' show Random;

import 'package:killer_engine/engine.dart';

// ═════════════════════════════════════════════════════════════════════════════
// The algorithm
// ═════════════════════════════════════════════════════════════════════════════

/// A pixel corner in cell units. `(row, col)` maps to `(col * cs, row * cs)`.
typedef Lattice = (int row, int col);

/// One unit-length segment of a cage outline, in lattice coordinates.
class PerimeterEdge {
  const PerimeterEdge(this.a, this.b);

  final Lattice a;
  final Lattice b;

  bool get isHorizontal => a.$1 == b.$1;

  /// Canonical form: `a` before `b` in (row, col) order. Lets edges be
  /// compared and de-duplicated without caring which way they were emitted.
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
/// ⭐ TAKES ONLY THE CELL SET — no GridConfig, and that is not an oversight.
/// A cell on the grid boundary has an out-of-grid neighbour, which is simply
/// absent from the set, so the boundary edge emits for free by the same test
/// that handles a neighbouring cage. Geometry is needed to PAINT the result
/// (cellSize) but not to DERIVE it.
List<PerimeterEdge> perimeterOf(Set<Lattice> cells) {
  final edges = <PerimeterEdge>[];
  // Iterating a sorted copy keeps output order stable regardless of the
  // caller's set ordering — the spike diffs its own output between runs.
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

/// How many emitted edges touch each lattice point.
Map<Lattice, int> vertexDegrees(List<PerimeterEdge> edges) {
  final degrees = <Lattice, int>{};
  for (final e in edges) {
    degrees[e.a] = (degrees[e.a] ?? 0) + 1;
    degrees[e.b] = (degrees[e.b] ?? 0) + 1;
  }
  return degrees;
}

/// The edge set split into connected components — one per closed loop.
///
/// ⚠️ COMPONENT COUNT, NOT DEGREE, IS THE TEST OF "ONE OUTLINE". A ring-shaped
/// cage has every vertex at degree 2 and is still TWO loops (outer rim + the
/// hole's rim), so a degree check alone would pass it.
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

/// Collapses collinear, end-to-end edges into maximal straight runs.
///
/// A dash pattern restarts at the start of every stroke, so drawing 12 unit
/// edges gives 12 independent dash sequences and the dashes visibly re-phase
/// at each cell boundary. Merging first makes one dash run flow along a whole
/// side.
List<PerimeterEdge> mergeRuns(List<PerimeterEdge> edges) {
  // Horizontal edges keyed by lattice row; vertical by lattice column.
  final horizontal = <int, List<int>>{}; // row -> start cols
  final vertical = <int, List<int>>{}; // col -> start rows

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

/// The cell a cage's sum label belongs in: first in reading order.
///
/// ⭐ FREE FROM THE TYPE — `Cage`'s constructor sorts `cells` by row then
/// column and stores them unmodifiable, so `cells.first` IS the min-row,
/// then-min-col cell. No scan, and no second definition of the convention.
Lattice labelCell(Cage cage) => cage.cells.first;

// ═════════════════════════════════════════════════════════════════════════════
// Checks
// ═════════════════════════════════════════════════════════════════════════════

class PerimeterReport {
  PerimeterReport({
    required this.name,
    required this.cells,
    required this.edges,
    required this.merged,
    required this.loopCount,
    required this.oddVertices,
    required this.pinchVertices,
  });

  final String name;
  final Set<Lattice> cells;
  final List<PerimeterEdge> edges;
  final List<PerimeterEdge> merged;
  final int loopCount;
  final List<Lattice> oddVertices;
  final List<Lattice> pinchVertices;

  bool get isClosed => oddVertices.isEmpty;
  bool get isSingleOutline => loopCount == 1;
  bool get ok => isClosed && isSingleOutline && pinchVertices.isEmpty;
}

PerimeterReport analyse(String name, Set<Lattice> cells) {
  final edges = perimeterOf(cells);
  final degrees = vertexDegrees(edges);
  final odd = <Lattice>[];
  final pinch = <Lattice>[];
  degrees.forEach((v, d) {
    if (d.isOdd) odd.add(v);
    if (d == 4) pinch.add(v);
  });
  int cmp(Lattice x, Lattice y) =>
      x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2);
  odd.sort(cmp);
  pinch.sort(cmp);

  return PerimeterReport(
    name: name,
    cells: cells,
    edges: edges,
    merged: mergeRuns(edges),
    loopCount: loops(edges).length,
    oddVertices: odd,
    pinchVertices: pinch,
  );
}

// ═════════════════════════════════════════════════════════════════════════════
// ASCII rendering
// ═════════════════════════════════════════════════════════════════════════════

/// Two characters per cell horizontally so vertical edges have somewhere to go.
String ascii(Set<Lattice> cells, {String fill = '##'}) {
  final edges = perimeterOf(cells).map((e) => e.canonical).toSet();
  var minR = 1 << 30, maxR = -(1 << 30), minC = 1 << 30, maxC = -(1 << 30);
  for (final (r, c) in cells) {
    if (r < minR) minR = r;
    if (r > maxR) maxR = r;
    if (c < minC) minC = c;
    if (c > maxC) maxC = c;
  }

  bool hasH(int r, int c) =>
      edges.contains(PerimeterEdge((r, c), (r, c + 1)).canonical);
  bool hasV(int r, int c) =>
      edges.contains(PerimeterEdge((r, c), (r + 1, c)).canonical);

  final buf = StringBuffer();
  for (var r = minR; r <= maxR + 1; r++) {
    // Horizontal-edge row.
    for (var c = minC; c <= maxC + 1; c++) {
      buf.write('+');
      if (c <= maxC) buf.write(hasH(r, c) ? '--' : '  ');
    }
    buf.writeln();
    if (r > maxR) break;
    // Cell row.
    for (var c = minC; c <= maxC + 1; c++) {
      buf.write(hasV(r, c) ? '|' : ' ');
      if (c <= maxC) buf.write(cells.contains((r, c)) ? fill : '  ');
    }
    buf.writeln();
  }
  return buf.toString();
}

// ═════════════════════════════════════════════════════════════════════════════
// SVG rendering
// ═════════════════════════════════════════════════════════════════════════════

const double _cs = 48; // cell size in px
const double _stroke = 2.5; // cage border stroke width
const double _labelInset = 3; // px in from the reserved corner

String svgFor(
  GridConfig config,
  List<(Cage, String)> cages, {
  required String title,
  bool merge = true,
  bool showLabels = true,
}) {
  final n = config.size;
  final w = n * _cs;
  final buf = StringBuffer()
    ..writeln(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${w + 40}" '
      'height="${w + 60}" viewBox="-20 -40 ${w + 40} ${w + 60}">',
    )
    ..writeln('<style>'
        'text{font-family:-apple-system,Helvetica,sans-serif}'
        '.sum{font-size:11px;font-weight:700;fill:#1A1A2E}'
        '.ttl{font-size:14px;font-weight:700;fill:#1A1A2E}'
        '</style>')
    ..writeln('<rect x="-20" y="-40" width="${w + 40}" height="${w + 60}" '
        'fill="#FFFFFF"/>')
    ..writeln('<text class="ttl" x="0" y="-18">$title</text>');

  // Cage cell tints, painted first so everything else sits over them.
  const tints = ['#D4E4FF', '#FFE7C2', '#D8F5D0', '#F3D6F0', '#FFF3B0'];
  for (var i = 0; i < cages.length; i++) {
    for (final (r, c) in cages[i].$1.cells) {
      buf.writeln('<rect x="${c * _cs}" y="${r * _cs}" width="$_cs" '
          'height="$_cs" fill="${tints[i % tints.length]}"/>');
    }
  }

  // The plain-grid substrate: thin cell lines, thick box lines. Same
  // _lineWeight predicate the render recon documented.
  for (var i = 0; i <= n; i++) {
    final thickCol = i == 0 || i == n || i % config.boxCols == 0;
    final thickRow = i == 0 || i == n || i % config.boxRows == 0;
    buf
      ..writeln('<line x1="${i * _cs}" y1="0" x2="${i * _cs}" y2="$w" '
          'stroke="${thickCol ? '#000000' : '#BBBBBB'}" '
          'stroke-width="${thickCol ? 2 : 1}"/>')
      ..writeln('<line x1="0" y1="${i * _cs}" x2="$w" y2="${i * _cs}" '
          'stroke="${thickRow ? '#000000' : '#BBBBBB'}" '
          'stroke-width="${thickRow ? 2 : 1}"/>');
  }

  // Cage perimeters, dashed.
  for (final (cage, _) in cages) {
    final cells = cage.cells.toSet();
    final edges = merge ? mergeRuns(perimeterOf(cells)) : perimeterOf(cells);
    for (final e in edges) {
      buf.writeln('<line x1="${e.a.$2 * _cs}" y1="${e.a.$1 * _cs}" '
          'x2="${e.b.$2 * _cs}" y2="${e.b.$1 * _cs}" '
          'stroke="#C2185B" stroke-width="$_stroke" '
          'stroke-dasharray="6 4" stroke-linecap="butt"/>');
    }
  }

  if (showLabels) {
    for (final (cage, label) in cages) {
      final (lr, lc) = labelCell(cage);
      buf.writeln('<text class="sum" x="${lc * _cs + _labelInset + 1}" '
          'y="${lr * _cs + _labelInset + 10}">$label</text>');
    }
  }

  buf.writeln('</svg>');
  return buf.toString();
}

// ═════════════════════════════════════════════════════════════════════════════
// Fixtures
// ═════════════════════════════════════════════════════════════════════════════

/// A box-shifted Latin square — a valid solved grid, built without touching
/// SolvedGridBuilder (which is deliberately not exported; see CLAUDE.md's
/// classic-solver containment seam 3). Deterministic, no RNG.
Board latinSquare(GridConfig config) {
  final b = Board.empty(config);
  final n = config.size;
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      final shift = (r ~/ config.boxRows) + (r % config.boxRows) * config.boxCols;
      b.setValue(r, c, ((c + shift) % n) + 1);
    }
  }
  return b;
}

/// Sum of a cell group under [solution] — mirrors CagePartitioner._sumOf.
int sumOf(List<Lattice> cells, Board solution) =>
    cells.fold(0, (a, cell) => a + solution.valueAt(cell.$1, cell.$2));

Cage cageFrom(GridConfig config, List<Lattice> cells, Board solution) =>
    Cage(config, cells, sumOf(cells, solution));

// ═════════════════════════════════════════════════════════════════════════════
// Main
// ═════════════════════════════════════════════════════════════════════════════

void main() {
  final config = GridConfig.classic9();
  final solution = latinSquare(config);
  final outDir = Directory('out')..createSync(recursive: true);

  print('═══ CAGE PERIMETER SPIKE ═══');
  print('grid: $config   cellSize: $_cs px   stroke: $_stroke px\n');

  // ── 1. Hand-built shapes, including the adversarial ones ─────────────────
  final shapes = <String, List<Lattice>>{
    'domino (2, straight)': [(0, 0), (0, 1)],
    'L-tromino (3)': [(0, 0), (1, 0), (1, 1)],
    'T-tetromino (4)': [(0, 0), (0, 1), (0, 2), (1, 1)],
    'plus-pentomino (5)': [(1, 0), (0, 1), (1, 1), (2, 1), (1, 2)],
    'U-pentomino (5, concave notch)': [
      (0, 0),
      (0, 2),
      (1, 0),
      (1, 1),
      (1, 2),
    ],
    'S-tetromino (4)': [(0, 1), (0, 2), (1, 0), (1, 1)],
    'boundary-hugging L (3, at grid corner)': [(0, 0), (0, 1), (1, 0)],
  };

  final reports = <PerimeterReport>[];
  for (final entry in shapes.entries) {
    final cells = entry.value.toSet();
    final rep = analyse(entry.key, cells);
    reports.add(rep);
    print('── ${entry.key}');
    print(ascii(cells));
    print('  edges raw: ${rep.edges.length}   merged runs: ${rep.merged.length}'
        '   loops: ${rep.loopCount}');
    print('  closed (no odd-degree vertex): ${rep.isClosed}'
        '   single outline: ${rep.isSingleOutline}'
        '   pinch vertices: ${rep.pinchVertices.length}');
    if (!rep.ok) print('  ⚠️  ${rep.name} FAILS the single-closed-outline test');
    print('');
  }

  // ── 2. Two cages sharing a long border ───────────────────────────────────
  final leftCol = <Lattice>[(0, 0), (1, 0), (2, 0)];
  final rightCol = <Lattice>[(0, 1), (1, 1), (2, 1)];
  final shared = analyse('shared border — left column', leftCol.toSet());
  final shared2 = analyse('shared border — right column', rightCol.toSet());
  print('── two cages sharing a 3-cell border');
  print('  left : ${shared.edges.length} raw -> ${shared.merged.length} runs, '
      'loops ${shared.loopCount}, closed ${shared.isClosed}');
  print('  right: ${shared2.edges.length} raw -> ${shared2.merged.length} runs, '
      'loops ${shared2.loopCount}, closed ${shared2.isClosed}');
  print('  ⚠️  the shared border is emitted TWICE — once by each cage — as two');
  print('      coincident strokes on lattice column 1.\n');

  // ── 3. THE ADVERSARIAL CASES: not producible by CagePartitioner ──────────
  print('── adversarial: an 8-cell ring (a HOLE)');
  final ring = <Lattice>{
    (0, 0), (0, 1), (0, 2),
    (1, 0), (1, 2),
    (2, 0), (2, 1), (2, 2),
  };
  final ringRep = analyse('8-cell ring', ring);
  print(ascii(ring));
  print('  edges raw: ${ringRep.edges.length}   loops: ${ringRep.loopCount}'
      '   closed: ${ringRep.isClosed}   single outline: '
      '${ringRep.isSingleOutline}   pinch: ${ringRep.pinchVertices.length}');
  print('  ⚠️  EVERY vertex is degree 2 and it is STILL two loops — outer rim');
  print('      plus the hole. A degree-only check passes this shape;');
  print('      only the LOOP COUNT catches it.\n');

  print('── adversarial: two diagonally-touching cells (DISCONNECTED)');
  final diag = <Lattice>{(0, 0), (1, 1)};
  final diagRep = analyse('diagonal pair', diag);
  print(ascii(diag));
  print('  edges raw: ${diagRep.edges.length}   loops: ${diagRep.loopCount}'
      '   closed: ${diagRep.isClosed}   single outline: '
      '${diagRep.isSingleOutline}   pinch: ${diagRep.pinchVertices.length}'
      ' at ${diagRep.pinchVertices}');
  print('  ⚠️  Cage() ACCEPTS this — it validates count, bounds, uniqueness and');
  print('      sum range, never connectivity.');
  print('  ⛔ AND THE LOOP COUNT SAYS 1, WRONGLY: the two squares meet at one');
  print('      lattice point, so the edge graph is vertex-connected there.');
  print('      ONLY the degree-4 PINCH test catches this shape. The ring and');
  print('      the diagonal pair are each caught by the check the other passes,');
  print('      which is why BOTH are needed.\n');

  // ── 4. Realistic corpus: every cage of real partitioned grids ────────────
  print('── realistic corpus: CagePartitioner output');
  var cageCount = 0;
  var failures = 0;
  var pinches = 0;
  var rawTotal = 0;
  var mergedTotal = 0;
  final sizeHistogram = <int, int>{};

  for (final difficulty in [
    Difficulty.easy,
    Difficulty.medium,
    Difficulty.hard,
  ]) {
    for (var seed = 1; seed <= 40; seed++) {
      final profile = CageSizeProfile.forDifficulty(difficulty, config);
      final cages = const CagePartitioner()
          .partition(config, solution, profile, Random(seed));
      if (cages == null) continue;
      for (final cage in cages) {
        cageCount++;
        sizeHistogram[cage.size] = (sizeHistogram[cage.size] ?? 0) + 1;
        final rep = analyse('c', cage.cells.toSet());
        rawTotal += rep.edges.length;
        mergedTotal += rep.merged.length;
        if (rep.pinchVertices.isNotEmpty) pinches++;
        if (!rep.ok) {
          failures++;
          if (failures <= 3) {
            print('  ⚠️  FAILING CAGE: ${cage.cells}  loops=${rep.loopCount} '
                'odd=${rep.oddVertices.length} pinch=${rep.pinchVertices.length}');
          }
        }
      }
    }
  }
  final sizes = sizeHistogram.keys.toList()..sort();
  print('  cages analysed: $cageCount');
  print('  size histogram: ${{for (final s in sizes) s: sizeHistogram[s]}}');
  print('  single closed outline: ${cageCount - failures}/$cageCount');
  print('  pinch vertices anywhere: $pinches');
  print('  edges: $rawTotal raw -> $mergedTotal merged runs '
      '(${(100 * (1 - mergedTotal / rawTotal)).toStringAsFixed(1)}% fewer)\n');

  // ── 5. The label corner ──────────────────────────────────────────────────
  print('── label corner check (is cells.first\'s top-left always a corner?)');
  var labelOk = 0;
  var labelTotal = 0;
  for (final entry in shapes.entries) {
    final cells = entry.value.toSet();
    final cage = cageFrom(config, entry.value, solution);
    final (lr, lc) = labelCell(cage);
    final topOnPerimeter = !cells.contains((lr - 1, lc));
    final leftOnPerimeter = !cells.contains((lr, lc - 1));
    labelTotal++;
    if (topOnPerimeter && leftOnPerimeter) labelOk++;
    print('  ${entry.key.padRight(38)} label cell ($lr,$lc)  '
        'top-edge ${topOnPerimeter ? 'YES' : 'no '}  '
        'left-edge ${leftOnPerimeter ? 'YES' : 'no '}');
  }
  print('  both edges on the perimeter: $labelOk/$labelTotal\n');

  // ── 6. SVG artifacts ─────────────────────────────────────────────────────
  final gallery = <(Cage, String)>[
    (cageFrom(config, [(0, 0), (0, 1), (1, 1), (2, 1), (2, 0)], solution), 'A'),
    (cageFrom(config, [(0, 2), (0, 3), (1, 2), (1, 3)], solution), 'B'),
    (cageFrom(config, [(3, 0), (4, 0), (5, 0), (5, 1)], solution), 'C'),
    (cageFrom(config, [(2, 2), (3, 2), (3, 3), (3, 4), (2, 4)], solution), 'D'),
    (cageFrom(config, [(6, 6), (6, 7), (6, 8), (7, 8), (8, 8)], solution), 'E'),
  ];
  File('${outDir.path}/gallery_merged.svg').writeAsStringSync(
    svgFor(config, gallery, title: 'cage perimeters — MERGED runs (dashes flow)'),
  );
  File('${outDir.path}/gallery_unmerged.svg').writeAsStringSync(
    svgFor(config, gallery,
        title: 'cage perimeters — UNMERGED (dash re-phases every cell)',
        merge: false),
  );

  final realCages = const CagePartitioner().partition(
    config,
    solution,
    CageSizeProfile.forDifficulty(Difficulty.medium, config),
    Random(7),
  );
  if (realCages != null) {
    File('${outDir.path}/real_partition.svg').writeAsStringSync(
      svgFor(
        config,
        [for (final c in realCages) (c, '${c.sum}')],
        title: 'a REAL CagePartitioner partition (medium, seed 7)',
      ),
    );
  }
  print('SVGs written to ${outDir.absolute.path}');
}
