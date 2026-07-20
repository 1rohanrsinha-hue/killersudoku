import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

/// A 9×9 puzzle whose single cage is L-shaped and straddles a box boundary:
/// (2,2) is in box 0, (3,3) is in box 4, and they share no row or column. So
/// (3,3) is a cage mate of (2,2) and NOTHING else — the only way it can lose a
/// candidate when (2,2) is placed is through cage propagation.
KillerPuzzle _boxCrossing9({Board? board}) {
  final cfg = GridConfig.classic9();
  return KillerPuzzle(
    config: cfg,
    cages: [Cage(cfg, [(2, 2), (2, 3), (3, 3)], 12)],
    board: board ?? Board.empty(cfg),
  );
}

/// The 6×6 equivalent: (1,1) is in box 0, (2,2) is in box 2. No shared row or
/// column.
KillerPuzzle _boxCrossing6({Board? board}) {
  final cfg = GridConfig.six();
  return KillerPuzzle(
    config: cfg,
    cages: [Cage(cfg, [(1, 1), (1, 2), (2, 2)], 9)],
    board: board ?? Board.empty(cfg),
  );
}

KillerPuzzle _uncaged9({Board? board}) {
  final cfg = GridConfig.classic9();
  return KillerPuzzle(
    config: cfg,
    cages: const [],
    board: board ?? Board.empty(cfg),
  );
}

