import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RegionSum is the pure primitive behind the Rule of 45 (SOLVER_DESIGN.md §2
// rungs 3 and 5). Given a region (a set of cells) with a known target sum, it
// finds the single cell whose value the sum forces:
//
//   INNIE  one region cell is not covered by any fully-contained cage and is
//          still empty → its value = target − (contained cage sums) −
//          (placed values of other uncovered cells)
//   OUTIE  one cage spills a single cell OUTSIDE the region, every region cell
//          is otherwise accounted for → the outside cell = (contained sums +
//          the straddling cage's sum) − target
//
// CONTAINMENT is the load-bearing query and is tested hardest: a cage counts
// toward the region ONLY if every one of its cells lies in the region
// (`cage.cells.every(region.contains)`). A straddling cage — one cell in, one
// out — must be excluded. This is why the Rule of 45 cannot ride the flat unit
// list: a plain cell-set cannot answer "which CAGES fall wholly inside".
//
// ⚠️ 6×6 arithmetic is RE-DERIVED, never transferred from 9×9: region sum is
// 21 (not 45) and boxes are 2×3 (not 3×3). Every 6×6 fixture below is computed
// from scratch.
// ═══════════════════════════════════════════════════════════════════════════

const _rs = RegionSum();

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

Set<(int, int)> _row(GridConfig cfg, int r) => cfg.cellsInRow(r).toSet();
Set<(int, int)> _col(GridConfig cfg, int c) => cfg.cellsInCol(c).toSet();
Set<(int, int)> _box(GridConfig cfg, int b) => cfg.cellsInBox(b).toSet();

Board _board(GridConfig cfg, [Map<(int, int), int> values = const {}]) {
  final b = Board.empty(cfg);
  values.forEach((cell, v) => b.setValue(cell.$1, cell.$2, v));
  return b;
}

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // CONTAINMENT — the query the whole rung stands on. Exercised with a cage
  // wholly inside a region (counts), one that straddles the boundary (must
  // NOT count), and one entirely outside (must not count).
  // ═════════════════════════════════════════════════════════════════════════
  group('containedCages — 9x9', () {
    test('a cage entirely inside the region is contained', () {
      final inside = Cage(_nine, [(0, 0), (0, 1)], 3);
      expect(_rs.containedCages([inside], _row(_nine, 0)), [inside]);
    });

    test('a cage straddling the boundary is NOT contained', () {
      // (0,8) is in row 0, (1,8) is not — one cell out is enough to exclude it.
      final straddle = Cage(_nine, [(0, 8), (1, 8)], 13);
      expect(_rs.containedCages([straddle], _row(_nine, 0)), isEmpty);
    });

    test('a cage entirely outside the region is NOT contained', () {
      final outside = Cage(_nine, [(2, 0), (2, 1)], 3);
      expect(_rs.containedCages([outside], _row(_nine, 0)), isEmpty);
    });

    test('a mixed bag keeps only the fully-inside cage', () {
      final inside = Cage(_nine, [(0, 0), (0, 1)], 3);
      final straddle = Cage(_nine, [(0, 8), (1, 8)], 13);
      final outside = Cage(_nine, [(2, 0), (2, 1)], 3);
      expect(_rs.containedCages([inside, straddle, outside], _row(_nine, 0)),
          [inside]);
    });
  });

  group('containedCages — 6x6 box (2x3 geometry)', () {
    // Box 0 on 6x6 is rows 0-1 × cols 0-2. A horizontal triple across its top
    // is fully inside; a vertical pair crossing into row 2 (box 2) straddles.
    test('a horizontal triple across the top of the box is contained', () {
      final inside = Cage(_six, [(0, 0), (0, 1), (0, 2)], 6);
      expect(_rs.containedCages([inside], _box(_six, 0)), [inside]);
    });

    test('a pair crossing the 2-row box boundary straddles and is excluded', () {
      // (1,2) is in box 0 (rows 0-1); (2,2) is in box 2 (rows 2-3).
      final straddle = Cage(_six, [(1, 2), (2, 2)], 5);
      expect(_six.boxIndex(1, 2), isNot(_six.boxIndex(2, 2)),
          reason: 'the pair really does cross a box boundary');
      expect(_rs.containedCages([straddle], _box(_six, 0)), isEmpty);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // INNIE — 9x9 (region sum 45).
  // ═════════════════════════════════════════════════════════════════════════
  group('innie — 9x9', () {
    // Row 0 taken as 1..9. Cages cover cells 0-7, sum 3+7+11+15 = 36, leaving
    // (0,8) as the innie: 45 − 36 = 9.
    List<Cage> rowCages() => [
          Cage(_nine, [(0, 0), (0, 1)], 3),
          Cage(_nine, [(0, 2), (0, 3)], 7),
          Cage(_nine, [(0, 4), (0, 5)], 11),
          Cage(_nine, [(0, 6), (0, 7)], 15),
        ];

    test('one uncovered cell is deduced from the region sum', () {
      final d = _rs.innie(rowCages(), _board(_nine), _row(_nine, 0), 45);
      expect(d, isNotNull);
      expect(d!.cell, (0, 8));
      expect(d.value, 9);
      expect(d.kind, RegionDeductionKind.innie);
    });

    test('a straddling cage is ignored — its sum is NOT subtracted', () {
      // Adding a straddler over (0,8)/(1,8) must not change the innie: (0,8)
      // is still the one uncovered cell, and the straddler contributes nothing.
      final cages = [...rowCages(), Cage(_nine, [(0, 8), (1, 8)], 13)];
      final d = _rs.innie(cages, _board(_nine), _row(_nine, 0), 45);
      expect(d!.cell, (0, 8));
      expect(d.value, 9);
    });

    test('placed cells outside contained cages count toward the known sum', () {
      // One cage {(0,0),(0,1)} = 3; cells 2-7 placed as 3,4,5,6,7,8 (sum 33);
      // (0,8) empty. Innie = 45 − 3 − 33 = 9.
      final cages = [Cage(_nine, [(0, 0), (0, 1)], 3)];
      final board = _board(_nine, {
        (0, 2): 3, (0, 3): 4, (0, 4): 5,
        (0, 5): 6, (0, 6): 7, (0, 7): 8,
      });
      final d = _rs.innie(cages, board, _row(_nine, 0), 45);
      expect(d!.cell, (0, 8));
      expect(d.value, 9);
    });

    test('box region: 3×3 containment, innie from the box sum', () {
      // Box 0 = 1..9 in reading order. Cages cover 8 cells, sum 6+15+15 = 36,
      // leaving (2,2): 45 − 36 = 9.
      final cages = [
        Cage(_nine, [(0, 0), (0, 1), (0, 2)], 6),
        Cage(_nine, [(1, 0), (1, 1), (1, 2)], 15),
        Cage(_nine, [(2, 0), (2, 1)], 15),
      ];
      final d = _rs.innie(cages, _board(_nine), _box(_nine, 0), 45);
      expect(d!.cell, (2, 2));
      expect(d.value, 9);
    });

    test('column region: innie down a column', () {
      // Column 0 taken as 1..9; cages cover rows 0-7, sum 36, innie (8,0) = 9.
      final cages = [
        Cage(_nine, [(0, 0), (1, 0)], 3),
        Cage(_nine, [(2, 0), (3, 0)], 7),
        Cage(_nine, [(4, 0), (5, 0)], 11),
        Cage(_nine, [(6, 0), (7, 0)], 15),
      ];
      final d = _rs.innie(cages, _board(_nine), _col(_nine, 0), 45);
      expect(d!.cell, (8, 0));
      expect(d.value, 9);
    });

    test('two uncovered cells → no innie', () {
      final cages = [
        Cage(_nine, [(0, 0), (0, 1)], 3),
        Cage(_nine, [(0, 2), (0, 3)], 7),
        Cage(_nine, [(0, 4), (0, 5)], 11),
        Cage(_nine, [(0, 6)], 7),
      ]; // covers 0-6; (0,7) and (0,8) both uncovered
      expect(_rs.innie(cages, _board(_nine), _row(_nine, 0), 45), isNull);
    });

    test('zero uncovered cells → no innie', () {
      final cages = [
        Cage(_nine, [(0, 0), (0, 1), (0, 2)], 6),
        Cage(_nine, [(0, 3), (0, 4), (0, 5)], 15),
        Cage(_nine, [(0, 6), (0, 7), (0, 8)], 24),
      ]; // covers all of row 0
      expect(_rs.innie(cages, _board(_nine), _row(_nine, 0), 45), isNull);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // INNIE — 6x6 (region sum 21, boxes 2×3). Arithmetic re-derived.
  // ═════════════════════════════════════════════════════════════════════════
  group('innie — 6x6', () {
    test('row: one uncovered cell from region sum 21', () {
      // Row 0 as 1..6. Cages {(0,0),(0,1)}=3 and {(0,2),(0,3),(0,4)}=12 cover
      // cells 0-4 (sum 15); innie (0,5) = 21 − 15 = 6.
      final cages = [
        Cage(_six, [(0, 0), (0, 1)], 3),
        Cage(_six, [(0, 2), (0, 3), (0, 4)], 12),
      ];
      final d = _rs.innie(cages, _board(_six), _row(_six, 0), 21);
      expect(d!.cell, (0, 5));
      expect(d.value, 6);
      expect(d.kind, RegionDeductionKind.innie);
    });

    test('box (2×3): innie from the box sum 21', () {
      // Box 0 = rows 0-1 × cols 0-2, taken as [[1,2,3],[4,5,6]]. Cages
      // {(0,0),(0,1),(0,2)}=6 and {(1,0),(1,1)}=9 cover 5 cells (sum 15);
      // innie (1,2) = 21 − 15 = 6. This is the 2×3-specific containment case.
      final cages = [
        Cage(_six, [(0, 0), (0, 1), (0, 2)], 6),
        Cage(_six, [(1, 0), (1, 1)], 9),
      ];
      final d = _rs.innie(cages, _board(_six), _box(_six, 0), 21);
      expect(d!.cell, (1, 2));
      expect(d.value, 6);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // OUTIE — the symmetric case. One cage spills a single cell outside the
  // region; that cell = (contained sums + straddling sum) − target.
  // ═════════════════════════════════════════════════════════════════════════
  group('outie — 9x9', () {
    test('a single spilled cell is deduced', () {
      // Row 0 target 45. Contained cages cover cells 0-7 (sum 36). A straddler
      // {(0,8),(1,8)} sums to 13 with (0,8)=9 inside and (1,8) outside. Every
      // row-0 cell is now covered, so (1,8) = (36 + 13) − 45 = 4.
      //
      // This fixture ALSO admits an innie at (0,8)=9 (it is uncovered by any
      // contained cage). That is fine here — we call outie() directly, so the
      // two deductions do not compete. The TECHNIQUE test uses a two-in-cell
      // straddler precisely to remove that ambiguity.
      final cages = [
        Cage(_nine, [(0, 0), (0, 1)], 3),
        Cage(_nine, [(0, 2), (0, 3)], 7),
        Cage(_nine, [(0, 4), (0, 5)], 11),
        Cage(_nine, [(0, 6), (0, 7)], 15),
        Cage(_nine, [(0, 8), (1, 8)], 13),
      ];
      final d = _rs.outie(cages, _board(_nine), _row(_nine, 0), 45);
      expect(d, isNotNull);
      expect(d!.cell, (1, 8));
      expect(d.value, 4);
      expect(d.kind, RegionDeductionKind.outie);
    });
  });

  group('outie — 6x6', () {
    test('a single spilled cell is deduced from region sum 21', () {
      // Row 0 target 21. Contained {(0,0),(0,1)}=3 and {(0,2),(0,3),(0,4)}=12
      // cover cells 0-4 (sum 15). Straddler {(0,5),(1,5)} sums to 9 with
      // (0,5)=6 inside and (1,5) outside. (1,5) = (15 + 9) − 21 = 3.
      final cages = [
        Cage(_six, [(0, 0), (0, 1)], 3),
        Cage(_six, [(0, 2), (0, 3), (0, 4)], 12),
        Cage(_six, [(0, 5), (1, 5)], 9),
      ];
      final d = _rs.outie(cages, _board(_six), _row(_six, 0), 21);
      expect(d!.cell, (1, 5));
      expect(d.value, 3);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // RuleOf45SingleRegion — rung 3. Wraps RegionSum, sweeping every row, column
  // and box with target = regionSum, and PLACES the first innie/outie it finds.
  //
  // It PLACES (the deduced value is exact), so it inherits the isEmpty
  // placement guard — the singleton-seeding consequence. Like rung 1 it works
  // on a GIVENS-FREE grid: the deduction is from cage sums, not from candidate
  // narrowing, so it fires before rung 1 has done anything.
  // ═════════════════════════════════════════════════════════════════════════
  const rule = RuleOf45SingleRegion();

  group('RuleOf45SingleRegion — 9x9', () {
    KillerPuzzle rowInniePuzzle() => KillerPuzzle(
          config: _nine,
          cages: [
            Cage(_nine, [(0, 0), (0, 1)], 3),
            Cage(_nine, [(0, 2), (0, 3)], 7),
            Cage(_nine, [(0, 4), (0, 5)], 11),
            Cage(_nine, [(0, 6), (0, 7)], 15),
          ],
          board: Board.empty(_nine),
        );

    test('places the row innie on a givens-free grid', () {
      final grid = CandidateGrid(rowInniePuzzle());
      expect(grid.board.isEmpty(0, 8), isTrue, reason: 'no givens');

      expect(rule.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 8), 9);
    });

    test('the placement propagates to peers', () {
      final grid = CandidateGrid(rowInniePuzzle());
      rule.apply(grid);
      expect(grid.candidates(0, 0), isNot(contains(9)), reason: 'row peer');
      expect(grid.candidates(8, 8), isNot(contains(9)), reason: 'column peer');
    });

    test('does not re-place an already-placed innie cell (isEmpty guard)', () {
      final puzzle = rowInniePuzzle();
      final board = Board.empty(_nine)..setValue(0, 8, 9);
      final grid = CandidateGrid(puzzle, board: board);

      expect(rule.apply(grid), isFalse,
          reason: 'the innie cell is filled — nothing left to deduce');
      expect(grid.board.valueAt(0, 8), 9);
    });

    test('returns false when no region has a single innie or outie', () {
      final grid = CandidateGrid(KillerPuzzle(
        config: _nine,
        cages: const [],
        board: Board.empty(_nine),
      ));
      expect(rule.apply(grid), isFalse);
    });

    test('places an outie cell outside the region', () {
      // The straddler must hold TWO row-0 cells (7 and 8), not one: with a
      // single in-cell that cell would be an uncovered innie ((0,8)=9) and the
      // technique would place THAT first, never reaching the outie. With two
      // in-cells the region has two uncovered cells, so no innie competes.
      // Contained cages cover cells 0-6 (sum 3+7+18 = 28); straddler
      // {(0,7),(0,8),(1,8)} = 21 with (0,7)=8,(0,8)=9 inside. Outie
      // (1,8) = (28 + 21) − 45 = 4.
      final grid = CandidateGrid(KillerPuzzle(
        config: _nine,
        cages: [
          Cage(_nine, [(0, 0), (0, 1)], 3),
          Cage(_nine, [(0, 2), (0, 3)], 7),
          Cage(_nine, [(0, 4), (0, 5), (0, 6)], 18),
          Cage(_nine, [(0, 7), (0, 8), (1, 8)], 21),
        ],
        board: Board.empty(_nine),
      ));

      expect(rule.apply(grid), isTrue);
      expect(grid.board.valueAt(1, 8), 4, reason: 'the spilled outie cell');
    });

    test('has a name', () => expect(rule.name, isNotEmpty));
  });

  group('RuleOf45SingleRegion — 6x6', () {
    test('places the row innie (region sum 21) on a givens-free grid', () {
      final grid = CandidateGrid(KillerPuzzle(
        config: _six,
        cages: [
          Cage(_six, [(0, 0), (0, 1)], 3),
          Cage(_six, [(0, 2), (0, 3), (0, 4)], 12),
        ],
        board: Board.empty(_six),
      ));

      expect(rule.apply(grid), isTrue);
      expect(grid.board.valueAt(0, 5), 6);
    });

    test('places a box innie (2×3 geometry)', () {
      final grid = CandidateGrid(KillerPuzzle(
        config: _six,
        cages: [
          Cage(_six, [(0, 0), (0, 1), (0, 2)], 6),
          Cage(_six, [(1, 0), (1, 1)], 9),
        ],
        board: Board.empty(_six),
      ));

      expect(rule.apply(grid), isTrue);
      expect(grid.board.valueAt(1, 2), 6);
    });
  });
}
