import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

/// Structural properties that must hold for ANY box shape. Run against both
/// grid sizes — these catch geometry that only works for one of them.
void structuralGroup(String label, GridConfig Function() make) {
  group('region enumeration — structural ($label)', () {
    late GridConfig cfg;
    setUp(() => cfg = make());

    test('regions() has 3 * size entries (rows + cols + boxes)', () {
      expect(cfg.regions().length, 3 * cfg.size);
    });

    test('rows()/cols()/boxes() each have size entries', () {
      expect(cfg.rows().length, cfg.size);
      expect(cfg.cols().length, cfg.size);
      expect(cfg.boxes().length, cfg.size);
    });

    test('every region holds exactly size cells', () {
      for (final region in cfg.regions()) {
        expect(region.length, cfg.size);
      }
    });

    test('every region holds distinct cells', () {
      for (final region in cfg.regions()) {
        expect(region.toSet().length, cfg.size);
      }
    });

    test('regions() covers every cell in the grid', () {
      final seen = <(int, int)>{};
      for (final region in cfg.regions()) {
        seen.addAll(region);
      }
      expect(seen.length, cfg.totalCells);
    });

    test('every cell appears in exactly 3 regions', () {
      final counts = <(int, int), int>{};
      for (final region in cfg.regions()) {
        for (final cell in region) {
          counts[cell] = (counts[cell] ?? 0) + 1;
        }
      }
      expect(counts.length, cfg.totalCells);
      for (final entry in counts.entries) {
        expect(entry.value, 3, reason: 'cell ${entry.key}');
      }
    });

    test('regions() is rows, then cols, then boxes, in that order', () {
      final all = cfg.regions();
      expect(all.sublist(0, cfg.size), cfg.rows());
      expect(all.sublist(cfg.size, 2 * cfg.size), cfg.cols());
      expect(all.sublist(2 * cfg.size), cfg.boxes());
    });

    test('boxCount equals size', () => expect(cfg.boxCount, cfg.size));

    test('cellsInBox(boxIndex(r,c)) contains (r,c) for every cell', () {
      for (var r = 0; r < cfg.size; r++) {
        for (var c = 0; c < cfg.size; c++) {
          expect(cfg.cellsInBox(cfg.boxIndex(r, c)), contains((r, c)),
              reason: 'round-trip failed for ($r,$c)');
        }
      }
    });

    test('cellsInRow(r) is row r, left to right', () {
      for (var r = 0; r < cfg.size; r++) {
        expect(cfg.cellsInRow(r), [for (var c = 0; c < cfg.size; c++) (r, c)]);
      }
    });

    test('cellsInCol(c) is column c, top to bottom', () {
      for (var c = 0; c < cfg.size; c++) {
        expect(cfg.cellsInCol(c), [for (var r = 0; r < cfg.size; r++) (r, c)]);
      }
    });

    test('regionSum equals the sum of digits', () {
      expect(cfg.regionSum, cfg.digits.reduce((a, b) => a + b));
    });

    test('cellsInBox spans boxRows rows and boxCols cols', () {
      for (var b = 0; b < cfg.boxCount; b++) {
        final cells = cfg.cellsInBox(b);
        expect(cells.map((cell) => cell.$1).toSet().length, cfg.boxRows);
        expect(cells.map((cell) => cell.$2).toSet().length, cfg.boxCols);
      }
    });
  });
}

