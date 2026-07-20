import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

const _solved9 = [
  5, 3, 4, 6, 7, 8, 9, 1, 2,
  6, 7, 2, 1, 9, 5, 3, 4, 8,
  1, 9, 8, 3, 4, 2, 5, 6, 7,
  8, 5, 9, 7, 6, 1, 4, 2, 3,
  4, 2, 6, 8, 5, 3, 7, 9, 1,
  7, 1, 3, 9, 2, 4, 8, 5, 6,
  9, 6, 1, 5, 3, 7, 2, 8, 4,
  2, 8, 7, 4, 1, 9, 6, 3, 5,
  3, 4, 5, 2, 8, 6, 1, 7, 9,
];

/// Full partition: each row cut into [chunk]-wide horizontal cages. Every cage
/// lies entirely within one row, so cage mates are always row peers too — which
/// makes this the fixture where unitPeersOf and Board.peersOf coincide.
List<Cage> _rowChunkCages(GridConfig cfg, List<int> solved, int chunk) {
  final cages = <Cage>[];
  for (int r = 0; r < cfg.size; r++) {
    for (int c0 = 0; c0 < cfg.size; c0 += chunk) {
      final cells = [for (int c = c0; c < c0 + chunk; c++) (r, c)];
      final sum = cells.fold(
        0,
        (a, cell) => a + solved[cell.$1 * cfg.size + cell.$2],
      );
      cages.add(Cage(cfg, cells, sum));
    }
  }
  return cages;
}

KillerPuzzle _puzzle6() {
  final cfg = GridConfig.six();
  return KillerPuzzle(
    config: cfg,
    cages: _rowChunkCages(cfg, _solved6, 3),
    board: Board.empty(cfg),
  );
}

KillerPuzzle _puzzle9() {
  final cfg = GridConfig.classic9();
  return KillerPuzzle(
    config: cfg,
    cages: _rowChunkCages(cfg, _solved9, 3),
    board: Board.empty(cfg),
  );
}

/// A 9×9 puzzle with a single L-shaped cage straddling a box boundary:
/// (2,2) is in box 0, (3,3) is in box 4, and they share no row or column.
/// Most cells here are uncaged.
KillerPuzzle _boxCrossingPuzzle() {
  final cfg = GridConfig.classic9();
  return KillerPuzzle(
    config: cfg,
    cages: [Cage(cfg, [(2, 2), (2, 3), (3, 3)], 12)],
    board: Board.empty(cfg),
  );
}

