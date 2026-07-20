import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// Valid 6×6 solution. Box layout (2 rows × 3 cols per box):
//   box0: rows 0-1 cols 0-2 | box1: rows 0-1 cols 3-5
//   box2: rows 2-3 cols 0-2 | box3: rows 2-3 cols 3-5
//   box4: rows 4-5 cols 0-2 | box5: rows 4-5 cols 3-5
const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

// Valid 9×9 solution (standard Sudoku example).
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

void main() {
  group('Board.empty', () {
    test('6×6: all cells zero and isEmpty', () {
      final b = Board.empty(GridConfig.six());
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          expect(b.valueAt(r, c), 0, reason: '($r,$c)');
          expect(b.isEmpty(r, c), isTrue, reason: '($r,$c)');
        }
      }
    });

    test('9×9: spot-check corners and center', () {
      final b = Board.empty(GridConfig.classic9());
      for (final (r, c) in [(0, 0), (0, 8), (4, 4), (8, 0), (8, 8)]) {
        expect(b.valueAt(r, c), 0, reason: '($r,$c)');
      }
    });
  });

  group('Board.fromList', () {
    test('reads values correctly', () {
      final b = Board.fromList(GridConfig.six(), _solved6);
      expect(b.valueAt(0, 0), 1);
      expect(b.valueAt(0, 5), 6);
      expect(b.valueAt(5, 5), 5);
    });

    test('makes a defensive copy of the input list', () {
      final cells = List.of(_solved6);
      final b = Board.fromList(GridConfig.six(), cells);
      cells[0] = 99;
      expect(b.valueAt(0, 0), 1);
    });
  });

  group('setValue / valueAt / isEmpty', () {
    test('round-trips a value', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(3, 5, 7);
      expect(b.valueAt(3, 5), 7);
      expect(b.isEmpty(3, 5), isFalse);
    });

    test('overwriting restores isEmpty', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(0, 0, 5);
      b.setValue(0, 0, 0);
      expect(b.isEmpty(0, 0), isTrue);
    });

    test('rejects negative value in debug mode', () {
      final b = Board.empty(GridConfig.classic9());
      expect(() => b.setValue(0, 0, -1), throwsA(isA<AssertionError>()));
    });

    test('rejects value above size in debug mode', () {
      final b = Board.empty(GridConfig.classic9());
      expect(() => b.setValue(0, 0, 10), throwsA(isA<AssertionError>()));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // CAGE-LEAK DETECTOR — do not relax these counts.
  //
  // peersOf must return row/col/box peers ONLY (20 on 9×9, 12 on 6×6). Cage
  // membership is deliberately NOT part of peer logic; it lives on
  // KillerPuzzle and is applied at the solver/grader layer. If cage mates ever
  // leak into peersOf, these exact counts are what catches it.
  // See TRANSFER_MANIFEST.md (board.dart) and CLAUDE.md invariant #1.
  // ─────────────────────────────────────────────────────────────────────────
  group('peersOf — 9×9 (3×3 boxes)', () {
    late Board b;
    setUp(() => b = Board.empty(GridConfig.classic9()));

    test('corner (0,0) has exactly 20 peers', () {
      expect(b.peersOf(0, 0).length, 20);
    });

    test('center (4,4) has exactly 20 peers', () {
      expect(b.peersOf(4, 4).length, 20);
    });

    test('edge (0,4) has exactly 20 peers', () {
      expect(b.peersOf(0, 4).length, 20);
    });

    test('does not include self', () {
      expect(b.peersOf(4, 4).contains((4, 4)), isFalse);
    });

    test('(0,0) contains all of row 0 except self', () {
      final peers = b.peersOf(0, 0);
      for (int c = 1; c < 9; c++) {
        expect(peers.contains((0, c)), isTrue, reason: '(0,$c)');
      }
    });

    test('(0,0) contains all of col 0 except self', () {
      final peers = b.peersOf(0, 0);
      for (int r = 1; r < 9; r++) {
        expect(peers.contains((r, 0)), isTrue, reason: '($r,0)');
      }
    });

    test('(0,0) contains all box-0 cells except self', () {
      final peers = b.peersOf(0, 0);
      for (int r = 0; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
          if (r == 0 && c == 0) continue;
          expect(peers.contains((r, c)), isTrue, reason: '($r,$c)');
        }
      }
    });
  });

  group('peersOf — 6×6 (rectangular 2×3 boxes)', () {
    late Board b;
    setUp(() => b = Board.empty(GridConfig.six()));

    test('(0,0) has exactly 12 peers', () {
      expect(b.peersOf(0, 0).length, 12);
    });

    test('(2,3) has exactly 12 peers', () {
      expect(b.peersOf(2, 3).length, 12);
    });

    test('(5,5) has exactly 12 peers', () {
      expect(b.peersOf(5, 5).length, 12);
    });

    test('box peers of (0,0) are the 2×3 box mates, not a 3×3 block', () {
      final peers = b.peersOf(0, 0);
      // box 0 = rows 0-1, cols 0-2
      for (final (r, c) in [(0, 1), (0, 2), (1, 0), (1, 1), (1, 2)]) {
        expect(peers.contains((r, c)), isTrue,
            reason: '($r,$c) should be a box peer');
      }
      // row 2 is in box 2, not box 0 — (2,1) and (2,2) should NOT be box peers
      // they are also not row or col peers of (0,0)
      expect(peers.contains((2, 1)), isFalse,
          reason: '(2,1) is in a different box/row/col');
      expect(peers.contains((2, 2)), isFalse,
          reason: '(2,2) is in a different box/row/col');
    });

    test('(2,3) box peers are the 2×3 box-3 mates (rows 2-3, cols 3-5)', () {
      final peers = b.peersOf(2, 3);
      for (final (r, c) in [(2, 4), (2, 5), (3, 3), (3, 4), (3, 5)]) {
        expect(peers.contains((r, c)), isTrue, reason: '($r,$c)');
      }
      // (1,3) is a col peer but NOT a box peer; should still be in peers via col
      expect(peers.contains((1, 3)), isTrue);
      // (4,3) is a col peer, NOT a box peer
      expect(peers.contains((4, 3)), isTrue);
      // (3,2) is in box 2 (cols 0-2), not box 3 — not a peer at all
      expect(peers.contains((3, 2)), isFalse);
    });
  });

  group('isValidPlacement', () {
    test('empty board accepts any digit anywhere', () {
      final b = Board.empty(GridConfig.classic9());
      expect(b.isValidPlacement(0, 0, 5), isTrue);
      expect(b.isValidPlacement(4, 4, 9), isTrue);
    });

    test('rejects digit already in the same row', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(0, 7, 3);
      expect(b.isValidPlacement(0, 0, 3), isFalse);
    });

    test('rejects digit already in the same col', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(6, 0, 8);
      expect(b.isValidPlacement(0, 0, 8), isFalse);
    });

    test('rejects digit already in the same box', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(2, 2, 9); // box 0
      expect(b.isValidPlacement(0, 0, 9), isFalse);
    });

    test('accepts digit not conflicting in row/col/box', () {
      final b = Board.empty(GridConfig.classic9());
      b.setValue(0, 7, 3);
      b.setValue(6, 0, 8);
      b.setValue(2, 2, 9);
      expect(b.isValidPlacement(0, 0, 5), isTrue);
    });

    test('6×6: rejects conflict across rectangular box boundary', () {
      final b = Board.empty(GridConfig.six());
      b.setValue(1, 2, 4); // box 0 (rows 0-1, cols 0-2)
      expect(b.isValidPlacement(0, 0, 4), isFalse); // same box
      expect(b.isValidPlacement(0, 3, 4), isTrue); // box 1, different row/col
    });

    test('6×6: rejects row conflict', () {
      final b = Board.empty(GridConfig.six());
      b.setValue(3, 5, 2);
      expect(b.isValidPlacement(3, 0, 2), isFalse);
    });
  });

  group('isComplete / isSolved', () {
    test('empty 9×9 is neither complete nor solved', () {
      final b = Board.empty(GridConfig.classic9());
      expect(b.isComplete, isFalse);
      expect(b.isSolved, isFalse);
    });

    test('empty 6×6 is neither complete nor solved', () {
      final b = Board.empty(GridConfig.six());
      expect(b.isComplete, isFalse);
      expect(b.isSolved, isFalse);
    });

    test('valid solved 6×6 is complete and solved', () {
      final b = Board.fromList(GridConfig.six(), _solved6);
      expect(b.isComplete, isTrue);
      expect(b.isSolved, isTrue);
    });

    test('valid solved 9×9 is complete and solved', () {
      final b = Board.fromList(GridConfig.classic9(), _solved9);
      expect(b.isComplete, isTrue);
      expect(b.isSolved, isTrue);
    });

    test('complete but conflicting board is not solved', () {
      final b = Board.fromList(GridConfig.six(), List.filled(36, 1));
      expect(b.isComplete, isTrue);
      expect(b.isSolved, isFalse);
    });

    test('board with one zero is not complete', () {
      final cells = List.of(_solved9);
      cells[40] = 0; // center cell
      final b = Board.fromList(GridConfig.classic9(), cells);
      expect(b.isComplete, isFalse);
      expect(b.isSolved, isFalse);
    });
  });

  group('copy', () {
    test('modifying original does not affect copy', () {
      final b = Board.fromList(GridConfig.classic9(), _solved9);
      final c = b.copy();
      b.setValue(0, 0, 0);
      expect(c.valueAt(0, 0), 5);
    });

    test('modifying copy does not affect original', () {
      final b = Board.fromList(GridConfig.classic9(), _solved9);
      final c = b.copy();
      c.setValue(8, 8, 0);
      expect(b.valueAt(8, 8), 9);
    });

    test('copy shares the same config', () {
      final b = Board.empty(GridConfig.six());
      expect(b.copy().config, equals(b.config));
    });

    test('copy of solved board is also solved', () {
      final b = Board.fromList(GridConfig.six(), _solved6);
      expect(b.copy().isSolved, isTrue);
    });
  });

  group('toCellList', () {
    test('returns values row-major', () {
      final b = Board.fromList(GridConfig.six(), _solved6);
      expect(b.toCellList(), _solved6);
    });

    test('returns a defensive copy', () {
      final b = Board.fromList(GridConfig.six(), _solved6);
      b.toCellList()[0] = 99;
      expect(b.valueAt(0, 0), 1);
    });
  });
}
