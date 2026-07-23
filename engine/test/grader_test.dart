import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Grader runs the technique ladder cheapest-first to a fixpoint (BREAK-AND-
// RESTART after any success), recording the HARDEST rung that ever fired.
// Grade result: Solved(hardestRung) | Stalled | Contradiction (SOLVER_DESIGN.md
// §4.2). Stalled = no rung progresses and unsolved = needs guessing = the
// generator's reject signal.
//
// FIXTURE DISCIPLINE. Every solvable fixture is machine-verified unique via
// KillerSolver.countSolutions == 1 on THE EXACT puzzle graded — never a
// same-shape copy — so a subtly-wrong fixture fails the gate rather than
// grading hollow.
// ═══════════════════════════════════════════════════════════════════════════

final _six = GridConfig.six();

const _solved6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 3, 1, 5, 6, 4,
  5, 6, 4, 2, 3, 1,
  3, 4, 5, 6, 1, 2,
  6, 1, 2, 3, 4, 5,
];

const _solver = KillerSolver();

/// A technique that places a fixed cell/value when a condition holds. Used to
/// drive the ladder deterministically in the running-max test — the only way
/// to prove "hardest is a running max, not the last-fired rung" with full
/// control over the firing order.
class _Stub implements Technique {
  _Stub(this.name, this._cell, this._value, this._fireWhen);

  @override
  final String name;
  final (int, int) _cell;
  final int _value;
  final bool Function(CandidateGrid) _fireWhen;

