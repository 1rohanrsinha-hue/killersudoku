import 'dart:convert';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// Valid 6×6 solution (2 rows × 3 cols per box).
const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

// Valid 9×9 solution.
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

/// A real full partition: each row cut into [chunk]-wide horizontal cages,
/// with sums taken from the solved grid. Cells in a chunk share a row, so
/// their digits are distinct — a legal cage. Covers every cell, so the cage
/// sums necessarily total size * regionSum.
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

KillerPuzzle _puzzle6({bool withSolution = true}) {
  final cfg = GridConfig.six();
  return KillerPuzzle(
    config: cfg,
    cages: _rowChunkCages(cfg, _solved6, 3),
    board: Board.empty(cfg),
    solution: withSolution ? Board.fromList(cfg, _solved6) : null,
  );
}

KillerPuzzle _puzzle9({bool withSolution = true}) {
  final cfg = GridConfig.classic9();
  return KillerPuzzle(
    config: cfg,
    cages: _rowChunkCages(cfg, _solved9, 3),
    board: Board.empty(cfg),
    solution: withSolution ? Board.fromList(cfg, _solved9) : null,
  );
}

void main() {
  group('construction and cageOf', () {
    test('6×6 partition has 12 cages, 9×9 has 27', () {
      expect(_puzzle6().cages.length, 12);
      expect(_puzzle9().cages.length, 27);
    });

    test('cageOf returns the cage containing the cell', () {
      final p = _puzzle6();
      final cage = p.cageOf(0, 1);
      expect(cage, isNotNull);
      expect(cage!.contains(0, 1), isTrue);
      // Row 0 chunk 0 is cols 0-2 of the solved grid: 1 + 2 + 3.
      expect(cage.cells, [(0, 0), (0, 1), (0, 2)]);
      expect(cage.sum, 6);
    });

    test('cageOf agrees with the cages list for every cell', () {
      final p = _puzzle9();
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          final viaIndex = p.cageOf(r, c);
          final viaList =
              p.cages.where((cage) => cage.contains(r, c)).toList();
          expect(viaList.length, 1, reason: '($r,$c) should be in one cage');
          expect(viaIndex, same(viaList.single), reason: '($r,$c)');
        }
      }
    });

    test('cageOf is null for an uncaged cell', () {
      final cfg = GridConfig.six();
      final p = KillerPuzzle(
        config: cfg,
        cages: [Cage(cfg, [(0, 0), (0, 1)], 3)],
        board: Board.empty(cfg),
      );
      expect(p.cageOf(0, 0), isNotNull);
      expect(p.cageOf(5, 5), isNull);
    });

    test('cages list is unmodifiable', () {
      final p = _puzzle6();
      expect(() => p.cages.add(Cage(p.config, [(5, 5)], 1)),
          throwsUnsupportedError);
    });

    test('rejects a cell claimed by two cages', () {
      final cfg = GridConfig.six();
      expect(
        () => KillerPuzzle(
          config: cfg,
          cages: [
            Cage(cfg, [(0, 0), (0, 1)], 3),
            Cage(cfg, [(0, 1), (0, 2)], 5), // (0,1) overlaps
          ],
          board: Board.empty(cfg),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a board whose geometry disagrees with the config', () {
      expect(
        () => KillerPuzzle(
          config: GridConfig.six(),
          cages: const [],
          board: Board.empty(GridConfig.classic9()),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a solution whose geometry disagrees with the config', () {
      final cfg = GridConfig.six();
      expect(
        () => KillerPuzzle(
          config: cfg,
          cages: const [],
          board: Board.empty(cfg),
          solution: Board.empty(GridConfig.classic9()),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('coverage and sum integrity (generator gates)', () {
    test('full partition covers all cells and totals size * regionSum', () {
      final p6 = _puzzle6();
      expect(p6.coversAllCells, isTrue);
      expect(p6.totalCageSum, 6 * 21); // 126
      expect(p6.hasConsistentSumTotal, isTrue);
      expect(p6.isCompletePartition, isTrue);

      final p9 = _puzzle9();
      expect(p9.coversAllCells, isTrue);
      expect(p9.totalCageSum, 9 * 45); // 405
      expect(p9.hasConsistentSumTotal, isTrue);
      expect(p9.isCompletePartition, isTrue);
    });

    test('sum total is derived from regionSum, not a literal', () {
      final p = _puzzle9();
      expect(p.totalCageSum, p.config.size * p.config.regionSum);
    });

    test('a partial partition is representable but not complete', () {
      final cfg = GridConfig.six();
      final p = KillerPuzzle(
        config: cfg,
        cages: [Cage(cfg, [(0, 0), (0, 1), (0, 2)], 6)],
        board: Board.empty(cfg),
      );
      expect(p.coversAllCells, isFalse);
      expect(p.isCompletePartition, isFalse);
    });
  });

  group('copyWith', () {
    test('replaces the board and keeps cages identical', () {
      final p = _puzzle6();
      final played = p.board.copy()..setValue(0, 0, 1);
      final q = p.copyWith(board: played);
      expect(q.board.valueAt(0, 0), 1);
      expect(p.board.valueAt(0, 0), 0, reason: 'original untouched');
      expect(q.cages, p.cages);
    });

    test('defaults to copies, not shared references', () {
      final p = _puzzle6();
      final q = p.copyWith();
      q.board.setValue(2, 2, 4);
      expect(p.board.valueAt(2, 2), 0);
    });
  });

  group('serialization round-trip', () {
    void expectRoundTrip(KillerPuzzle original) {
      final restored = KillerPuzzle.fromJson(original.toJson());

      expect(restored.config, original.config);
      expect(restored.board.toCellList(), original.board.toCellList());
      expect(restored.cages, original.cages);
      expect(restored.solution?.toCellList(),
          original.solution?.toCellList());
    }

    test('6×6 round-trips cells and cages', () {
      expectRoundTrip(_puzzle6());
    });

    test('9×9 round-trips cells and cages', () {
      expectRoundTrip(_puzzle9());
    });

    test('round-trips a partially played board', () {
      final p = _puzzle6();
      final played = p.board.copy()
        ..setValue(0, 0, 1)
        ..setValue(3, 4, 3);
      final restored = KillerPuzzle.fromJson(p.copyWith(board: played).toJson());
      expect(restored.board.valueAt(0, 0), 1);
      expect(restored.board.valueAt(3, 4), 3);
      expect(restored.board.valueAt(5, 5), 0);
    });

    test('round-trips with no solution present', () {
      final p = _puzzle6(withSolution: false);
      final restored = KillerPuzzle.fromJson(p.toJson());
      expect(restored.solution, isNull);
      expect(restored.cages, p.cages);
    });

    test('cageOf survives the round-trip', () {
      final p = _puzzle9();
      final restored = KillerPuzzle.fromJson(p.toJson());
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          expect(restored.cageOf(r, c), p.cageOf(r, c), reason: '($r,$c)');
        }
      }
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // These go through an actual JSON String, not just the Map. shared_preferences
  // stores strings, so jsonEncode is what really runs in the app — and it is
  // what catches a record or other non-encodable value left in the map, which a
  // Map-only comparison would sail straight past.
  // ─────────────────────────────────────────────────────────────────────────
  group('round-trip through a JSON string', () {
    void expectStringRoundTrip(KillerPuzzle original) {
      final encoded = jsonEncode(original.toJson());
      expect(encoded, isA<String>());
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final restored = KillerPuzzle.fromJson(decoded);

      expect(restored.config, original.config);
      expect(restored.board.toCellList(), original.board.toCellList());
      expect(restored.cages, original.cages);
      expect(restored.solution?.toCellList(),
          original.solution?.toCellList());
    }

    test('6×6 survives jsonEncode/jsonDecode', () {
      expectStringRoundTrip(_puzzle6());
    });

    test('9×9 survives jsonEncode/jsonDecode', () {
      expectStringRoundTrip(_puzzle9());
    });

    test('encodes box shape, not size (6 would be ambiguous)', () {
      final json = jsonDecode(jsonEncode(_puzzle6().toJson()))
          as Map<String, dynamic>;
      expect(json['boxRows'], 2);
      expect(json['boxCols'], 3);
      expect(json.containsKey('size'), isFalse);
    });

    test('schema version is recorded', () {
      final json = _puzzle6().toJson();
      expect(json['v'], KillerPuzzle.schemaVersion);
    });
  });

  group('corrupt input throws FormatException', () {
    Map<String, dynamic> validJson() =>
        jsonDecode(jsonEncode(_puzzle6().toJson())) as Map<String, dynamic>;

    void expectRejected(String label, void Function(Map<String, dynamic>) mangle) {
      test(label, () {
        final json = validJson();
        mangle(json);
        expect(() => KillerPuzzle.fromJson(json),
            throwsA(isA<FormatException>()));
      });
    }

    expectRejected('missing version', (j) => j.remove('v'));
    expectRejected('unknown future version', (j) => j['v'] = 99);
    expectRejected('non-int version', (j) => j['v'] = 'one');
    expectRejected('missing boxRows', (j) => j.remove('boxRows'));
    expectRejected('zero boxCols', (j) => j['boxCols'] = 0);
    expectRejected('cells is not a list', (j) => j['cells'] = 'nope');
    expectRejected('cells too short',
        (j) => j['cells'] = (j['cells'] as List).sublist(1));
    expectRejected('cells too long',
        (j) => (j['cells'] as List).add(0));
    expectRejected('cell value above size',
        (j) => (j['cells'] as List)[0] = 7);
    expectRejected('negative cell value',
        (j) => (j['cells'] as List)[0] = -1);
    expectRejected('non-int cell value',
        (j) => (j['cells'] as List)[0] = 'x');
    expectRejected('solution with an empty cell',
        (j) => (j['solution'] as List)[0] = 0);
    expectRejected('cages is not a list', (j) => j['cages'] = 42);
    expectRejected('cage is not an object',
        (j) => (j['cages'] as List)[0] = 'nope');
    expectRejected('cage missing sum',
        (j) => ((j['cages'] as List)[0] as Map).remove('sum'));
    expectRejected('cage cell out of bounds',
        (j) => ((j['cages'] as List)[0] as Map)['cells'] = [
              [0, 0],
              [0, 9],
            ]);
    expectRejected('cage cell pair of wrong length',
        (j) => ((j['cages'] as List)[0] as Map)['cells'] = [
              [0, 0, 0],
            ]);
    expectRejected('cage cell coordinate not an int',
        (j) => ((j['cages'] as List)[0] as Map)['cells'] = [
              ['a', 0],
            ]);
    expectRejected('implausible cage sum (3 cells cannot total 2)',
        (j) => ((j['cages'] as List)[0] as Map)['sum'] = 2);
    expectRejected('two cages claiming the same cell', (j) {
      final cages = j['cages'] as List;
      cages.add({
        'sum': 6,
        'cells': [
          [0, 0],
          [0, 1],
          [0, 2],
        ],
      });
    });

    test('a valid blob still parses (the mangling is what fails, not the base)',
        () {
      expect(() => KillerPuzzle.fromJson(validJson()), returnsNormally);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // CAGE-LEAK GUARD — mirrors board_test.dart, but with cages actually present
  // on the wrapping puzzle. Board.peersOf must still return row/col/box peers
  // ONLY: 20 on 9×9, 12 on 6×6. Cage membership lives on KillerPuzzle and is
  // applied at the solver/grader layer. See CLAUDE.md invariant #1.
  // ─────────────────────────────────────────────────────────────────────────
  group('cage-leak guard: peers stay classic with cages present', () {
    test('9×9 peer counts are still exactly 20', () {
      final p = _puzzle9();
      expect(p.board.peersOf(0, 0).length, 20);
      expect(p.board.peersOf(4, 4).length, 20);
    });

    test('6×6 peer counts are still exactly 12', () {
      final p = _puzzle6();
      expect(p.board.peersOf(0, 0).length, 12);
      expect(p.board.peersOf(5, 5).length, 12);
    });

    test('a cage mate outside row/col/box is NOT a peer', () {
      final cfg = GridConfig.classic9();
      // L-shaped cage straddling a box boundary: (2,2) is in box 0,
      // (3,3) is in box 4. They share no row, column or box — so they are
      // cage mates and nothing else.
      final p = KillerPuzzle(
        config: cfg,
        cages: [Cage(cfg, [(2, 2), (2, 3), (3, 3)], 12)],
        board: Board.empty(cfg),
      );
      expect(p.cageOf(2, 2), same(p.cageOf(3, 3)), reason: 'same cage');
      expect(p.board.peersOf(2, 2).contains((3, 3)), isFalse,
          reason: 'cage membership must not leak into peersOf');
      expect(p.board.peersOf(2, 2).length, 20);
    });
  });
}