void main() {
  structuralGroup('6x6', GridConfig.six);
  structuralGroup('9x9', GridConfig.classic9);

  group('GridConfig.six (6x6, 2x3 boxes)', () {
    late GridConfig cfg;
    setUp(() => cfg = GridConfig.six());

    test('size is 6', () => expect(cfg.size, 6));
    test('digits are 1..6', () => expect(cfg.digits, [1, 2, 3, 4, 5, 6]));
    test('totalCells is 36', () => expect(cfg.totalCells, 36));
    test('regionSum is 21', () => expect(cfg.regionSum, 21));
    test('boxesPerRow is 2', () => expect(cfg.boxesPerRow, 2));
    test('boxRows/boxCols', () {
      expect(cfg.boxRows, 2);
      expect(cfg.boxCols, 3);
    });

    group('boxIndex', () {
      // Box layout for 6x6 with 2-row × 3-col boxes:
      // +-------+-------+
      // | 0 0 0 | 1 1 1 |  rows 0-1
      // +-------+-------+
      // | 2 2 2 | 3 3 3 |  rows 2-3
      // +-------+-------+
      // | 4 4 4 | 5 5 5 |  rows 4-5
      // +-------+-------+
      test('top-left corner (0,0) → box 0', () => expect(cfg.boxIndex(0, 0), 0));
      test('top-right corner (0,5) → box 1', () => expect(cfg.boxIndex(0, 5), 1));
      test('within first box (1,2) → box 0', () => expect(cfg.boxIndex(1, 2), 0));
      test('box boundary col (0,3) → box 1', () => expect(cfg.boxIndex(0, 3), 1));
      test('box boundary row (2,0) → box 2', () => expect(cfg.boxIndex(2, 0), 2));
      test('box boundary row+col (2,3) → box 3', () => expect(cfg.boxIndex(2, 3), 3));
      test('(4,0) → box 4', () => expect(cfg.boxIndex(4, 0), 4));
      test('bottom-right corner (5,5) → box 5', () => expect(cfg.boxIndex(5, 5), 5));
    });

    group('boxOriginRow / boxOriginCol', () {
      test('(0,0) → origin (0,0)', () {
        expect(cfg.boxOriginRow(0, 0), 0);
        expect(cfg.boxOriginCol(0, 0), 0);
      });
      test('(1,2) → origin (0,0)', () {
        expect(cfg.boxOriginRow(1, 2), 0);
        expect(cfg.boxOriginCol(1, 2), 0);
      });
      test('(2,3) → origin (2,3)', () {
        expect(cfg.boxOriginRow(2, 3), 2);
        expect(cfg.boxOriginCol(2, 3), 3);
      });
      test('(5,5) → origin (4,3)', () {
        expect(cfg.boxOriginRow(5, 5), 4);
        expect(cfg.boxOriginCol(5, 5), 3);
      });
    });

    group('boxOriginRowOf / boxOriginColOf (index → origin)', () {
      test('box 0 → (0,0)', () {
        expect(cfg.boxOriginRowOf(0), 0);
        expect(cfg.boxOriginColOf(0), 0);
      });
      // Box 1 is to the RIGHT of box 0, not below it — a row/col swap in the
      // inverse would put it at (2,0) and this catches that.
      test('box 1 → (0,3)', () {
        expect(cfg.boxOriginRowOf(1), 0);
        expect(cfg.boxOriginColOf(1), 3);
      });
      test('box 3 → (2,3)', () {
        expect(cfg.boxOriginRowOf(3), 2);
        expect(cfg.boxOriginColOf(3), 3);
      });
      test('box 5 → (4,3)', () {
        expect(cfg.boxOriginRowOf(5), 4);
        expect(cfg.boxOriginColOf(5), 3);
      });
    });

    group('exact region membership', () {
      test('cellsInRow(0)', () {
        expect(cfg.cellsInRow(0),
            [(0, 0), (0, 1), (0, 2), (0, 3), (0, 4), (0, 5)]);
      });
      test('cellsInCol(0)', () {
        expect(cfg.cellsInCol(0),
            [(0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (5, 0)]);
      });
      // Box 3 spans rows 2-3 × cols 3-5. Swapping boxRows/boxCols anywhere in
      // the box math yields rows 2-4 × cols 3-4 and fails here.
      test('cellsInBox(3)', () {
        expect(cfg.cellsInBox(3),
            [(2, 3), (2, 4), (2, 5), (3, 3), (3, 4), (3, 5)]);
      });
      test('cellsInBox(0)', () {
        expect(cfg.cellsInBox(0),
            [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1), (1, 2)]);
      });
    });
  });

  group('GridConfig.classic9 (9x9, 3x3 boxes)', () {
    late GridConfig cfg;
    setUp(() => cfg = GridConfig.classic9());

    test('size is 9', () => expect(cfg.size, 9));
    test('digits are 1..9',
        () => expect(cfg.digits, [1, 2, 3, 4, 5, 6, 7, 8, 9]));
    test('totalCells is 81', () => expect(cfg.totalCells, 81));
    test('regionSum is 45', () => expect(cfg.regionSum, 45));
    test('boxesPerRow is 3', () => expect(cfg.boxesPerRow, 3));
    test('boxRows/boxCols', () {
      expect(cfg.boxRows, 3);
      expect(cfg.boxCols, 3);
    });

    group('boxIndex', () {
      test('top-left corner (0,0) → box 0', () => expect(cfg.boxIndex(0, 0), 0));
      test('top-right corner (0,8) → box 2', () => expect(cfg.boxIndex(0, 8), 2));
      test('center (4,4) → box 4', () => expect(cfg.boxIndex(4, 4), 4));
      test('bottom-left corner (8,0) → box 6', () => expect(cfg.boxIndex(8, 0), 6));
      test('bottom-right corner (8,8) → box 8', () => expect(cfg.boxIndex(8, 8), 8));
      test('within box (2,2) → box 0', () => expect(cfg.boxIndex(2, 2), 0));
      test('box boundary (3,3) → box 4', () => expect(cfg.boxIndex(3, 3), 4));
      test('(6,6) → box 8', () => expect(cfg.boxIndex(6, 6), 8));
    });

    group('boxOriginRow / boxOriginCol', () {
      test('(0,0) → origin (0,0)', () {
        expect(cfg.boxOriginRow(0, 0), 0);
        expect(cfg.boxOriginCol(0, 0), 0);
      });
      test('(4,4) → origin (3,3)', () {
        expect(cfg.boxOriginRow(4, 4), 3);
        expect(cfg.boxOriginCol(4, 4), 3);
      });
      test('(8,8) → origin (6,6)', () {
        expect(cfg.boxOriginRow(8, 8), 6);
        expect(cfg.boxOriginCol(8, 8), 6);
      });
      test('(2,7) → origin (0,6)', () {
        expect(cfg.boxOriginRow(2, 7), 0);
        expect(cfg.boxOriginCol(2, 7), 6);
      });
    });

    group('boxOriginRowOf / boxOriginColOf (index → origin)', () {
      test('box 0 → (0,0)', () {
        expect(cfg.boxOriginRowOf(0), 0);
        expect(cfg.boxOriginColOf(0), 0);
      });
      test('box 2 → (0,6)', () {
        expect(cfg.boxOriginRowOf(2), 0);
        expect(cfg.boxOriginColOf(2), 6);
      });
      test('box 4 → (3,3)', () {
        expect(cfg.boxOriginRowOf(4), 3);
        expect(cfg.boxOriginColOf(4), 3);
      });
      test('box 6 → (6,0)', () {
        expect(cfg.boxOriginRowOf(6), 6);
        expect(cfg.boxOriginColOf(6), 0);
      });
      test('box 8 → (6,6)', () {
        expect(cfg.boxOriginRowOf(8), 6);
        expect(cfg.boxOriginColOf(8), 6);
      });
    });

    group('exact region membership', () {
      test('cellsInRow(0)', () {
        expect(cfg.cellsInRow(0), [
          (0, 0), (0, 1), (0, 2), (0, 3), (0, 4),
          (0, 5), (0, 6), (0, 7), (0, 8),
        ]);
      });
      test('cellsInCol(8)', () {
        expect(cfg.cellsInCol(8), [
          (0, 8), (1, 8), (2, 8), (3, 8), (4, 8),
          (5, 8), (6, 8), (7, 8), (8, 8),
        ]);
      });
      // Box 4 is the centre 3x3 — rows 3-5 × cols 3-5.
      test('cellsInBox(4)', () {
        expect(cfg.cellsInBox(4), [
          (3, 3), (3, 4), (3, 5),
          (4, 3), (4, 4), (4, 5),
          (5, 3), (5, 4), (5, 5),
        ]);
      });
      // Box 2 is top-RIGHT; box 6 is bottom-LEFT. Together they pin the
      // orientation of the index → origin math.
      test('cellsInBox(2)', () {
        expect(cfg.cellsInBox(2), [
          (0, 6), (0, 7), (0, 8),
          (1, 6), (1, 7), (1, 8),
          (2, 6), (2, 7), (2, 8),
        ]);
      });
      test('cellsInBox(6)', () {
        expect(cfg.cellsInBox(6), [
          (6, 0), (6, 1), (6, 2),
          (7, 0), (7, 1), (7, 2),
          (8, 0), (8, 1), (8, 2),
        ]);
      });
    });
  });

  group('returned region lists are unmodifiable', () {
    test('cellsInRow', () {
      expect(() => GridConfig.six().cellsInRow(0).add((0, 0)),
          throwsUnsupportedError);
    });
    test('regions', () {
      expect(() => GridConfig.six().regions().add([]), throwsUnsupportedError);
    });
  });

  group('equality and hashCode', () {
    test('classic9 == GridConfig(3,3)', () {
      expect(GridConfig.classic9(), equals(GridConfig(3, 3)));
    });
    test('six == GridConfig(2,3)', () {
      expect(GridConfig.six(), equals(GridConfig(2, 3)));
    });
    test('classic9 != six', () {
      expect(GridConfig.classic9(), isNot(equals(GridConfig.six())));
    });
    test('equal configs have equal hashCodes', () {
      expect(GridConfig.classic9().hashCode, GridConfig(3, 3).hashCode);
    });
  });

  group('toString', () {
    test('classic9',
        () => expect(GridConfig.classic9().toString(), 'GridConfig(9x9, box=3x3)'));
    test('six',
        () => expect(GridConfig.six().toString(), 'GridConfig(6x6, box=2x3)'));
  });
}