  @override
  bool apply(CandidateGrid grid) {
    if (grid.board.isEmpty(_cell.$1, _cell.$2) && _fireWhen(grid)) {
      grid.place(_cell.$1, _cell.$2, _value);
      return true;
    }
    return false;
  }
}

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // RUNNING MAX — the property that had to be right. A hard rung fires mid-
  // solve, cheaper rungs finish AFTER it, and the grade is the HARD rung, not
  // the last-fired cheap one.
  //
  // Board: _solved6 with (0,0) and (0,1) blanked. Stub ladder:
  //   rung 5 stub → places (0,0)=1, fires while (0,0) empty
  //   rung 2 stub → places (0,1)=2, fires only AFTER (0,0) is filled
  // So rung 5 fires first, then rung 2 fires last and completes the board.
  // hardest must be 5 (max), not 2 (last). A last-fired implementation reports
  // 2 and fails here.
  // ═════════════════════════════════════════════════════════════════════════
  group('hardest rung is a running max, not last-fired', () {
    KillerPuzzle twoBlank() {
      final board = Board.fromList(_six, _solved6)
        ..setValue(0, 0, 0)
        ..setValue(0, 1, 0);
      return KillerPuzzle(config: _six, cages: const [], board: board);
    }

    test('rung 5 fires first, rung 2 finishes, graded at 5', () {
      final ladder = <(int, Technique)>[
        (2, _Stub('low', (0, 1), 2, (g) => !g.board.isEmpty(0, 0))),
        (5, _Stub('high', (0, 0), 1, (g) => true)),
      ];
      final result = Grader(ladder: ladder).grade(twoBlank());

      expect(result, isA<Solved>());
      expect((result as Solved).hardestRung, 5,
          reason: 'rung 2 fired LAST, but rung 5 was the hardest required');
      expect(result.board.toCellList(), _solved6,
          reason: 'the stubs solved it correctly');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // END-TO-END on a real, provably-unique puzzle. Rows 0-4 are 1-cell cages
  // (givens); row 5 is one 6-cell cage summing to 21. Only one row is free and
  // it is column-forced, so the puzzle is unique with no swap ambiguity — and
  // the countSolutions gate proves it on the graded object itself.
  // ═════════════════════════════════════════════════════════════════════════
  group('grades a real unique puzzle to Solved', () {
    KillerPuzzle easy() {
      final cages = <Cage>[
        for (int r = 0; r < 5; r++)
          for (int c = 0; c < 6; c++)
            Cage(_six, [(r, c)], _solved6[r * 6 + c]),
        Cage(_six, [for (int c = 0; c < 6; c++) (5, c)], 21),
      ];
      return KillerPuzzle(config: _six, cages: cages, board: Board.empty(_six));
    }

    test('the fixture is unique (machine-verified on the graded puzzle)', () {
      expect(_solver.countSolutions(easy()), isA<UniqueSolution>());
    });

    test('the full ladder solves it, and the solution is correct', () {
      final puzzle = easy();
      expect(_solver.countSolutions(puzzle), isA<UniqueSolution>(),
          reason: 'gate before grading');

      final result = Grader().grade(puzzle);
      expect(result, isA<Solved>());
      expect((result as Solved).board.toCellList(), _solved6);
    });

    test('grading does not mutate the puzzle', () {
      final puzzle = easy();
      Grader().grade(puzzle);
      expect(puzzle.board.isEmpty(0, 0), isTrue,
          reason: 'the grader works on a copy');
    });

    test('is deterministic — same puzzle, same verdict', () {
      final a = Grader().grade(easy());
      final b = Grader().grade(easy());
      expect(a, isA<Solved>());
      expect((a as Solved).hardestRung, (b as Solved).hardestRung);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // STALLED — a puzzle with no deductive path. No cages, no givens: nothing can
  // fire on the first pass, so the grade is Stalled (needs guessing). This is
  // what the generator rejects.
  // ═════════════════════════════════════════════════════════════════════════
  group('Stalled when no rung can progress', () {
    test('an empty, cageless puzzle stalls immediately', () {
      final puzzle =
          KillerPuzzle(config: _six, cages: const [], board: Board.empty(_six));
      expect(Grader().grade(puzzle), isA<Stalled>());
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // CONTRADICTION — an inconsistent puzzle. A 2-cell cage summing to 17 admits
  // only {8,9}; stripping 8 and 9 from one cell empties it, and rung 1 empties
  // the other. The grader must report Contradiction, not lie.
  // ═════════════════════════════════════════════════════════════════════════
  group('Contradiction on an impossible cage', () {
    test('an emptied cell surfaces as Contradiction', () {
      final nine = GridConfig.classic9();
      final board = Board.empty(nine)
        // Fill (0,1)'s peers so 8 and 9 are eliminated from it, leaving the
        // {8,9} cage with no way to complete.
        ..setValue(0, 2, 8)
        ..setValue(1, 0, 9);
      final puzzle = KillerPuzzle(
        config: nine,
        cages: [Cage(nine, [(0, 0), (0, 1)], 17)],
        board: board,
      );
      expect(Grader().grade(puzzle), isA<Contradiction>());
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // implementedRungs — which rungs this grader can REPORT. Added for the
  // generator's unsatisfiable-tier pre-check (Commit R2), which intersects it
  // with TierTable.rungsFor and throws when the result is empty.
  //
  // Derived from the INSTANCE's ladder, never a hardcoded list: an ablated
  // ladder must report truthfully, which is what Commit S's ablation test
  // depends on.
  //
  // RUNG 0 is always present, and NOT because it is a ladder entry — it never
  // is. It is present because `grade` can genuinely emit Solved(0, ...) when
  // the puzzle is already complete and no technique ever fires. Omitting it
  // would make the query lie about what this grader can report. That
  // reachability is not taken on faith; it is asserted below.
  // ═════════════════════════════════════════════════════════════════════════
  group('implementedRungs', () {
    // A technique that never fires — ladder shape is all these tests need.
    _Stub inert(String name) => _Stub(name, (0, 0), 1, (_) => false);

    test('the default ladder reports rungs 0-5', () {
      expect(Grader().implementedRungs, {0, 1, 2, 3, 4, 5});
    });

    test('rung 6 is ABSENT — this is why 9x9 Expert is unsatisfiable', () {
      expect(Grader().implementedRungs, isNot(contains(6)),
          reason: 'chains/advanced are deferred; the tier-table slot is ready '
              'but nothing fires there');
    });

    test('derives from the INSTANCE ladder, not a constant', () {
      // The load-bearing one. A two-rung ablated ladder reports exactly its
      // own rungs plus 0 — proving in a single assertion both that the query
      // follows the ladder it was given AND that 0 is present without being a
      // ladder entry.
      final ablated = Grader(ladder: [
        (2, inert('low')),
        (5, inert('high')),
      ]);
      expect(ablated.implementedRungs, {0, 2, 5});
    });

    test('an empty ladder still reports {0}', () {
      // The degenerate case, and the sharpest statement of where 0 comes
      // from: with no techniques at all, 0 is the only reportable rung.
      expect(Grader(ladder: const []).implementedRungs, {0});
    });

    test('tracks defaultLadder rather than restating it', () {
      // Derived, not duplicated: adding a rung to defaultLadder must show up
      // here automatically. Computed from the ladder itself, so this cannot
      // drift from the source.
      expect(
        Grader().implementedRungs,
        {0, ...Grader.defaultLadder.map((entry) => entry.$1)},
      );
    });

    test('grade CAN emit rung 0 — so including it is not a lie', () {
      // Closes the gap that would otherwise make rung-0's inclusion an
      // unverified claim. An ALREADY-COMPLETE board is solved before any
      // technique is consulted, so the running max is still 0 when grade
      // returns. If a future change made Solved(0, ...) unreachable, this
      // fails and the inclusion above must be revisited.
      final puzzle = KillerPuzzle(
        config: _six,
        cages: const [],
        board: Board.fromList(_six, _solved6),
      );
      final result = Grader().grade(puzzle);
      expect(result, isA<Solved>());
      expect((result as Solved).hardestRung, 0,
          reason: 'no technique fired — the board arrived solved');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // S-a — REAL HARD-RUNG GRADING, PROVEN BY ABLATION.
  //
  // This group discharges the obligation the comment that stood here used to
  // defer ("real hard-rung grading is owed"). Until now the grader's ability
  // to require and credit a hard rung was proven only by the _Stub ladder in
  // the running-max group above — stubs prove the CONTROL FLOW, not that any
  // real technique is ever genuinely needed. A hand-authored no-givens hard
  // fixture is not the answer either, and that was measured, not guessed:
  // givens tight enough to force uniqueness turn the target cell into a naked
  // single (so the hard rung never fires), and sparse enough to force the
  // Rule of 45 and uniqueness goes fragile. Both hand-built attempts failed
  // the countSolutions == 1 gate. A GENERATED puzzle is unique by
  // construction, which is why this test had to wait for Commit R2.
  //
  // THE SUBJECT IS THE GRADER, not the generator — which is why this lives
  // here and not in killer_generator_test.dart. The generator is only the
  // fixture supplier.
  //
  // ── Why the ablation is DETERMINISTICALLY Stalled, not merely likely ─────
  //
  // `grade` is break-and-restart: on any success it records the rung and
  // restarts the ladder from the cheapest end. So a hard rung can only ever
  // fire at a moment when every cheaper rung is exhausted. Remove that rung
  // and the fixpoint reaches exactly that state with nothing left to fire —
  // no progress, not solved — which is the definition of Stalled. The hard
  // rung was therefore REQUIRED, not merely fired: no cheaper route to the
  // solution exists, because the ladder already tried every cheaper rung at
  // that point and failed.
  //
  // ── Why BOTH the seed AND the attempt count are pinned ──────────────────
  //
  // The seed alone does not identify the puzzle. It identifies an RNG STREAM,
  // and the puzzle is whatever that stream happens to produce after N
  // rejected attempts. Any future change to SolvedGridBuilder's or
  // CagePartitioner's draw order shifts the stream, and this fixture would
  // silently become a DIFFERENT Hard puzzle at the same seed — one the
  // ablation was never built around. It would very likely still pass (most
  // Hard puzzles need rung 5), and that is exactly the danger: a green test
  // grading something nobody chose. The attempt count is the tripwire ON the
  // stream, and the cage count is a second, cheaper identity check. If either
  // fires, re-derive the fixture deliberately — do not just update the number.
  // ═════════════════════════════════════════════════════════════════════════
  group('a GENERATED hard puzzle REQUIRES its hard rung (ablation)', () {
    // PINNED FIXTURE IDENTITY — measured, not chosen. These are the values
    // the [discovery] print emitted for seed 7, and the identity test below
    // is the tripwire on them. They are not tuning knobs: if one fires, the
    // RNG stream moved and the fixture must be re-derived deliberately.
    const int hardSeed = 7;
    const int pinnedAttempts = 152;
    const int pinnedCages = 11;

    // The hard rung is DERIVED from the tier table, never chosen by hand:
    // it is the rung that grades to Hard at this grid size AND that the
    // grader can actually report. On 6x6 that intersection is exactly {5}
    // (rung 6 would also clamp to Hard, but it is unbuilt), so the ablated
    // rung is RuleOf45MultiRegion. Asserted below rather than assumed — if
    // the table is recalibrated in Commit T, that assertion is where this
    // group learns about it.
    final hardRungs = const TierTable()
        .rungsFor(Difficulty.hard, _six)
        .intersection(Grader().implementedRungs);

    // One generation, shared by the group — the fixture is deterministic, so
    // regenerating per test would only cost time.
    late final GeneratedPuzzle fixture;
    late final int hardRung;

    setUpAll(() {
      // ORDER MATTERS: generate and PRINT before anything that can throw.
      // The whole discovery mechanism depends on this line reaching stdout
      // even when a later assertion fails — and a setUpAll that threw before
      // printing would leave nothing to pin. `hardRungs.single` below is the
      // only other throwing operation here, so it goes after.
      fixture = KillerGenerator()
          .generate(config: _six, difficulty: Difficulty.hard, seed: hardSeed);
      print('[discovery] hard 6x6 seed $hardSeed: '
          'attempts=${fixture.stats.attempts} '
          'cages=${fixture.puzzle.cages.length} '
          'hardestRung=${fixture.hardestRung} '
          'solvedGrids=${fixture.stats.solvedGridsUsed} '
          // Commit S-c1a budget calibration: 152 accepted attempts means ~152
          // in-loop uniqueness calls, so this is a real tail sample and not a
          // single hand-built fixture.
          'maxUniquenessNodes=${fixture.stats.maxUniquenessNodes} '
          'abandoned=${fixture.stats.abandoned}');

      hardRung = hardRungs.single;
    });

    test('the ablated rung is DERIVED as {5}, not hand-picked', () {
      expect(hardRungs, {5},
          reason: 'Hard on 6x6 is rung 5 (multi-region innies/outies); rung 6 '
              'clamps to Hard too but is unbuilt, so it is not reportable');
    });

    test('the fixture is UNIQUE — re-verified on the graded object itself',
        () {
      // Fixture discipline (see this file's header): the puzzle that gets
      // graded is the puzzle that gets uniqueness-checked, never a same-shape
      // copy. This is what a hand-authored hard fixture could not satisfy.
      expect(_solver.countSolutions(fixture.puzzle), isA<UniqueSolution>());
    });

    test('the FULL ladder solves it, at the hard rung as the running max', () {
      final result = Grader().grade(fixture.puzzle);
      expect(result, isA<Solved>());

      final solved = result as Solved;
      expect(solved.hardestRung, hardRung,
          reason: 'a real puzzle, graded at rung $hardRung by real techniques '
              '— no stubs involved');
      expect(solved.board.toCellList(), fixture.solution.toCellList(),
          reason: 'and it reached the right solution');
    });

    test('ABLATED: without rung 5 the same puzzle STALLS', () {
      // The load-bearing assertion. Stalled means no rung progressed and the
      // puzzle is unsolved — so rung 5 was REQUIRED, not merely fired.
      final ablated = Grader(
          ladder: Grader.defaultLadder
              .where((entry) => entry.$1 != hardRung)
              .toList());

      expect(ablated.grade(fixture.puzzle), isA<Stalled>(),
          reason: 'every cheaper rung is present and none of them can finish '
              'this puzzle — that is what "the hard rung was required" means');
    });

    test('the ablation actually TOOK — the ladder really lost rung 5', () {
      // Guards the guard. If `where` silently matched nothing, the test above
      // would grade with the full ladder and pass while proving nothing.
      // implementedRungs derives from the INSTANCE ladder (see the group
      // above), so it answers truthfully here.
      final ablated = Grader(
          ladder: Grader.defaultLadder
              .where((entry) => entry.$1 != hardRung)
              .toList());

      expect(ablated.implementedRungs, isNot(contains(hardRung)));
      expect(Grader().implementedRungs, contains(hardRung),
          reason: 'and the default ladder still has it');
      expect(ablated.ladder.length, lessThan(Grader.defaultLadder.length));
    });

    test('rung 5 is what makes this puzzle Hard — the tier signal', () {
      expect(const TierTable().tierFor(hardRung, _six), Difficulty.hard);
      expect(fixture.difficulty, Difficulty.hard);
    });

    // THE TRIPWIRE. Asserts nothing about grading — it asserts that the
    // puzzle every test above graded is the one this ablation was built
    // around. If it fires, the RNG stream moved: re-derive the fixture
    // deliberately (see the seed-AND-attempts rationale at the top of the
    // group), never just refresh the numbers to match.
    test('the fixture is the exact puzzle this ablation was built around', () {
      expect(fixture.seed, hardSeed);
      expect(fixture.stats.attempts, pinnedAttempts,
          reason: 'the RNG stream shifted — this is a DIFFERENT puzzle now. '
              'Re-derive the fixture deliberately; do not just update this.');
      expect(fixture.puzzle.cages.length, pinnedCages,
          reason: 'second identity check on the same stream');
    });
  });
}
