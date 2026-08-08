// The cage perimeter pipeline — docs/CAGE_BOARD_DESIGN.md §6.1–§6.4.
//
// Headless: pure geometry over the real `Cage` type, no widgets, no binding.
// It runs under `flutter test` only because app/ is a Flutter package — the
// engine's `dart run --enable-asserts` rule is engine-scoped and does not
// apply here.
//
// Every counted number below comes from the spike (spike/cage_perimeter/),
// which is where §1 measured them.

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/board/cage_perimeter.dart';
import 'package:killer_engine/engine.dart';

/// Translates a shape, so a fixture can be placed away from the grid boundary.
List<Lattice> shift(List<Lattice> cells, int dr, int dc) =>
    [for (final (r, c) in cells) (r + dr, c + dc)];

// The spike's shapes, at the origin. §6.1 counts EMISSION, which runs before
// the boundary drop, so origin placement is harmless here — and the
// boundary-hugging L has to stay at the corner, since it is the case that
// proves an out-of-grid neighbour emits.
const domino = <Lattice>[(0, 0), (0, 1)];
const lTromino = <Lattice>[(0, 0), (1, 0), (1, 1)];
const tTetromino = <Lattice>[(0, 0), (0, 1), (0, 2), (1, 1)];
const sTetromino = <Lattice>[(0, 1), (0, 2), (1, 0), (1, 1)];
const plusPentomino = <Lattice>[(1, 0), (0, 1), (1, 1), (2, 1), (1, 2)];
const uPentomino = <Lattice>[(0, 0), (0, 2), (1, 0), (1, 1), (1, 2)];
const boundaryL = <Lattice>[(0, 0), (0, 1), (1, 0)];

/// A cage with a HOLE. Not producible by `CagePartitioner` — the smallest
/// orthogonally connected set enclosing an interior cell is 8 cells, against a
/// max cage size of 5 at 9x9 — but a legal `Cage` all the same (8 <= 9).
const ring = <Lattice>[
  (0, 0), (0, 1), (0, 2), //
  (1, 0), (1, 2), //
  (2, 0), (2, 1), (2, 2), //
];

