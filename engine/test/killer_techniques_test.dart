import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RUNG 1 — the commit where the engine stops being inert.
//
// Every technique built before this one deduces NOTHING on a real Killer
// puzzle: a generated puzzle has no givens, so every cell starts with every
// digit and no single, pair or pointing pair can fire. `CageMaskElimination`
// is what seeds the first eliminations, from cage sums alone, with an empty
// board.
//
// The proof that matters is the first group: a givens-free grid where a locked
// cage narrows its cells to real candidates on a real CandidateGrid — not a
// mask returned by a pure function (that is Commit K's job) but candidates a
// downstream technique can actually consume.
//
// This technique ELIMINATES and never places. A one-cell cage collapsing to a
// singleton is rung 2's naked single, deliberately not duplicated here.
// ═══════════════════════════════════════════════════════════════════════════

const _cageMask = CageMaskElimination();

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

KillerPuzzle _puzzle(GridConfig config, List<Cage> cages, {Board? board}) =>
    KillerPuzzle(
      config: config,
      cages: cages,
      board: board ?? Board.empty(config),
    );

/// Every cell's candidate set, for proving a no-op changed nothing.
List<Set<int>> _snapshot(CandidateGrid grid) => [
      for (int r = 0; r < grid.config.size; r++)
        for (int c = 0; c < grid.config.size; c++) {...grid.candidates(r, c)},
    ];

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // THE NON-INERT PROOF. No givens anywhere — the board is empty. Only the
  // cage sums are known, and that is enough.
  // ═════════════════════════════════════════════════════════════════════════
  group('narrows a locked cage on a givens-free grid', () {
    test('9x9: a 2-cell cage summing to 17 collapses to {8,9}', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));

      // Before: the candidate core alone is sum-blind, so both cells hold
      // everything. This is the assertion candidate_grid_test.dart pins, and
      // it stays true there — the narrowing is rung 1's doing, not the
      // constructor's.
      expect(grid.candidates(0, 0), {1, 2, 3, 4, 5, 6, 7, 8, 9});
      expect(grid.candidates(0, 1), {1, 2, 3, 4, 5, 6, 7, 8, 9});
      expect(grid.board.isEmpty(0, 0), isTrue, reason: 'no givens');

      expect(_cageMask.apply(grid), isTrue);

      expect(grid.candidates(0, 0), {8, 9});
      expect(grid.candidates(0, 1), {8, 9});
    });

    test('6x6: a 2-cell cage summing to 11 collapses to {5,6}', () {
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (0, 1)], 11),
      ]));

      expect(grid.candidates(0, 0), {1, 2, 3, 4, 5, 6});
      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 0), {5, 6});
      expect(grid.candidates(0, 1), {5, 6});
    });

    test('9x9: a 3-cell cage summing to 6 collapses to {1,2,3}', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1), (0, 2)], 6),
      ]));

      expect(_cageMask.apply(grid), isTrue);
      for (final (r, c) in [(0, 0), (0, 1), (0, 2)]) {
        expect(grid.candidates(r, c), {1, 2, 3}, reason: '($r,$c)');
      }
    });

    test('a partially-locked cage narrows only as far as the mask allows', () {
      // Two cells summing to 9 admit {1,8} {2,7} {3,6} {4,5}, so the mask is
      // 1..8 — only 9 is impossible, having no partner.
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 9),
      ]));

      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 0), {1, 2, 3, 4, 5, 6, 7, 8});
      expect(grid.candidates(0, 1), {1, 2, 3, 4, 5, 6, 7, 8});
    });

    test('cells outside any cage are untouched', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));

      _cageMask.apply(grid);
      expect(grid.candidates(4, 4), {1, 2, 3, 4, 5, 6, 7, 8, 9},
          reason: 'uncaged cells are not rung 1 business');
      expect(grid.candidates(0, 2), {1, 2, 3, 4, 5, 6, 7, 8, 9},
          reason: 'a row peer of the cage, but not a cage member');
    });

    test('has the expected name', () {
      expect(_cageMask.name, 'cage combinations');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE FEEDBACK LOOP (SOLVER_DESIGN.md §1.3), both directions, on a real
  // grid.
  //
  //   combinations→cells : the mask removes digits from cage cells
  //   cells→combinations : a cell shrinking kills combinations it can no
  //                        longer serve, the mask contracts, and that pushes
  //                        back on the OTHER cells
  //
  // The second direction is what needs CageCombinations' PER-CELL check: the
  // union of candidates still contains 1 and 8 after cell A loses them, so a
  // presence-only filter would keep {1,8} alive and cell B would never narrow.
  // ═════════════════════════════════════════════════════════════════════════
  group('feedback loop', () {
    test('a shrinking cell pushes back on its cage mate', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 9),
      ]));

      // Pass 1 — combinations→cells: both cells lose 9.
      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 1), {1, 2, 3, 4, 5, 6, 7, 8});

      // Outside pressure narrows cell A only. In a real solve this would come
      // from a row/column/box elimination.
      grid.eliminate(0, 0, 1);
      grid.eliminate(0, 0, 8);
      expect(grid.candidates(0, 0), {2, 3, 4, 5, 6, 7});
      expect(grid.candidates(0, 1), contains(1),
          reason: 'cell B has not been touched directly');

      // Pass 2 — cells→combinations→cells: {1,8} can no longer be served by
      // cell A, so it dies, the mask contracts, and cell B loses 1 and 8.
      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 1), {2, 3, 4, 5, 6, 7});
    });

    test('6x6: the same push-back', () {
      // Two cells summing to 5 on 6x6 admit {1,4} {2,3}, so the mask is
      // {1,2,3,4} and digits 5 and 6 are impossible from the start. Target 5
      // is chosen deliberately: at target 7 EVERY digit has a partner
      // (1+6, 2+5, 3+4), the mask covers the whole range, and pass 1 would
      // narrow nothing — see `a mask covering every digit narrows nothing`.
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (0, 1)], 5),
      ]));

      // Pass 1 — combinations→cells: both cells lose 5 and 6.
      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 1), {1, 2, 3, 4});

      grid.eliminate(0, 0, 1);
      grid.eliminate(0, 0, 4);
      expect(grid.candidates(0, 0), {2, 3});
      expect(grid.candidates(0, 1), contains(1),
          reason: 'cell B has not been touched directly');

      // Pass 2 — cells→combinations→cells: {1,4} dies because cell A can
      // serve neither digit, so cell B loses 1 and 4 too.
      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 1), {2, 3});
    });
  });

  group('progress signal is honest', () {
    test('a second pass over a fully narrowed cage reports no progress', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));

      expect(_cageMask.apply(grid), isTrue);
      expect(_cageMask.apply(grid), isFalse,
          reason: 'the mask is already applied — this is the fixpoint');
    });

    test('a false return leaves candidates byte-identical', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));
      _cageMask.apply(grid);

      final before = _snapshot(grid);
      expect(_cageMask.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    test('a puzzle with no cages reports no progress', () {
      final grid = CandidateGrid(_puzzle(_nine, const []));
      final before = _snapshot(grid);
      expect(_cageMask.apply(grid), isFalse);
      expect(_snapshot(grid), before);
    });

    // ───────────────────────────────────────────────────────────────────────
    // A cage can be perfectly legal and still deduce nothing. Two cells
    // summing to 7 on 6x6 admit {1,6} {2,5} {3,4} — every digit in the range
    // has a partner, so the mask is the whole range and no candidate is
    // excluded.
    //
    // This is the honest "no progress" case for a cage that DOES have
    // combinations, as opposed to a cage with none. It surfaced from a wrong
    // hand-computed fixture in this file's first draft, which assumed by
    // analogy with the 9x9 target-9 case that any locked-looking cage narrows
    // something. On 9x9 target 9 the digit 9 is excluded (its partner would be
    // 0); on 6x6 target 7 nothing is.
    // ───────────────────────────────────────────────────────────────────────
    test('a mask covering every digit narrows nothing', () {
      final grid = CandidateGrid(_puzzle(_six, [
        Cage(_six, [(0, 0), (0, 1)], 7),
      ]));

      final before = _snapshot(grid);
      expect(_cageMask.apply(grid), isFalse,
          reason: 'every digit 1..6 has a partner summing to 7');
      expect(_snapshot(grid), before);
      expect(grid.candidates(0, 0), {1, 2, 3, 4, 5, 6});
      expect(grid.candidates(0, 1), {1, 2, 3, 4, 5, 6});
    });
  });

  // ───────────────────────────────────────────────────────────────────────
  // Rung 1 ELIMINATES ONLY. A one-cell cage collapses to a single candidate,
  // and placing it is rung 2's naked single — deliberately not duplicated
  // here, so the grader records the cheapest technique that actually fired.
  // ───────────────────────────────────────────────────────────────────────
  group('never places a digit', () {
    test('the board is untouched by a narrowing pass', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));
      final before = grid.board.toCellList();

      expect(_cageMask.apply(grid), isTrue);
      expect(grid.board.toCellList(), before);
      expect(grid.board.isEmpty(0, 0), isTrue);
    });

    test('a 1-cell cage is narrowed to a singleton but left unplaced', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(4, 4)], 7),
      ]));

      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(4, 4), {7}, reason: 'narrowed...');
      expect(grid.board.isEmpty(4, 4), isTrue, reason: '...but not placed');
    });
  });

  group('placed cells keep their singletons', () {
    test('the elimination-side isEmpty guard holds', () {
      final board = Board.empty(_nine)..setValue(0, 0, 8);
      final grid = CandidateGrid(
        _puzzle(_nine, [
          Cage(_nine, [(0, 0), (0, 1)], 17),
        ], board: board),
      );

      // Propagation already removed 8 from the cage mate.
      expect(grid.candidates(0, 0), {8});
      expect(grid.candidates(0, 1), isNot(contains(8)));

      expect(_cageMask.apply(grid), isTrue);

      expect(grid.candidates(0, 0), {8}, reason: 'placed cell untouched');
      expect(grid.board.valueAt(0, 0), 8);
      expect(grid.candidates(0, 1), {9},
          reason: 'the only digit left that completes 17');
      expect(grid.board.isEmpty(0, 1), isTrue, reason: 'rung 1 never places');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // An impossible cage has an EMPTY mask, so every unplaced cage cell loses
  // every candidate and the state surfaces through hasContradiction. There is
  // no separate verdict channel — Technique returns progress, not validity.
  // ═════════════════════════════════════════════════════════════════════════
  group('an impossible cage surfaces as a contradiction', () {
    test('emptying the mask empties the cells', () {
      final grid = CandidateGrid(_puzzle(_nine, [
        Cage(_nine, [(0, 0), (0, 1)], 17),
      ]));

      // The only combination is {8,9}; strip both from one cell and nothing
      // can fill the cage.
      grid.eliminate(0, 0, 8);
      grid.eliminate(0, 0, 9);
      expect(grid.hasContradiction, isFalse, reason: 'not yet');

      expect(_cageMask.apply(grid), isTrue);
      expect(grid.candidates(0, 0), isEmpty);
      expect(grid.candidates(0, 1), isEmpty);
      expect(grid.hasContradiction, isTrue);
    });

    // ─────────────────────────────────────────────────────────────────────
    // DOCUMENTED HOLE. With every cage cell already placed there is nothing
    // to empty, so rung 1 cannot report an impossible cage. That is covered
    // elsewhere and cannot arise in normal grading:
    //   * CageSumRule's exact-at-completion check catches it on the
    //     uniqueness path, which is where fully-placed cages are evaluated;
    //   * during grading, rung 1 is the CHEAPEST rung, so masks are applied
    //     before any placement, and after each placement the loop re-runs and
    //     contracts the mask — so a wrong-sum full cage cannot be reached.
    // If the ladder (step 6) wants belt-and-braces, a final CageSumRule sweep
    // belongs with the ladder, not here.
    // ─────────────────────────────────────────────────────────────────────
    test('a fully placed cage with a wrong sum is NOT detected here', () {
      final board = Board.empty(_nine)
        ..setValue(0, 0, 1)
        ..setValue(0, 1, 2);
      final grid = CandidateGrid(
        _puzzle(_nine, [
          Cage(_nine, [(0, 0), (0, 1)], 17), // 1 + 2 is not 17
        ], board: board),
      );

      expect(_cageMask.apply(grid), isFalse,
          reason: 'both cells are placed — the guard leaves nothing to do');
      expect(grid.hasContradiction, isFalse,
          reason: 'the documented hole: CageSumRule owns this case');
      expect(grid.candidates(0, 0), {1});
      expect(grid.candidates(0, 1), {2});
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // ONE CAGE PER apply(), matching every other Technique in the engine. This
  // is contract consistency rather than correctness: grid.eliminate is
  // cell-local and cages are disjoint, so one-cage-then-restart reaches the
  // same fixpoint a full sweep would.
  //
  // Asserted without pinning which cage goes first — the granularity is the
  // contract, the iteration order is not.
  // ═════════════════════════════════════════════════════════════════════════
  group('one cage per apply()', () {
    KillerPuzzle twoLockedCages() => _puzzle(_nine, [
          Cage(_nine, [(0, 0), (0, 1)], 17), // -> {8,9}
          Cage(_nine, [(2, 0), (2, 1)], 3), // -> {1,2}
        ]);

    bool narrowedA(CandidateGrid g) => g.candidates(0, 0).length == 2;
    bool narrowedB(CandidateGrid g) => g.candidates(2, 0).length == 2;

    test('the first pass narrows exactly one of two locked cages', () {
      final grid = CandidateGrid(twoLockedCages());

      expect(_cageMask.apply(grid), isTrue);
      final done = [narrowedA(grid), narrowedB(grid)].where((x) => x).length;
      expect(done, 1, reason: 'one productive deduction per call');
    });

    test('a second pass narrows the other, a third reports nothing', () {
      final grid = CandidateGrid(twoLockedCages());

      expect(_cageMask.apply(grid), isTrue);
      expect(_cageMask.apply(grid), isTrue);
      expect(narrowedA(grid), isTrue);
      expect(narrowedB(grid), isTrue);
      expect(grid.candidates(0, 0), {8, 9});
      expect(grid.candidates(2, 0), {1, 2});

      expect(_cageMask.apply(grid), isFalse, reason: 'fixpoint');
    });
  });
}