void main() {
  group('seeding — empty board', () {
    test('9×9: every cell carries all nine digits', () {
      final g = CandidateGrid(_uncaged9());
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          expect(g.candidates(r, c), {1, 2, 3, 4, 5, 6, 7, 8, 9},
              reason: '($r,$c)');
        }
      }
    });

    test('6×6: every cell carries all six digits', () {
      final g = CandidateGrid(_boxCrossing6());
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          expect(g.candidates(r, c), {1, 2, 3, 4, 5, 6}, reason: '($r,$c)');
        }
      }
    });

    test('the digit range comes from config, not a literal', () {
      final g = CandidateGrid(_boxCrossing6());
      expect(g.candidates(0, 0), g.config.digits.toSet());
    });

    test('nothing is solved and nothing contradicts', () {
      final g = CandidateGrid(_uncaged9());
      expect(g.isSolved, isFalse);
      expect(g.hasContradiction, isFalse);
      expect(g.unsolvedCells.length, 81);
    });
  });

  group('seeding — board with existing values', () {
    test('a placed cell seeds as a singleton', () {
      final cfg = GridConfig.classic9();
      final board = Board.empty(cfg)..setValue(0, 0, 5);
      final g = CandidateGrid(_uncaged9(board: board));
      expect(g.candidates(0, 0), {5});
      expect(g.candidateCount(0, 0), 1);
    });

    test('the placed digit is narrowed out of row, column and box peers', () {
      final cfg = GridConfig.classic9();
      final board = Board.empty(cfg)..setValue(0, 0, 5);
      final g = CandidateGrid(_uncaged9(board: board));
      expect(g.candidates(0, 8), isNot(contains(5)), reason: 'row peer');
      expect(g.candidates(8, 0), isNot(contains(5)), reason: 'column peer');
      expect(g.candidates(1, 1), isNot(contains(5)), reason: 'box peer');
    });

    test('unrelated cells keep the full digit set', () {
      final cfg = GridConfig.classic9();
      final board = Board.empty(cfg)..setValue(0, 0, 5);
      final g = CandidateGrid(_uncaged9(board: board));
      expect(g.candidates(4, 4), {1, 2, 3, 4, 5, 6, 7, 8, 9});
    });

    test('seeding narrows through the CAGE as well', () {
      final cfg = GridConfig.classic9();
      final board = Board.empty(cfg)..setValue(2, 2, 7);
      final g = CandidateGrid(_boxCrossing9(board: board));
      // (3,3) is a cage mate only — no shared row, column or box.
      expect(g.candidates(3, 3), isNot(contains(7)));
    });

    test('unsolvedCells excludes placed cells', () {
      final cfg = GridConfig.classic9();
      final board = Board.empty(cfg)
        ..setValue(0, 0, 5)
        ..setValue(1, 1, 3);
      final g = CandidateGrid(_uncaged9(board: board));
      expect(g.unsolvedCells.length, 79);
      expect(g.unsolvedCells, isNot(contains((0, 0))));
      expect(g.unsolvedCells.first, (0, 1));
    });
  });

  group('board ownership', () {
    test('defaults to a copy — the puzzle board is never mutated', () {
      final p = _uncaged9();
      final g = CandidateGrid(p);
      g.place(0, 0, 5);
      expect(g.board.valueAt(0, 0), 5);
      expect(p.board.valueAt(0, 0), 0, reason: 'puzzle board untouched');
      expect(identical(g.board, p.board), isFalse);
    });

    test('an explicitly passed board is used directly', () {
      final cfg = GridConfig.classic9();
      final working = Board.empty(cfg);
      final g = CandidateGrid(_uncaged9(), board: working);
      g.place(4, 4, 9);
      expect(working.valueAt(4, 4), 9);
    });
  });

  group('candidates view', () {
    test('is unmodifiable', () {
      final g = CandidateGrid(_uncaged9());
      expect(() => g.candidates(0, 0).add(99), throwsUnsupportedError);
      expect(() => g.candidates(0, 0).remove(1), throwsUnsupportedError);
    });

    test('reflects later eliminations (a view, not a snapshot)', () {
      final g = CandidateGrid(_uncaged9());
      final view = g.candidates(0, 0);
      g.eliminate(0, 0, 1);
      expect(view, isNot(contains(1)));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // place() must eliminate across ALL FOUR unit kinds. The cage assertion is
  // the one that matters: it is the only one a classic (row/col/box)
  // propagator would fail, and it is what CLAUDE.md invariant #1 is about. The
  // fixture's cage deliberately straddles a box boundary so cage elimination
  // cannot be mistaken for box elimination.
  // ─────────────────────────────────────────────────────────────────────────
  group('place — eliminates across all four unit kinds', () {
    test('9×9: row, column, box AND cage all lose the digit', () {
      final g = CandidateGrid(_boxCrossing9());
      g.place(2, 2, 7);

      expect(g.candidates(2, 8), isNot(contains(7)), reason: 'row peer');
      expect(g.candidates(8, 2), isNot(contains(7)), reason: 'column peer');
      expect(g.candidates(0, 0), isNot(contains(7)), reason: 'box peer');
      expect(g.candidates(3, 3), isNot(contains(7)), reason: 'CAGE mate');
    });

    test('the cage mate shares no row, column or box — cage is the only path',
        () {
      final p = _boxCrossing9();
      expect(p.board.peersOf(2, 2).contains((3, 3)), isFalse,
          reason: 'not a classic peer');
      expect(p.unitPeersOf(2, 2).contains((3, 3)), isTrue,
          reason: 'is a killer peer');

      final g = CandidateGrid(p);
      g.place(2, 2, 7);
      expect(g.candidates(3, 3), isNot(contains(7)));
    });

    test('6×6: the cage mate loses the digit too', () {
      final g = CandidateGrid(_boxCrossing6());
      g.place(1, 1, 4);
      expect(g.candidates(2, 2), isNot(contains(4)), reason: 'CAGE mate');
      expect(g.candidates(2, 2), contains(1), reason: 'only 4 removed');
    });

    test('a cell sharing no unit is untouched', () {
      final g = CandidateGrid(_boxCrossing9());
      g.place(2, 2, 7);
      expect(g.candidates(8, 8), {1, 2, 3, 4, 5, 6, 7, 8, 9},
          reason: '(8,8) shares no row, column, box or cage with (2,2)');
    });

    test('with no cages, only classic peers are affected', () {
      final g = CandidateGrid(_uncaged9());
      g.place(2, 2, 7);
      expect(g.candidates(3, 3), contains(7),
          reason: 'no cage links (2,2) and (3,3) here');
    });

    test('eliminations match unitPeersOf exactly', () {
      final p = _boxCrossing9();
      final g = CandidateGrid(p);
      g.place(2, 2, 7);
      final peers = p.unitPeersOf(2, 2);
      for (int r = 0; r < 9; r++) {
        for (int c = 0; c < 9; c++) {
          if (r == 2 && c == 2) continue;
          final hasSeven = g.candidates(r, c).contains(7);
          expect(hasSeven, !peers.contains((r, c)), reason: '($r,$c)');
        }
      }
    });
  });

  group('place — cell state', () {
    test('the placed cell collapses to a singleton', () {
      final g = CandidateGrid(_boxCrossing9());
      g.place(4, 4, 6);
      expect(g.candidates(4, 4), {6});
      expect(g.candidateCount(4, 4), 1);
    });

    test('the board value is set', () {
      final g = CandidateGrid(_boxCrossing9());
      g.place(4, 4, 6);
      expect(g.board.valueAt(4, 4), 6);
      expect(g.board.isEmpty(4, 4), isFalse);
    });

    test('placing every cell of a solved grid reports solved', () {
      final cfg = GridConfig.six();
      const solved = [
        1, 2, 3, 4, 5, 6,
        4, 5, 6, 1, 2, 3,
        2, 3, 1, 5, 6, 4,
        5, 6, 4, 2, 3, 1,
        3, 4, 5, 6, 1, 2,
        6, 1, 2, 3, 4, 5,
      ];
      final g = CandidateGrid(KillerPuzzle(
        config: cfg,
        cages: const [],
        board: Board.empty(cfg),
      ));
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          g.place(r, c, solved[r * 6 + c]);
        }
      }
      expect(g.isSolved, isTrue);
      expect(g.hasContradiction, isFalse);
      expect(g.unsolvedCells, isEmpty);
    });
  });

  group('eliminate', () {
    test('returns true when the digit was present', () {
      final g = CandidateGrid(_uncaged9());
      expect(g.eliminate(0, 0, 3), isTrue);
      expect(g.candidates(0, 0), isNot(contains(3)));
    });

    test('returns false when the digit was already absent', () {
      final g = CandidateGrid(_uncaged9());
      g.eliminate(0, 0, 3);
      expect(g.eliminate(0, 0, 3), isFalse, reason: 'second removal is a no-op');
    });

    test('returns false for a digit outside the range', () {
      final g = CandidateGrid(_boxCrossing6());
      expect(g.eliminate(0, 0, 9), isFalse, reason: '9 is not a 6×6 digit');
    });

    test('leaves other cells alone', () {
      final g = CandidateGrid(_uncaged9());
      g.eliminate(0, 0, 3);
      expect(g.candidates(0, 1), contains(3));
    });
  });

  group('contradiction detection', () {
    test('an empty board contradicts nothing', () {
      expect(CandidateGrid(_uncaged9()).hasContradiction, isFalse);
    });

    test('emptying a cell is a contradiction', () {
      final g = CandidateGrid(_uncaged9());
      for (final d in g.config.digits) {
        g.eliminate(4, 4, d);
      }
      expect(g.candidates(4, 4), isEmpty);
      expect(g.hasContradiction, isTrue);
    });

    test('a partially eliminated cell is not a contradiction', () {
      final g = CandidateGrid(_uncaged9());
      for (final d in [1, 2, 3, 4, 5, 6, 7, 8]) {
        g.eliminate(4, 4, d);
      }
      expect(g.candidates(4, 4), {9});
      expect(g.hasContradiction, isFalse);
    });
  });

  group('copy', () {
    test('is independent — board and candidates both', () {
      final g = CandidateGrid(_boxCrossing9());
      g.place(0, 0, 5);
      final clone = g.copy();

      clone.place(4, 4, 9);
      clone.eliminate(8, 8, 1);

      expect(g.board.valueAt(4, 4), 0, reason: 'original board untouched');
      expect(g.candidates(8, 8), contains(1),
          reason: 'original candidates untouched');
      expect(clone.board.valueAt(0, 0), 5, reason: 'copy kept prior state');
      expect(clone.candidates(0, 0), {5});
    });

    test('mutating the original does not affect the copy', () {
      final g = CandidateGrid(_boxCrossing9());
      final clone = g.copy();
      g.eliminate(0, 0, 1);
      expect(clone.candidates(0, 0), contains(1));
    });

    test('shares the puzzle by reference', () {
      final g = CandidateGrid(_boxCrossing9());
      expect(identical(g.copy().puzzle, g.puzzle), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // LAYERING, NOT A GAP — and these assertions are permanent.
  //
  // This layer applies cage NO-REPEAT only, never cage SUMS. Sum reasoning
  // lives in rung 1 (`CageMaskElimination`), which is a Technique: it acts
  // when the grader calls apply(), and it never touches CandidateGrid's
  // constructor. So these assertions stay TRUE now that rung 1 exists.
  //
  // The separation is REQUIRED, not incidental. Difficulty is graded by the
  // hardest technique a puzzle demands (invariant #3), so the grader must be
  // able to SEE rung 1 fire. If the combination engine narrowed candidates
  // silently at construction, that signal would be lost and every puzzle would
  // look easier than it is.
  //
  // The {8,9} narrowing is asserted in `killer_techniques_test.dart` —
  // `narrows a locked cage on a givens-free grid` — where rung 1 is actually
  // applied. An earlier version of this comment predicted these tests would
  // flip when the combination engine landed. That was wrong: it mistook a
  // deliberate layer boundary for a missing feature.
  // ─────────────────────────────────────────────────────────────────────────
  group('layering: no sum logic in this layer', () {
    test('a locked 2-cell cage summing to 17 is NOT narrowed to {8,9}', () {
      final cfg = GridConfig.classic9();
      final p = KillerPuzzle(
        config: cfg,
        cages: [Cage(cfg, [(0, 0), (0, 1)], 17)],
        board: Board.empty(cfg),
      );
      final g = CandidateGrid(p);
      // This layer never looks at the cage's sum, so nothing narrows here.
      // Applying rung 1 to this same grid yields {8,9} — see
      // killer_techniques_test.dart.
      expect(g.candidates(0, 0), {1, 2, 3, 4, 5, 6, 7, 8, 9});
    });

    test('a givens-free puzzle starts with every digit everywhere', () {
      final g = CandidateGrid(_boxCrossing9());
      expect(g.unsolvedCells.length, 81);
      for (final (r, c) in g.unsolvedCells) {
        expect(g.candidateCount(r, c), 9, reason: '($r,$c)');
      }
    });
  });
}