void main() {
  group('Unit value semantics', () {
    test('equality is kind + index', () {
      final a = Unit(UnitKind.row, 3, [(3, 0), (3, 1)]);
      final b = Unit(UnitKind.row, 3, [(3, 0), (3, 1)]);
      final c = Unit(UnitKind.column, 3, [(0, 3), (1, 3)]);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });

    test('size, contains and toString', () {
      final u = Unit(UnitKind.cage, 2, [(0, 0), (0, 1)]);
      expect(u.size, 2);
      expect(u.contains(0, 1), isTrue);
      expect(u.contains(4, 4), isFalse);
      expect(u.toString(), 'cage[2]');
    });

    test('cells are unmodifiable', () {
      final u = Unit(UnitKind.box, 0, [(0, 0)]);
      expect(() => u.cells.add((1, 1)), throwsUnsupportedError);
    });
  });

  group('allUnits', () {
    test('6×6: 3*6 geometric units + 12 cages = 30', () {
      final p = _puzzle6();
      expect(p.allUnits.length, 3 * p.config.size + p.cages.length);
      expect(p.allUnits.length, 30);
    });

    test('9×9: 3*9 geometric units + 27 cages = 54', () {
      final p = _puzzle9();
      expect(p.allUnits.length, 3 * p.config.size + p.cages.length);
      expect(p.allUnits.length, 54);
    });

    test('ordering is rows, then columns, then boxes, then cages', () {
      final p = _puzzle6();
      final size = p.config.size;
      final kinds = p.allUnits.map((u) => u.kind).toList();
      expect(kinds.sublist(0, size), everyElement(UnitKind.row));
      expect(kinds.sublist(size, 2 * size), everyElement(UnitKind.column));
      expect(kinds.sublist(2 * size, 3 * size), everyElement(UnitKind.box));
      expect(kinds.sublist(3 * size), everyElement(UnitKind.cage));
    });

    test('every unit holds distinct cells', () {
      for (final p in [_puzzle6(), _puzzle9()]) {
        for (final unit in p.allUnits) {
          expect(unit.cells.toSet().length, unit.size, reason: '$unit');
        }
      }
    });

    test('geometric units match GridConfig regions exactly', () {
      final p = _puzzle9();
      final cfg = p.config;
      for (final unit in p.allUnits) {
        switch (unit.kind) {
          case UnitKind.row:
            expect(unit.cells, cfg.cellsInRow(unit.index), reason: '$unit');
          case UnitKind.column:
            expect(unit.cells, cfg.cellsInCol(unit.index), reason: '$unit');
          case UnitKind.box:
            expect(unit.cells, cfg.cellsInBox(unit.index), reason: '$unit');
          case UnitKind.cage:
            break;
        }
      }
    });

    test('cage units match the cages list by index', () {
      final p = _puzzle9();
      final cageUnits =
          p.allUnits.where((u) => u.kind == UnitKind.cage).toList();
      expect(cageUnits.length, p.cages.length);
      for (final unit in cageUnits) {
        expect(unit.cells, p.cages[unit.index].cells, reason: '$unit');
      }
    });

    test('geometric units are size cells; cage units need not be', () {
      final p = _puzzle9();
      for (final unit in p.allUnits) {
        if (unit.kind == UnitKind.cage) {
          expect(unit.size, 3);
        } else {
          expect(unit.size, p.config.size, reason: '$unit');
        }
      }
    });

    test('allUnits is unmodifiable', () {
      final p = _puzzle6();
      expect(() => p.allUnits.add(Unit(UnitKind.row, 0, [])),
          throwsUnsupportedError);
    });
  });

  group('unitsOf', () {
    test('a caged cell belongs to exactly 4 units: row, col, box, cage', () {
      final p = _puzzle9();
      final units = p.unitsOf(0, 0);
      expect(units.length, 4);
      expect(units.map((u) => u.kind).toSet(), {
        UnitKind.row,
        UnitKind.column,
        UnitKind.box,
        UnitKind.cage,
      });
    });

    test('unitsOf(0,0) returns exactly ITS row, column, box and cage', () {
      final p = _puzzle9();
      final units = p.unitsOf(0, 0);
      final byKind = {for (final u in units) u.kind: u};
      expect(byKind[UnitKind.row]!.index, 0);
      expect(byKind[UnitKind.column]!.index, 0);
      expect(byKind[UnitKind.box]!.index, p.config.boxIndex(0, 0));
      expect(byKind[UnitKind.cage]!.cells, p.cageOf(0, 0)!.cells);
    });

    test('a mid-grid cell resolves to its own row/col/box, not another', () {
      final p = _puzzle9();
      final byKind = {for (final u in p.unitsOf(5, 7)) u.kind: u};
      expect(byKind[UnitKind.row]!.index, 5);
      expect(byKind[UnitKind.column]!.index, 7);
      expect(byKind[UnitKind.box]!.index, p.config.boxIndex(5, 7)); // box 5
      expect(byKind[UnitKind.box]!.cells, contains((5, 7)));
    });

    test('an uncaged cell belongs to exactly 3 units', () {
      final p = _boxCrossingPuzzle();
      expect(p.cageOf(8, 8), isNull);
      final units = p.unitsOf(8, 8);
      expect(units.length, 3);
      expect(units.any((u) => u.kind == UnitKind.cage), isFalse);
    });

    test('every unit returned actually contains the cell', () {
      final p = _puzzle6();
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          for (final unit in p.unitsOf(r, c)) {
            expect(unit.contains(r, c), isTrue, reason: '($r,$c) in $unit');
          }
        }
      }
    });

    test('unitsOf agrees with allUnits — no unit is missed', () {
      final p = _puzzle6();
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          final expected =
              p.allUnits.where((u) => u.contains(r, c)).toSet();
          expect(p.unitsOf(r, c).toSet(), expected, reason: '($r,$c)');
        }
      }
    });

    test('the cage unit agrees with cageOf — one membership source', () {
      final p = _puzzle9();
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          final cageUnits =
              p.unitsOf(r, c).where((u) => u.kind == UnitKind.cage);
          expect(cageUnits.single.cells, p.cageOf(r, c)!.cells,
              reason: '($r,$c)');
        }
      }
    });

    test('returned list is unmodifiable', () {
      final p = _puzzle6();
      expect(() => p.unitsOf(0, 0).add(Unit(UnitKind.row, 0, [])),
          throwsUnsupportedError);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // unitPeersOf is the KILLER-AWARE peer set; Board.peersOf is the CLASSIC one.
  // These tests pin the difference. If unitPeersOf ever merely equals
  // Board.peersOf on a puzzle with a box-crossing cage, cage constraints are
  // being silently dropped — CLAUDE.md invariant #1.
  // ─────────────────────────────────────────────────────────────────────────
  group('unitPeersOf vs Board.peersOf', () {
    test('strictly larger when a cage mate is not a classic peer', () {
      final p = _boxCrossingPuzzle();
      final classic = p.board.peersOf(2, 2);
      final killer = p.unitPeersOf(2, 2);

      expect(killer.containsAll(classic), isTrue,
          reason: 'killer peers must include every classic peer');
      expect(killer.length, greaterThan(classic.length));
      expect(classic.contains((3, 3)), isFalse,
          reason: '(3,3) shares no row/col/box with (2,2)');
      expect(killer.contains((3, 3)), isTrue,
          reason: '(3,3) is a cage mate and must be a killer peer');
    });

    test('exact count: 20 classic peers + 1 extra cage mate = 21', () {
      final p = _boxCrossingPuzzle();
      expect(p.board.peersOf(2, 2).length, 20);
      expect(p.unitPeersOf(2, 2).length, 21);
    });

    test('coincide for an uncaged cell', () {
      final p = _boxCrossingPuzzle();
      expect(p.unitPeersOf(8, 8), p.board.peersOf(8, 8));
    });

    test('coincide when every cage lies within a single row', () {
      // Row-chunk cages make every cage mate a row peer too, so the killer
      // peer set adds nothing. This is the control for the test above.
      final p = _puzzle9();
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          expect(p.unitPeersOf(r, c), p.board.peersOf(r, c),
              reason: '($r,$c)');
        }
      }
    });

    test('never contains the cell itself', () {
      final p = _boxCrossingPuzzle();
      expect(p.unitPeersOf(2, 2).contains((2, 2)), isFalse);
      expect(p.unitPeersOf(0, 0).contains((0, 0)), isFalse);
    });

    test('is the union of the cells of unitsOf, minus self', () {
      final p = _boxCrossingPuzzle();
      for (final (r, c) in [(2, 2), (3, 3), (0, 0), (8, 8)]) {
        final expected = <(int, int)>{};
        for (final unit in p.unitsOf(r, c)) {
          expected.addAll(unit.cells);
        }
        expected.remove((r, c));
        expect(p.unitPeersOf(r, c), expected, reason: '($r,$c)');
      }
    });

    test('is symmetric', () {
      final p = _boxCrossingPuzzle();
      expect(p.unitPeersOf(2, 2).contains((3, 3)), isTrue);
      expect(p.unitPeersOf(3, 3).contains((2, 2)), isTrue);
    });

    test('6×6 uncaged baseline is still 12', () {
      final cfg = GridConfig.six();
      final p = KillerPuzzle(
        config: cfg,
        cages: const [],
        board: Board.empty(cfg),
      );
      expect(p.unitPeersOf(0, 0).length, 12);
      expect(p.unitsOf(0, 0).length, 3);
    });

    test('returned set is unmodifiable', () {
      final p = _puzzle6();
      expect(() => p.unitPeersOf(0, 0).add((5, 5)), throwsUnsupportedError);
    });
  });
}
