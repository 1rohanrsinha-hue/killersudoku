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

/// [_rowChunkCages] with two of row 0's cages moved +1 and -1.
///
/// ⭐ PAIRED, NOT A SINGLE PERTURBATION, AND THAT IS THE POINT. Moving one cage
/// alone would break `totalCageSum == size * regionSum`, so a wrong
/// implementation that checked the AGGREGATE instead of each cage would still
/// catch it and look correct. Moving two in opposite directions leaves the
/// aggregate untouched, so only a genuine per-cage check can tell this grid
/// from a solved one.
///
/// ⚠️ THE DIRECTIONS ARE FORCED AT 6×6 AND MUST NOT BE SWAPPED. Row 0's chunks
/// are 6 and 15 there, which are exactly `minSumFor` and `maxSumFor` for a
/// 3-cell cage — so the first must go UP and the second DOWN or the `Cage`
/// factory rejects the fixture. (At 9×9 they are 12 and 21, comfortably inside
/// 6..24.)
List<Cage> _sumPerturbedCages(GridConfig cfg, List<int> solved, int chunk) {
  final cages = _rowChunkCages(cfg, solved, chunk);
  return <Cage>[
    Cage(cfg, cages[0].cells.toList(), cages[0].sum + 1),
    Cage(cfg, cages[1].cells.toList(), cages[1].sum - 1),
    ...cages.skip(2),
  ];
}