/// Two diagonally-touching cells: DISCONNECTED, and a legal `Cage`.
const diagonalPair = <Lattice>[(0, 0), (1, 1)];

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // §6.1 — EMISSION
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.1 perimeter emission', () {
    const expected = <String, (List<Lattice>, int)>{
      'domino': (domino, 6),
      'L-tromino': (lTromino, 8),
      'T-tetromino': (tTetromino, 10),
      'S-tetromino': (sTetromino, 10),
      'plus-pentomino': (plusPentomino, 12),
      'U-pentomino (concave notch)': (uPentomino, 12),
      // ⛔ REQUIRED, NOT OPTIONAL: this is the one shape that proves an
      // out-of-grid neighbour emits an edge — the reason the emitter needs no
      // GridConfig (§1.2).
      'boundary-hugging L at the grid corner': (boundaryL, 8),
    };

    expected.forEach((name, spec) {
      final (cells, count) = spec;
      test('$name emits $count edges', () {
        expect(perimeterOf(cells.toSet()).length, count);
      });
    });

    test('emission order is stable regardless of the caller set ordering', () {
      final forwards = perimeterOf(uPentomino.toSet());
      final backwards = perimeterOf(uPentomino.reversed.toSet());
      expect(backwards, forwards);
    });

    test('a translated shape emits the same count', () {
      // Emission is translation-invariant: it asks only about membership.
      expect(perimeterOf(shift(lTromino, 4, 4).toSet()).length, 8);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.2 — THE THREE PREDICATES, EACH PROVED NECESSARY
  //
  // ⛔ A test that only checks good shapes pass is worthless here: it would
  // pass with any predicate deleted. Each case below asserts that the OTHER
  // TWO predicates accept the shape, so the failure can only be attributed to
  // the one under test.
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.2 validity predicates', () {
    test('every well-formed shape validates (the control)', () {
      for (final cells in [
        domino,
        lTromino,
        tTetromino,
        sTetromino,
        plusPentomino,
        uPentomino,
        boundaryL,
      ]) {
        expect(() => validatePerimeter(perimeterOf(cells.toSet())),
            returnsNormally);
      }
    });

    test('the 8-cell ring: closure and pinch PASS, the loop count catches it',
        () {
      final edges = perimeterOf(ring.toSet());
      final degrees = vertexDegrees(edges);

      expect(degrees.values.where((d) => d.isOdd), isEmpty,
          reason: 'closure passes the ring — every vertex is degree 2');
      expect(degrees.values.where((d) => d == 4), isEmpty,
          reason: 'the pinch test passes the ring too');
      expect(loops(edges).length, 2,
          reason: 'outer rim plus the hole rim — ONLY this catches it');

      expect(
        () => validatePerimeter(edges, cells: ring),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('not a single loop'))),
      );
    });

    test('the diagonal pair: closure and loop count PASS, the pinch catches it',
        () {
      final edges = perimeterOf(diagonalPair.toSet());
      final degrees = vertexDegrees(edges);

      expect(degrees.values.where((d) => d.isOdd), isEmpty,
          reason: 'closure passes two separate squares');
      expect(loops(edges).length, 1,
          reason: 'the loop count says 1 WRONGLY — the two squares meet at one '
              'lattice point, so the edge graph is vertex-connected there');
      expect(degrees[(1, 1)], 4,
          reason: 'the shared corner is degree 4 — ONLY this catches it');

      expect(
        () => validatePerimeter(edges, cells: diagonalPair),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('pinches'))),
      );
    });

    test('a hand-broken edge list: loop count and pinch PASS, closure catches it',
        () {
      // Drop one edge from a perfectly good domino.
      final edges = perimeterOf(domino.toSet())..removeAt(0);
      final degrees = vertexDegrees(edges);

      expect(loops(edges).length, 1,
          reason: 'the surviving edges are still one connected path');
      expect(degrees.values.where((d) => d == 4), isEmpty,
          reason: 'and nothing pinches');
      expect(degrees.values.where((d) => d.isOdd).length, 2,
          reason: 'the two loose ends — ONLY closure catches this');

      expect(
        () => validatePerimeter(edges, cells: domino),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('not closed'))),
      );
    });

    test('the offending cells are named in the message', () {
      expect(
        () => validatePerimeter(perimeterOf(ring.toSet()), cells: ring),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('(0, 0)'))),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.3 — DEDUPE
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.3 dedupe', () {
    // Two column cages sharing a 3-cell border on lattice column 4, placed away
    // from the grid boundary so nothing here is entangled with the drop.
    final leftColumn = shift(const [(0, 0), (1, 0), (2, 0)], 3, 3);
    final rightColumn = shift(const [(0, 0), (1, 0), (2, 0)], 3, 4);

    test("one cage's right side IS its neighbour's left side, canonically", () {
      final left = perimeterOf(leftColumn.toSet());
      final right = perimeterOf(rightColumn.toSet());

      const shared = PerimeterEdge((3, 4), (4, 4));
      expect(left.map((e) => e.canonical), contains(shared.canonical));
      expect(right.map((e) => e.canonical), contains(shared.canonical));
    });

    test('the shared edges appear ONCE after dedupe', () {
      final all = [
        ...perimeterOf(leftColumn.toSet()),
        ...perimeterOf(rightColumn.toSet()),
      ];
      expect(all.length, 16, reason: '8 edges each, the border emitted twice');

      final deduped = dedupeEdges(all);
      expect(deduped.length, 13, reason: '3 coincident border edges collapse');
      expect(deduped.toSet().length, deduped.length,
          reason: 'and dedupe keeps ONE copy of each, never zero');

      for (var row = 3; row < 6; row++) {
        expect(
          deduped.where((e) => e == PerimeterEdge((row, 4), (row + 1, 4))),
          hasLength(1),
        );
      }
    });

    test('dedupe is on the canonical form, not the emitted orientation', () {
      const forwards = PerimeterEdge((3, 4), (4, 4));
      const backwards = PerimeterEdge((4, 4), (3, 4));
      expect(dedupeEdges([forwards, backwards]), hasLength(1));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §6.4 — MERGE, THE BOUNDARY DROP, AND THE ORDER
  // ══════════════════════════════════════════════════════════════════════════
  group('§6.4 merge', () {
    // ⛔ TWO THINGS ABOUT THE COUNTS BELOW, BOTH OF WHICH LOOK LIKE BUGS IF
    // "CORRECTED":
    //
    //  1. THEY ARE THE SPIKE'S PER-SHAPE MEASUREMENTS, AND THESE TESTS CALL
    //     mergeRuns DIRECTLY RATHER THAN GOING THROUGH cageOutlineRuns. The
    //     production composer dedupes GLOBALLY and then merges GLOBALLY, so
    //     collinear edges of DIFFERENT cages join into one run and the totals
    //     are correct but uncounted. Routing these through the composer to
    //     "tidy" them changes the numbers for a reason that reads as a merge
    //     bug. It is not one.
    //
    //  2. THE SHAPES ARE SHIFTED AWAY FROM THE GRID BOUNDARY. The spike ran
    //     before the boundary drop existed and placed its fixtures at the
    //     origin (§1.4), so a merge test at row 0 sees fewer edges — again for
    //     a reason that looks exactly like a merge bug.
    test('L-tromino merges 8 -> 6', () {
      final edges = perimeterOf(shift(lTromino, 3, 3).toSet());
      expect(edges.length, 8);
      expect(mergeRuns(edges).length, 6);
    });

    test('T-tetromino merges 10 -> 8', () {
      final edges = perimeterOf(shift(tTetromino, 3, 3).toSet());
      expect(edges.length, 10);
      expect(mergeRuns(edges).length, 8);
    });

    test('plus-pentomino does NOT merge: 12 -> 12', () {
      // Pins that merging is not assumed to reduce. Every side of a plus is a
      // single unit edge, with nothing to join.
      final edges = perimeterOf(shift(plusPentomino, 3, 3).toSet());
      expect(edges.length, 12);
      expect(mergeRuns(edges).length, 12);
    });

    test('a merged run spans the cells it covers', () {
      final edges = perimeterOf(shift(const [(0, 0), (1, 0), (2, 0)], 3, 3)
          .toSet());
      expect(mergeRuns(edges), contains(const PerimeterEdge((3, 3), (6, 3))));
    });
  });

  group('§6.4 boundary drop', () {
    test('a corner cage loses exactly its row-0 and column-0 edges', () {
      final edges = perimeterOf(boundaryL.toSet());
      expect(edges.length, 8);

      final kept = dropGridBoundary(edges, 9);
      expect(kept, hasLength(4));
      expect(
        kept.toSet(),
        {
          const PerimeterEdge((0, 2), (1, 2)),
          const PerimeterEdge((1, 1), (1, 2)),
          const PerimeterEdge((1, 1), (2, 1)),
          const PerimeterEdge((2, 0), (2, 1)),
        },
        reason: 'the four edges on lattice row 0 / column 0 are gone, the rest '
            'are untouched',
      );
    });

    test('the far boundary drops too — lattice row n and column n', () {
      // A domino in the BOTTOM-RIGHT corner of a 9x9: its outer edges lie on
      // lattice row 9 and column 9, not row/column 0.
      final edges = perimeterOf(<Lattice>{(8, 7), (8, 8)});
      expect(edges.length, 6);

      final kept = dropGridBoundary(edges, 9);
      expect(kept.toSet(), {
        const PerimeterEdge((8, 7), (8, 8)),
        const PerimeterEdge((8, 8), (8, 9)),
        const PerimeterEdge((8, 7), (9, 7)),
      });
    });

    test('a cage away from the boundary keeps every edge', () {
      final edges = perimeterOf(shift(lTromino, 3, 3).toSet());
      expect(dropGridBoundary(edges, 9), edges);
    });

    test('closed BEFORE the drop, deliberately OPEN after it', () {
      // This pairing is the whole reason the drop runs after validation: the
      // geometry is PROVEN closed before the renderer is allowed to leave a
      // side to the board border.
      final edges = perimeterOf(boundaryL.toSet());
      expect(() => validatePerimeter(edges), returnsNormally);

      final kept = dropGridBoundary(edges, 9);
      final odd = vertexDegrees(kept).values.where((d) => d.isOdd);
      expect(odd, isNotEmpty, reason: 'open on the dropped sides, by design');
    });
  });

  group('§6.4 the pipeline ORDER is a spec clause', () {
    final leftColumn = shift(const [(0, 0), (1, 0), (2, 0)], 3, 3);
    final rightColumn = shift(const [(0, 0), (1, 0), (2, 0)], 3, 4);
    final both = [
      ...perimeterOf(leftColumn.toSet()),
      ...perimeterOf(rightColumn.toSet()),
    ];

    test('merge-before-dedupe yields a different, WRONG count', () {
      // Correct order: the 3 coincident border edges collapse, then column 4
      // merges into one clean run.
      expect(mergeRuns(dedupeEdges(both)), hasLength(5));

      // Wrong order: the interval arithmetic runs over the duplicated border
      // edges and emits overlapping garbage runs on lattice column 4, which a
      // later dedupe cannot repair because they are all distinct edges.
      expect(dedupeEdges(mergeRuns(both)), hasLength(8));
    });

    test('drop-before-validate makes a boundary-touching cage fail closure', () {
      final edges = perimeterOf(boundaryL.toSet());

      // The spec order: validate the complete perimeter, THEN drop.
      expect(() => validatePerimeter(edges), returnsNormally);

      // Reversed: the drop deletes the outer edges, and a correct cage is
      // rejected as unclosed.
      expect(
        () => validatePerimeter(dropGridBoundary(edges, 9), cells: boundaryL),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('not closed'))),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // §1.6 — THE LABEL CELL
  // ══════════════════════════════════════════════════════════════════════════
  group('labelCell', () {
    final config = GridConfig.classic9();
    Cage cage(List<Lattice> cells, int sum) => Cage(config, cells, sum);

    test('is the min-row, then-min-col cell', () {
      expect(labelCell(cage(domino, 5)), (0, 0));
      expect(labelCell(cage(lTromino, 15)), (0, 0));
      expect(labelCell(cage(shift(lTromino, 3, 3), 15)), (3, 3));
    });

    test('is NOT simply the leftmost cell — the ROW comparison wins first', () {
      // ⛔ THE CASE THAT PROVES THE SORT CONTRACT RATHER THAN A HAPPY PATH.
      // The plus-pentomino's leftmost cell is (1,0), in column 0; its label
      // cell is (0,1), which is in column 1. A "leftmost cell" implementation
      // passes every other case in this group and fails this one.
      expect(plusPentomino.map((c) => c.$2).reduce((a, b) => a < b ? a : b), 0,
          reason: 'the shape really does reach column 0 …');
      expect(labelCell(cage(plusPentomino, 25)), (0, 1),
          reason: '… and the label cell is still the top-row one');

      // Same shape of trap: the S-tetromino reaches column 0 at (1,0).
      expect(labelCell(cage(sTetromino, 20)), (0, 1));
    });

    test('is independent of the order the cage was constructed with', () {
      // Cage's factory sorts, so this is the type's guarantee, not luck.
      final forwards = cage(plusPentomino, 25);
      final backwards = cage(plusPentomino.reversed.toList(), 25);
      expect(labelCell(backwards), labelCell(forwards));
      expect(labelCell(backwards), (0, 1));
    });

    test('its top and left edges are ALWAYS emitted — the corner property', () {
      // §1.6's proof, exercised on every shape: min row => nothing above it, so
      // the top edge emits; min col within that row => nothing left of it, so
      // the left edge emits. Holds for any cell set, connected or not — the
      // ring and the diagonal pair are in here deliberately.
      final shapes = <String, List<Lattice>>{
        'domino': domino,
        'L-tromino': lTromino,
        'T-tetromino': tTetromino,
        'S-tetromino': sTetromino,
        'plus-pentomino': plusPentomino,
        'U-pentomino': uPentomino,
        'boundary-hugging L': boundaryL,
        'ring (malformed)': ring,
        'diagonal pair (malformed)': diagonalPair,
      };

      shapes.forEach((name, cells) {
        final (r, c) = cells
            .reduce((a, b) => (a.$1 != b.$1 ? a.$1 < b.$1 : a.$2 < b.$2) ? a : b);
        final edges = perimeterOf(cells.toSet());
        expect(edges, contains(PerimeterEdge((r, c), (r, c + 1))),
            reason: '$name: the top edge of its label cell must emit');
        expect(edges, contains(PerimeterEdge((r, c), (r + 1, c))),
            reason: '$name: the left edge of its label cell must emit');
      });
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // The composer — the whole pipeline over real `Cage` objects.
  // ══════════════════════════════════════════════════════════════════════════
  group('cageOutlineRuns', () {
    final config = GridConfig.classic9();

    Cage cageAt(List<Lattice> cells, int sum) => Cage(config, cells, sum);

    test('two adjacent cages: deduped globally, then merged globally', () {
      final runs = cageOutlineRuns(config, [
        cageAt(shift(const [(0, 0), (1, 0), (2, 0)], 3, 3), 15),
        cageAt(shift(const [(0, 0), (1, 0), (2, 0)], 3, 4), 12),
      ]);
      expect(runs, hasLength(5));

      // The shared side survives exactly once, as one full-height run.
      expect(runs.where((e) => e == const PerimeterEdge((3, 4), (6, 4))),
          hasLength(1));
    });

    test('a boundary-touching cage validates, then loses its boundary runs', () {
      final runs = cageOutlineRuns(config, [cageAt(boundaryL, 12)]);
      expect(runs, hasLength(4),
          reason: 'nothing merges: each survivor is alone in its lattice '
              'row/column group');
      for (final e in runs) {
        if (e.isHorizontal) {
          expect(e.a.$1, isNot(anyOf(0, 9)));
        } else {
          expect(e.a.$2, isNot(anyOf(0, 9)));
        }
      }
    });

    test('the tripwire fires through the composer on a malformed cage', () {
      // `Cage` accepts this: it validates count, bounds, uniqueness and sum
      // range, never connectivity. The tripwire is what stands between that
      // weaker contract and a leaking border.
      expect(
        () => cageOutlineRuns(config, [cageAt(diagonalPair, 9)]),
        throwsA(isA<StateError>()),
      );
    });

    test('geometry is read from the config, so 6x6 drops at n = 6', () {
      final six = GridConfig.six();
      final runs = cageOutlineRuns(six, [
        Cage(six, const [(4, 4), (5, 4), (5, 5)], 12),
      ]);
      // Lattice row 6 and column 6 are the 6x6 boundary — on a 9x9 they would
      // be interior and these edges would have survived.
      for (final e in runs) {
        if (e.isHorizontal) {
          expect(e.a.$1, isNot(6));
        } else {
          expect(e.a.$2, isNot(6));
        }
      }
      expect(runs, isNotEmpty);
    });
  });
}