/// A complete 9×9 cover in which ONE cage spans two rows and holds a repeat.
///
/// `(0,0)` and `(1,5)` both hold 5 in [_solved9], and they share no row, no
/// column and no box — so the classic peer sweep sees nothing wrong and only
/// the CAGE, as a fourth unit kind, can catch it.
///
/// ⭐ EVERY CAGE SUM HERE IS THE TRUE ONE and the board is complete, so clauses
/// 1 and 3 both pass and clause 2 is the only one that can fire. An assertion
/// against this fixture is therefore about the cage's no-repeat role
/// specifically, not about "something was wrong somewhere".
List<Cage> _cageRepeatCover(GridConfig cfg, List<int> solved) {
  int at(int r, int c) => solved[r * cfg.size + c];
  Cage cage(List<(int, int)> cells) =>
      Cage(cfg, cells, cells.fold(0, (a, cell) => a + at(cell.$1, cell.$2)));

  return <Cage>[
    cage(const [(0, 0), (1, 5)]), // both 5 — the repeat
    cage(const [(0, 1), (0, 2)]),
    cage(const [(0, 3), (0, 4), (0, 5)]),
    cage(const [(0, 6), (0, 7), (0, 8)]),
    cage(const [(1, 0), (1, 1), (1, 2)]),
    cage(const [(1, 3), (1, 4)]),
    cage(const [(1, 6), (1, 7), (1, 8)]),
    for (int r = 2; r < cfg.size; r++)
      for (int c0 = 0; c0 < cfg.size; c0 += 3)
        cage([for (int c = c0; c < c0 + 3; c++) (r, c)]),
  ];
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

  // ═════════════════════════════════════════════════════════════════════════
  // isSolvedBy — THE CAGE-AWARE WIN CONDITION (GAME_SCREEN_DESIGN.md §3, §9.1)
  //
  // ⛔ THE GROUP EXISTS FOR ONE TEST. `Board.isSolved` is classic-only, so a
  // filled grid satisfying every row, column and box while violating cage sums
  // returns TRUE from it — and neither §6.7's grep nor CLAUDE.md's seam 4 can
  // see that, because `isSolved` names no classic primitive and its `peersOf`
  // call sits inside `board.dart` where it is legal. A happy-path-only suite
  // here would pass the classic implementation unchanged and prove nothing.
  // ═════════════════════════════════════════════════════════════════════════

  group('isSolvedBy — the cage-aware win condition', () {
    final nine = GridConfig.classic9();
    final six = GridConfig.six();

    test('a genuine solution is solved', () {
      expect(_puzzle9().isSolvedBy(Board.fromList(nine, _solved9)), isTrue);
    });

    test('6×6: a genuine solution is solved', () {
      expect(_puzzle6().isSolvedBy(Board.fromList(six, _solved6)), isTrue);
    });

    test('an incomplete grid is not solved', () {
      final board = Board.fromList(nine, _solved9)..setValue(4, 4, 0);
      expect(_puzzle9().isSolvedBy(board), isFalse);
      expect(Board.empty(nine).isComplete, isFalse,
          reason: 'clause 1 is the cheap gate, nothing more');
    });

    test(
        '⛔ classically valid but CAGE-VIOLATING is not solved — '
        'and Board.isSolved says it IS', () {
      final board = Board.fromList(nine, _solved9);
      final puzzle = KillerPuzzle(
        config: nine,
        cages: _sumPerturbedCages(nine, _solved9, 3),
        board: Board.empty(nine),
      );

      // ⭐ THE TRAP AND THE FIX, SIDE BY SIDE, ON THE SAME BOARD. The first
      // assertion is why this method had to be written; the second is what it
      // does. Reading them together is the whole justification for G2, and
      // separating them into two tests would lose it.
      expect(board.isSolved, isTrue,
          reason: 'the classic check is satisfied — rows, columns and boxes '
              'are all valid, which is exactly the false positive');
      expect(puzzle.isSolvedBy(board), isFalse,
          reason: 'two cages are off their targets');

      // The aggregate is UNTOUCHED, so an implementation comparing
      // totalCageSum against size * regionSum would call this solved.
      expect(puzzle.hasConsistentSumTotal, isTrue);
    });

    test('6×6: classically valid but CAGE-VIOLATING is not solved', () {
      final board = Board.fromList(six, _solved6);
      final puzzle = KillerPuzzle(
        config: six,
        cages: _sumPerturbedCages(six, _solved6, 3),
        board: Board.empty(six),
      );
      expect(board.isSolved, isTrue);
      expect(puzzle.isSolvedBy(board), isFalse);
      expect(puzzle.hasConsistentSumTotal, isTrue);
    });

    test('a CAGE repeat with no classic repeat is not solved', () {
      final board = Board.fromList(nine, _solved9);
      final puzzle = KillerPuzzle(
        config: nine,
        cages: _cageRepeatCover(nine, _solved9),
        board: Board.empty(nine),
      );

      expect(board.isSolved, isTrue,
          reason: 'no row, column or box repeats — the classic sweep is clean');
      expect(puzzle.isSolvedBy(board), isFalse,
          reason: 'the cage holding (0,0) and (1,5) repeats a 5, and the cage '
              'is the fourth unit kind');

      // Clause 2 in isolation: the cover is complete and every sum is true, so
      // clauses 1 and 3 cannot be what failed.
      expect(puzzle.coversAllCells, isTrue);
      expect(puzzle.hasConsistentSumTotal, isTrue);
    });

    test('a PARTIAL cover trips the debug guard', () {
      // ⚠️ THIS TEST ASSERTS THE DEBUG GUARD AND IS ONLY MEANINGFUL WITH
      // ASSERTS ENABLED (`dart run --enable-asserts`, per CLAUDE.md's testing
      // rule). Under a stripped run `isSolvedBy` would simply return a value,
      // nothing would throw, and the absent throw would read as a pass — the
      // fail-open shape, where a check that never ran reports success. Do not
      // run this suite without asserts.
      final puzzle = KillerPuzzle(
        config: nine,
        cages: _rowChunkCages(nine, _solved9, 3).take(3).toList(),
        board: Board.empty(nine),
      );
      expect(puzzle.coversAllCells, isFalse, reason: 'fixture precondition');
      expect(
        () => puzzle.isSolvedBy(Board.fromList(nine, _solved9)),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // digitRepeatsAt — CHANNEL A, LIFTED OUT OF THE PAINTER
  // (CAGE_BOARD_DESIGN.md §5.2 channel A and §7 resolution #6;
  //  GAME_SCREEN_DESIGN.md §4.4 and §10 item 1)
  //
  // ⛔ EVERY CLASSIC CASE CARRIES AN ISOLATION CONTROL, IN §6.6's SHAPE. One
  // "some repeat fires" test would pass the NARROW reading in which only cage
  // repeats count — the reading that drops the classic three and regresses
  // player-facing behaviour. Each pair below shares exactly ONE unit kind, and
  // the assertions proving it are IN the test rather than in a comment.
  //
  // ⚠️ NOTHING HERE TESTS `showErrors` OR GIVENS, BECAUSE THE METHOD KNOWS
  // NEITHER. Those gate the INK and stay at the painter's call site (§4.4);
  // app/test/board/cage_paint_test.dart owns them.
  // ═════════════════════════════════════════════════════════════════════════

  group('digitRepeatsAt — channel A across all four unit kinds', () {
    final nine = GridConfig.classic9();
    final six = GridConfig.six();

    /// Two cells, one digit — the shape every isolation case needs.
    Board pair(GridConfig cfg, (int, int) a, (int, int) b, int v) =>
        Board.empty(cfg)
          ..setValue(a.$1, a.$2, v)
          ..setValue(b.$1, b.$2, v);

    test('a ROW repeat fires — 9×9', () {
      final p = _puzzle9();
      final board = pair(nine, (0, 0), (0, 4), 5);

      // Isolation: the pair shares the ROW and nothing else. The row-chunk
      // cover cuts row 0 at column 3, so they also fall in different cages.
      expect(nine.boxIndex(0, 0), isNot(nine.boxIndex(0, 4)));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(0, 4))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 0, 4), isTrue);
    });

    test('a COLUMN repeat fires — 9×9', () {
      final p = _puzzle9();
      final board = pair(nine, (0, 0), (4, 0), 5);

      expect(nine.boxIndex(0, 0), isNot(nine.boxIndex(4, 0)));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(4, 0))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 4, 0), isTrue);
    });

    test('a BOX repeat fires — 9×9', () {
      final p = _puzzle9();
      final board = pair(nine, (0, 0), (1, 1), 5);

      // Same box, different row AND different column, and the row-chunk cover
      // puts them in different cages — so only the box can be the reason.
      expect(nine.boxIndex(0, 0), nine.boxIndex(1, 1));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(1, 1))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 1, 1), isTrue);
    });

    test('a ROW repeat fires — 6×6', () {
      final p = _puzzle6();
      final board = pair(six, (0, 0), (0, 3), 1);

      expect(six.boxIndex(0, 0), isNot(six.boxIndex(0, 3)));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(0, 3))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 0, 3), isTrue);
    });

    test('a COLUMN repeat fires — 6×6', () {
      final p = _puzzle6();
      final board = pair(six, (0, 0), (2, 0), 1);

      expect(six.boxIndex(0, 0), isNot(six.boxIndex(2, 0)));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(2, 0))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 2, 0), isTrue);
    });

    test('a BOX repeat fires — 6×6', () {
      final p = _puzzle6();
      final board = pair(six, (0, 0), (1, 1), 1);

      expect(six.boxIndex(0, 0), six.boxIndex(1, 1));
      expect(p.cageOf(0, 0), isNot(same(p.cageOf(1, 1))));

      expect(p.digitRepeatsAt(board, 0, 0), isTrue);
      expect(p.digitRepeatsAt(board, 1, 1), isTrue);
    });

    test(
        '⭐ THE LOAD-BEARING CASE — a CAGE repeat with NO classic repeat fires, '
        'and Board.isSolved sees nothing wrong', () {
      final board = Board.fromList(nine, _solved9);
      final puzzle = KillerPuzzle(
        config: nine,
        cages: _cageRepeatCover(nine, _solved9),
        board: Board.empty(nine),
      );

      // ⭐ THE TRAP AND THE FIX ON ONE BOARD, THE SAME PAIRING isSolvedBy USES.
      // `Board.isSolved` is the classic sweep — rows, columns, boxes — and it
      // is CLEAN here, so a classic-only conflict rule returns false for both
      // cells. Only the cage, as a fourth unit kind, can see this. This is the
      // whole reason the method routes through `unitPeersOf`.
      expect(board.isSolved, isTrue,
          reason: 'no row, column or box repeat exists on this board');
      expect(puzzle.cageOf(0, 0), same(puzzle.cageOf(1, 5)),
          reason: 'fixture precondition: the pair shares a cage');
      expect(nine.boxIndex(0, 0), isNot(nine.boxIndex(1, 5)));

      expect(puzzle.digitRepeatsAt(board, 0, 0), isTrue);
      expect(puzzle.digitRepeatsAt(board, 1, 5), isTrue);
      expect(puzzle.digitRepeatsAt(board, 3, 3), isFalse,
          reason: 'a cell outside that cage is untouched — the fixture holds '
              'exactly one repeat, so this is not a board-wide true');
    });

    test('a CAGE repeat with NO classic repeat fires — 6×6', () {
      // ⚠️ BUILT INLINE RATHER THAN FROM [_cageRepeatCover], WHICH IS 9×9 BY
      // CONSTRUCTION — its cells reach column 8 and `Cage` rejects them at this
      // geometry. This is a two-cell construction in the shape the cage-leak
      // guard above already uses, NOT a second copy of that fixture.
      final puzzle = KillerPuzzle(
        config: six,
        // 3 is the only legal total for a 2-cell cage, i.e. {1,2}. The BOARD
        // below then repeats a 1, which is channel A's subject; the sum being
        // unreachable is channel B's and not this method's business.
        cages: [Cage(six, const [(0, 0), (1, 3)], 3)],
        board: Board.empty(six),
      );
      final board = pair(six, (0, 0), (1, 3), 1);

      // Isolation: different row, different column, different box — so the
      // cage is the only unit relating them, and the CLASSIC peer set says so
      // in as many words.
      expect(six.boxIndex(0, 0), isNot(six.boxIndex(1, 3)));
      expect(board.peersOf(0, 0).contains((1, 3)), isFalse,
          reason: 'the classic peer set cannot see a cage mate');

      expect(puzzle.digitRepeatsAt(board, 0, 0), isTrue);
      expect(puzzle.digitRepeatsAt(board, 1, 3), isTrue);
    });

    test('a lone digit does not repeat, and an empty cell never does', () {
      final p = _puzzle9();
      final board = Board.empty(nine)..setValue(4, 4, 7);

      expect(p.digitRepeatsAt(board, 4, 4), isFalse,
          reason: 'nothing else on the board holds a 7');
      expect(p.digitRepeatsAt(board, 3, 3), isFalse,
          reason: 'an empty cell never repeats');
      expect(p.digitRepeatsAt(Board.empty(nine), 0, 0), isFalse,
          reason: '⛔ THE EMPTY GUARD, WHICH IS CORRECTNESS AND NOT AN '
              'EARLY-OUT: without it every blank matches every other blank at '
              '0 == 0 and an empty board reports a repeat in every cell');
    });

    test('a genuine solution repeats nowhere — both geometries', () {
      final p9 = _puzzle9();
      final p6 = _puzzle6();
      final board9 = Board.fromList(nine, _solved9);
      final board6 = Board.fromList(six, _solved6);

      for (int r = 0; r < nine.size; r++) {
        for (int c = 0; c < nine.size; c++) {
          expect(p9.digitRepeatsAt(board9, r, c), isFalse, reason: '9×9 ($r,$c)');
        }
      }
      for (int r = 0; r < six.size; r++) {
        for (int c = 0; c < six.size; c++) {
          expect(p6.digitRepeatsAt(board6, r, c), isFalse, reason: '6×6 ($r,$c)');
        }
      }
    });

    test('a geometry mismatch trips the debug guard', () {
      // ⚠️ ASSERT-ONLY, SO IT IS MEANINGFUL UNDER `--enable-asserts` AND
      // VACUOUS WITHOUT — the fail-open shape the partial-cover guard above
      // warns about. Stripped, this call simply reads 0 and returns false.
      expect(
        () => _puzzle9().digitRepeatsAt(Board.empty(six), 0, 0),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}
