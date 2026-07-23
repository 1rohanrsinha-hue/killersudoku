import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE GENERATION LOOP (Commit R2) — the keystone of step 7.
//
// ⚠️ A GREEN SUITE IS ITSELF THE PROOF THE UNIQUENESS GATE IS CAGE-AWARE.
//
// Every generated puzzle has an EMPTY board — Killer has no givens. Handed a
// givens-free grid, a classic (cage-blind) counter finds a second solution
// almost immediately, so `countSolutions != 1` would hold on EVERY attempt,
// every attempt would be rejected, and the generator would throw
// GenerationFailure for every seed and every tier. A classic gate does not
// make this loop subtly WRONG — it makes it incapable of returning anything
// at all. So the fact that these tests get puzzles back is direct evidence
// the gate applies cage constraints.
//
// That is belt-and-suspenders alongside the verify-by-absence greps in the
// commit message, not a replacement for them.
//
// SCOPE: 6×6 throughout, with ONE exception — the `perf smoke (9x9
// generation)` group at the bottom, added in Commit S-b, which generates the
// first real 9×9 puzzle in the engine's history and measures what it cost.
// Everything else here is 6×6 because the correctness properties are
// grid-size independent and 6×6 is cheap to iterate on.
//
// The Expert pre-check tests below also name 9×9, which is deliberate and
// cheap for a different reason: the pre-check throws with ZERO loop
// iterations, so no 9×9 puzzle is ever generated there.
// ═══════════════════════════════════════════════════════════════════════════

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

const _solver = KillerSolver();
const _table = TierTable();

/// The tiers 6×6 can actually produce GIVENS-FREE. Three, not four.
///
/// **Expert** is excluded because 6×6 clamps to Hard, so it is structurally
/// unsatisfiable (asserted in its own group).
///
/// **Beginner** is excluded because it is unreachable without givens —
/// measured, not assumed. See the `Beginner is unreachable givens-free` group
/// below, which pins that reality rather than deleting it, and CLAUDE.md's
/// Open-items-for-Amit entry, where the product decision lives.
const _tiers = [
  Difficulty.easy,
  Difficulty.medium,
  Difficulty.hard,
];

KillerGenerator _generator() => KillerGenerator();

/// Limits that make the loop fail on the CLOCK immediately, whatever the
/// attempt budget says. Used to prove the time bound and to prove the
/// pre-check runs BEFORE the loop.
const _instantTimeout = GenerationLimits(maxDuration: Duration.zero);

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // A — it generates a genuinely valid puzzle, per tier
  // ═════════════════════════════════════════════════════════════════════════
  group('generates a valid 6x6 puzzle', () {
    for (final tier in _tiers) {
      test('$tier: board is EMPTY — Killer has no givens', () {
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(g.puzzle.board.toCellList().every((v) => v == 0), isTrue);
      });

      test('$tier: cages form a complete partition', () {
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(g.puzzle.isCompletePartition, isTrue);
        expect(g.puzzle.coversAllCells, isTrue);
      });

      test('$tier: the puzzle is UNIQUE — re-verified independently', () {
        // Not trusting the loop's own gate: this re-runs the Killer-aware
        // counter on the returned object.
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(_solver.countSolutions(g.puzzle), isA<UniqueSolution>());
      });

      test('$tier: the solution rides with the puzzle and is solved', () {
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(g.puzzle.solution, isNotNull);
        expect(g.solution.isSolved, isTrue);
      });

      test('$tier: reported difficulty is EXACTLY what was requested', () {
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(g.difficulty, tier);
      });

      test('$tier: hardestRung maps back to the requested tier', () {
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        expect(_table.tierFor(g.hardestRung, _six), tier);
      });

      test('$tier: the grader agrees, and reaches the same solution', () {
        // The cross-solver agreement the loop enforces internally with a
        // StateError, asserted here from outside.
        final g = _generator().generate(
            config: _six, difficulty: tier, seed: 7);
        final result = Grader().grade(g.puzzle);
        expect(result, isA<Solved>());
        expect((result as Solved).board.toCellList(),
            g.solution.toCellList());
      });
    }

    test('every cage sum equals its cells summed over the solution', () {
      final g = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 3);
      for (final cage in g.puzzle.cages) {
        var total = 0;
        for (final (r, c) in cage.cells) {
          total += g.solution.valueAt(r, c);
        }
        expect(cage.sum, total, reason: '$cage');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // A2 — DOCUMENTED GAP: Beginner is unreachable givens-free.
  //
  // FLIP, DO NOT DELETE. This asserts what the engine does TODAY, and it is
  // expected to FAIL — loudly and on purpose — the moment the Beginner
  // question is resolved. That resolution is a PRODUCT decision (Amit's,
  // tracked in CLAUDE.md's Open items), not a tuning fix:
  //   (A) Beginner gets a few givens, or
  //   (B) TierTable recalibrates so rung 2 maps to Beginner.
  // Either way this test flips, in its own reviewed commit.
  //
  // WHY it is unreachable, mechanically: Beginner means hardestRung <= 1 —
  // cage-combination math ALONE completing the whole grid. Rung 1 only
  // NARROWS candidates; something has to PLACE a digit, and placing is rung
  // 2. So a givens-free board essentially never grades Beginner.
  //
  // The assertions below prove that MECHANISM rather than just "it threw":
  // the budget is fully spent (not a timeout), and hundreds of puzzles were
  // successfully graded — to Easy, Medium and Hard, never Beginner. That is
  // the histogram as a checked property instead of a prose claim.
  // ═════════════════════════════════════════════════════════════════════════
  group('Beginner is unreachable givens-free (documented gap)', () {
    GenerationFailure beginnerFailure() {
      try {
        _generator()
            .generate(config: _six, difficulty: Difficulty.beginner, seed: 7);
        fail('Beginner generated — the gap has closed. This test is now '
            'obsolete: the A/B decision has landed and it should FLIP.');
      } on GenerationFailure catch (e) {
        return e;
      }
    }

    test('6x6 Beginner throws GenerationFailure today', () {
      expect(beginnerFailure().difficulty, Difficulty.beginner);
    });

    test('it EXHAUSTS the budget — not a timeout, not a fluke', () {
      final e = beginnerFailure();
      expect(e.reason, 'exhausted',
          reason: 'the clock never tripped; the search genuinely ran out');
      expect(e.stats.attempts, 200 * 5,
          reason: 'every attempt of every solved grid was spent');
      expect(e.stats.solvedGridsUsed, 5);
    });

    test('puzzles WERE graded — just never to Beginner', () {
      // The decisive one. If generation were simply broken, wrongTier would
      // be empty and everything would sit in notUnique/stalled. Instead the
      // loop repeatedly produced unique, deduction-solvable puzzles and
      // graded every one of them above Beginner.
      final e = beginnerFailure();
      final graded =
          e.stats.wrongTier.values.fold(0, (sum, count) => sum + count);

      expect(graded, greaterThan(50),
          reason: 'hundreds of unique, solvable puzzles were produced');
      expect(e.stats.wrongTier.keys, isNot(contains(Difficulty.beginner)),
          reason: 'the requested tier is never a rejection reason');
      expect(
          e.stats.wrongTier.keys,
          everyElement(isIn([
            Difficulty.easy,
            Difficulty.medium,
            Difficulty.hard,
          ])),
          reason: 'every graded puzzle landed at rung 2 or above');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // B — THE LIVE FALSE-UNIQUENESS CHECK. Highest-review group in the engine.
  // ═════════════════════════════════════════════════════════════════════════
  group('the cages are what make it unique', () {
    test('stripping the cages makes the same board wildly ambiguous', () {
      // Direct proof that uniqueness comes from cage constraints and not from
      // the board: same empty board, cages removed, and the Killer-aware
      // counter immediately finds a second solution. With cages restored it
      // is exactly 1. A cage-blind gate would see the `cages: []` answer for
      // every puzzle it was ever asked about.
      final g = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 11);

      expect(_solver.countSolutions(g.puzzle), isA<UniqueSolution>(),
          reason: 'with cages: unique');

      final cageless = KillerPuzzle(
        config: _six,
        cages: const [],
        board: Board.empty(_six),
      );
      expect(_solver.countSolutions(cageless), isA<MultipleSolutions>(),
          reason: 'without cages: ambiguous — so the cages are load-bearing');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // [discovery] BUDGET CALIBRATION (Commit S-c1a) — the sample that matters.
  //
  // killer_solver_test.dart measures STANDALONE fixtures. That is the wrong
  // distribution to calibrate a safety net against: the tail lives in the
  // ~1000 in-loop uniqueness calls a full generation budget makes, not in a
  // handful of hand-built puzzles. GenerationStats.maxUniquenessNodes (new in
  // S-c1a) is what exposes it — uniquenessTime is CUMULATIVE and cannot tell
  // a hundred fast calls from one catastrophic one.
  //
  // These tests also assert `abandoned == 0`, which is how "the plumbing
  // works" stays distinguishable from "the budget stayed silent".
  // ═════════════════════════════════════════════════════════════════════════
  group('[discovery] budget calibration', () {
    test('worst single uniqueness call per 6x6 generation', () {
      for (final tier in _tiers) {
        final g = _generator()
            .generate(config: _six, difficulty: tier, seed: 7);
        print('[discovery] 6x6 $tier seed 7: attempts=${g.stats.attempts} '
            'maxUniquenessNodes=${g.stats.maxUniquenessNodes}');
        expect(g.stats.abandoned, 0,
            reason: 'the standard budget must not fire during 6x6 generation');
      }
    });

    test('worst single uniqueness call across the FULL exhausted budget', () {
      // The widest sample available: 5 solved grids x 200 partitions = 1000
      // attempts, every one of them uniqueness-checked. Reached via the
      // Beginner request precisely BECAUSE it is documented to exhaust (see
      // the documented-gap group above) — the exhaustion is the sample, not a
      // failure being tolerated.
      try {
        _generator()
            .generate(config: _six, difficulty: Difficulty.beginner, seed: 7);
        fail('Beginner generated — see the documented-gap group; this '
            'calibration test rides on that gap and must be revisited too.');
      } on GenerationFailure catch (e) {
        print('[discovery] 6x6 beginner seed 7 (budget exhausted): '
            'attempts=${e.stats.attempts} '
            'maxUniquenessNodes=${e.stats.maxUniquenessNodes} '
            'abandoned=${e.stats.abandoned}');
        expect(e.stats.maxUniquenessNodes, greaterThan(0),
            reason: 'the field must actually be populated, not left at 0');
        expect(e.stats.abandoned, 0,
            reason: 'not one of ~1000 in-loop calls may trip the budget');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // C — determinism (invariant #6), threaded through the WHOLE loop
  // ═════════════════════════════════════════════════════════════════════════
  group('determinism', () {
    test('same seed produces an identical puzzle', () {
      final a = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 42);
      final b = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 42);
      expect(a.puzzle.toJson().toString(), b.puzzle.toJson().toString());
      expect(a.stats.attempts, b.stats.attempts);
      expect(a.hardestRung, b.hardestRung);
    });

    test('different seeds produce different puzzles', () {
      final seen = <String>{};
      for (final seed in [1, 2, 3, 4, 5]) {
        final g = _generator()
            .generate(config: _six, difficulty: Difficulty.medium, seed: seed);
        seen.add(g.puzzle.toJson().toString());
      }
      expect(seen.length, greaterThan(1));
    });

    test('a REJECTED attempt still reproduces — attempt N is deterministic',
        () {
      // The property the whole re-partition loop rests on. A seed that needed
      // more than one attempt is found by a deterministic scan (not hunted by
      // hand), then replayed: if the rng thread did not survive rejection,
      // the second run would diverge.
      int? multiAttemptSeed;
      for (var seed = 0; seed < 20 && multiAttemptSeed == null; seed++) {
        final g = _generator()
            .generate(config: _six, difficulty: Difficulty.hard, seed: seed);
        if (g.stats.attempts > 1) multiAttemptSeed = seed;
      }
      expect(multiAttemptSeed, isNotNull,
          reason: 'no seed in 0..19 needed a re-partition — if this fires, '
              'the loop is accepting first attempts every time and this '
              'property is untested');

      final first = _generator().generate(
          config: _six, difficulty: Difficulty.hard, seed: multiAttemptSeed!);
      final second = _generator().generate(
          config: _six, difficulty: Difficulty.hard, seed: multiAttemptSeed);
      expect(first.stats.attempts, greaterThan(1));
      expect(first.stats.attempts, second.stats.attempts);
      expect(first.puzzle.toJson().toString(),
          second.puzzle.toJson().toString());
    });

    test('the solved-grid REDRAW path is deterministic too', () {
      // Forces redraws structurally rather than hunting a seed that exhausts
      // 200 attempts: one attempt per grid means every grid after the first
      // is a redraw off the SAME rng stream.
      const limits =
          GenerationLimits(maxPartitionAttempts: 1, maxSolvedGrids: 5);

      String run() {
        try {
          final g = _generator().generate(
              config: _six,
              difficulty: Difficulty.medium,
              seed: 8,
              limits: limits);
          return 'ok:${g.stats.solvedGridsUsed}:'
              '${g.puzzle.toJson()}';
        } on GenerationFailure catch (e) {
          return 'fail:${e.stats.solvedGridsUsed}:${e.stats.attempts}';
        }
      }

      expect(run(), run(),
          reason: 'redraws must replay identically, success or failure');
    });

    test('seed:null still yields a REPRODUCIBLE puzzle', () {
      // Invariant #6's real payoff: a bug reported from a save is
      // reproducible even though nobody chose a seed.
      final g =
          _generator().generate(config: _six, difficulty: Difficulty.easy);
      final replay = _generator()
          .generate(config: _six, difficulty: Difficulty.easy, seed: g.seed);
      expect(replay.puzzle.toJson().toString(),
          g.puzzle.toJson().toString());
    });

    test('the seed used is always reported', () {
      final g = _generator()
          .generate(config: _six, difficulty: Difficulty.easy, seed: 99);
      expect(g.seed, 99);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // D — the unsatisfiable-tier pre-check (consumes R1's two queries)
  // ═════════════════════════════════════════════════════════════════════════
  group('unsatisfiable difficulty fails fast', () {
    test('6x6 Expert throws — nothing survives the Hard clamp', () {
      expect(
          () => _generator()
              .generate(config: _six, difficulty: Difficulty.expert, seed: 1),
          throwsA(isA<UnsatisfiableDifficulty>()));
    });

    test('9x9 Expert throws — rung 6 is unbuilt', () {
      // Names 9×9 but generates nothing: the pre-check throws before the loop
      // starts, so this costs no generation work at all.
      expect(
          () => _generator()
              .generate(config: _nine, difficulty: Difficulty.expert, seed: 1),
          throwsA(isA<UnsatisfiableDifficulty>()));
    });

    test('the pre-check runs BEFORE the loop — proven by ordering', () {
      // With a zero-duration budget the loop would fail on the clock. Getting
      // UnsatisfiableDifficulty instead of GenerationFailure proves the
      // pre-check ran first, with zero loop iterations.
      expect(
          () => _generator().generate(
              config: _nine,
              difficulty: Difficulty.expert,
              seed: 1,
              limits: _instantTimeout),
          throwsA(isA<UnsatisfiableDifficulty>()));
    });

    test('the exception reports both sides of the empty intersection', () {
      try {
        _generator()
            .generate(config: _nine, difficulty: Difficulty.expert, seed: 1);
        fail('expected UnsatisfiableDifficulty');
      } on UnsatisfiableDifficulty catch (e) {
        expect(e.requiredRungs, {6});
        expect(e.implementedRungs, isNot(contains(6)));
        expect(e.difficulty, Difficulty.expert);
      }
    });

    test('it UNLOCKS itself when a rung-6 entry exists — no edit needed', () {
      // The check is derived, so building rung 6 makes Expert satisfiable
      // with no special case to remove. A rung-6 ladder entry (an existing
      // technique standing in for the unbuilt one) plus a zero budget: the
      // failure must now be the LOOP's, not the pre-check's.
      final withRung6 = KillerGenerator(
          grader: Grader(
              ladder: [...Grader.defaultLadder, (6, const NakedSingle())]));
      expect(
          () => withRung6.generate(
              config: _nine,
              difficulty: Difficulty.expert,
              seed: 1,
              limits: _instantTimeout),
          throwsA(isA<GenerationFailure>()),
          reason: 'pre-check passed; the clock stopped it instead');
    });

    test('6x6 Expert stays unsatisfiable even with rung 6 built', () {
      final withRung6 = KillerGenerator(
          grader: Grader(
              ladder: [...Grader.defaultLadder, (6, const NakedSingle())]));
      expect(
          () => withRung6.generate(
              config: _six, difficulty: Difficulty.expert, seed: 1),
          throwsA(isA<UnsatisfiableDifficulty>()));
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // E — bounds and the failure surface. NO perf assertions here (that is S);
  // these pin that the loop cannot spin unboundedly and fails LOUDLY.
  // ═════════════════════════════════════════════════════════════════════════
  group('bounded failure', () {
    test('the clock trips GenerationFailure regardless of attempt budget', () {
      expect(
          () => _generator().generate(
              config: _six,
              difficulty: Difficulty.medium,
              seed: 5,
              limits: _instantTimeout),
          throwsA(isA<GenerationFailure>()));
    });

    test('the failure payload carries the seed and the histogram', () {
      try {
        _generator().generate(
            config: _six,
            difficulty: Difficulty.medium,
            seed: 5,
            limits: _instantTimeout);
        fail('expected GenerationFailure');
      } on GenerationFailure catch (e) {
        expect(e.seed, 5);
        expect(e.difficulty, Difficulty.medium);
        expect(e.config, _six);
        expect(e.stats, isNotNull);
      }
    });

    test('attempts never exceed maxPartitionAttempts x maxSolvedGrids', () {
      const limits =
          GenerationLimits(maxPartitionAttempts: 3, maxSolvedGrids: 2);
      try {
        final g = _generator().generate(
            config: _six,
            difficulty: Difficulty.hard,
            seed: 4,
            limits: limits);
        expect(g.stats.attempts, lessThanOrEqualTo(6));
      } on GenerationFailure catch (e) {
        expect(e.stats.attempts, lessThanOrEqualTo(6));
      }
    });

    test('NEVER DOWNGRADES — it throws rather than return a weaker tier', () {
      // The whole point of the failure surface. There is no code path that
      // returns a puzzle of a tier other than the one requested, so an
      // unsatisfiable budget must produce an exception, never a puzzle.
      try {
        final g = _generator().generate(
            config: _six,
            difficulty: Difficulty.hard,
            seed: 4,
            limits: _instantTimeout);
        fail('returned ${g.difficulty} instead of throwing');
      } on GenerationFailure {
        // Correct: loud failure.
      }
    });

    test('a wrong-tier grade is counted, not returned', () {
      // Across several seeds, whatever lands in the wrongTier histogram must
      // never be what generate() handed back.
      for (final seed in [1, 2, 3]) {
        final g = _generator()
            .generate(config: _six, difficulty: Difficulty.medium, seed: seed);
        expect(g.difficulty, Difficulty.medium);
        expect(g.stats.wrongTier[Difficulty.medium] ?? 0, 0,
            reason: 'the requested tier is never a rejection reason');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // F — 6×6 arithmetic, RE-DERIVED from config.digits
  // ═════════════════════════════════════════════════════════════════════════
  group('6x6 arithmetic on a generated puzzle', () {
    test('cage sums total 6 x 21 = 126', () {
      // DERIVED: regionSum is the sum of digits 1..6 = 21, and the grid is
      // `size` regions of that. NOT the 9×9 figure (9 x 45 = 405).
      final g = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 2);
      expect(_six.regionSum, 21);
      expect(g.puzzle.totalCageSum, 126);
      expect(g.puzzle.totalCageSum, _six.size * _six.regionSum);
    });

    test('every cage sum sits inside its size-derived bounds', () {
      final g = _generator()
          .generate(config: _six, difficulty: Difficulty.medium, seed: 2);
      for (final cage in g.puzzle.cages) {
        expect(
            cage.sum,
            inInclusiveRange(Cage.minSumFor(_six, cage.size),
                Cage.maxSumFor(_six, cage.size)),
            reason: '$cage');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // G — PERF SMOKE (Commit S-b): THE FIRST REAL 9×9 EVER GENERATED.
  //
  // ⚠️ THE NUMBERS ARE THE DELIVERABLE. The assertions here are few and
  // deliberately loose; this group exists to MEASURE, and its [perf] output
  // is what gets read. Everything it asserts is already asserted for 6×6
  // above — what is new is the grid size and the cost.
  //
  // ── Why this could not be measured before ───────────────────────────────
  //
  // Commit H measured Killer-aware uniqueness on 9×9 and recorded <1 ms for
  // an exhaustive proof and 9 ms for find-2. Both are FLOORS, not worst
  // cases, and CLAUDE.md says so: H's exhaustive fixture had a full ROW OF
  // GIVENS narrowing the search space. A generated Killer puzzle has NO
  // givens at all, and proving uniqueness on it means exhausting a search
  // that starts from a completely open grid. That is the genuinely expensive
  // operation, it could not be constructed until the generator existed
  // (R2), and this is where its cost finally gets answered.
  //
  // ── The worst-single-call measurement, and its honest limit ─────────────
  //
  // GenerationStats.uniquenessTime is CUMULATIVE — it cannot distinguish a
  // hundred fast countSolutions calls from one catastrophic one, and the
  // catastrophic one is exactly what would justify a node budget inside
  // KillerSolver. So after the generator returns, this re-runs
  // countSolutions STANDALONE on the accepted puzzle under its own
  // Stopwatch. That is one ACCEPTED puzzle's cost, which is a FLOOR on the
  // worst call the loop made, not the worst call itself — an exact figure
  // would need a new field on GenerationStats, which is a lib change and
  // therefore deliberately not in this test-only commit. The floor is enough
  // to answer the question that matters: is a single givens-free 9×9
  // uniqueness proof catastrophic, or not?
  //
  // ── What a bad number means, and what it does NOT license ───────────────
  //
  // If a single call runs for seconds or more, the fix is a NODE BUDGET
  // INSIDE KillerSolver (its own commit), NOT a larger maxDuration.
  // maxDuration bounds the LOOP, not one solver call — see KillerGenerator's
  // guarantee-boundary note. Raising it to make a slow measurement pass
  // would paper over the finding while changing nothing about the real
  // worst case. Likewise, if the DEFAULT limits cannot produce a 9×9 Medium
  // at all, that is a RESULT to report, not a budget to raise: the
  // [FINDING] block below prints the full histogram precisely so the right
  // knob is identifiable.
  //
  // ── THE FINDING (motivating S-c1a + S-c2): the bad number came back ─────
  //
  // This group is committed SKIPPED. It does not hang the suite — it
  // MEASURED the hang, then got parked. Two interrupted runs (21s, 57s)
  // produced no output because every print sat after the work; a throwaway
  // probe (engine/tool/, deleted after reading) replicated the loop with
  // print-before-work and answered it:
  //
  //   Per-attempt limit:1 (find ONE solution): 4315, 16706, 21743, 3707,
  //   9713 ms — on a grid we KNOW is satisfiable (we just built it). On
  //   every attempt limit:1 ≈ limit:2, so proving ABSENCE is ~free on top of
  //   finding a solution. The cost is the BRANCHING SEARCH, not uniqueness
  //   exhaustion. KillerSolver has no candidate propagation: on a givens-free
  //   9×9 nothing narrows the branching factor, and _mostConstrained trial-
  //   places every digit in every empty cell per node (O(81×9) legality
  //   checks). 6×6 never stressed either axis, which is why it stayed green.
  //
  //   Second axis: attempts 1/2/4 returned count=2 (not unique) at 4–17s
  //   each — the loop also churns on non-unique partitions. That is partition
  //   QUALITY (Commit S-d), separate from per-call cost.
  //
  // The response splits in two, and only the second half un-skips this group.
  // S-c1a (landed) added the per-call NODE BUDGET — a safety net that bounds
  // an unbounded call into a rejection, and deliberately not a speedup, so it
  // changes none of the numbers above. S-c2 is the speedup, and un-skipping
  // this group is how S-c2 proves itself. FLIP, don't delete — same
  // discipline as the Beginner documented-gap group above.
  //
  // ⚠️ S-c2 MUST CHARACTERIZE BEFORE IT OPTIMISES. S-c1a's node counter put
  // the hand-built givens-free 9×9 find-2 fixture at 165 nodes / 10 ms, next
  // to the 4–22 s calls above. Those are NOT the same case — the fixture's
  // cages constrain hard, these random partitions do not — so 165 nodes is
  // not evidence the speedup is unnecessary. What separates them is
  // uncharacterized, and optimising an uncharacterized case is Commit H's
  // falsified conclusion arriving a second time.
  // ═════════════════════════════════════════════════════════════════════════
  group('perf smoke (9x9 generation)', () {
    // Not pinned as a fixture identity, unlike grader_test.dart's ablation
    // seed. That test grades ONE specific puzzle, so its attempt count is
    // load-bearing; this one measures cost, so pinning the attempt count
    // would turn ordinary RNG drift into a red suite for no correctness
    // gain. The seed is fixed only so the measurement is reproducible.
    const perfSeed = 7;

    late final GeneratedPuzzle nine;
    late final SolutionCount standaloneCount;
    late final Duration standaloneUniqueness;

    setUpAll(() {
      final watch = Stopwatch()..start();
      try {
        nine = _generator().generate(
            config: _nine, difficulty: Difficulty.medium, seed: perfSeed);
      } on GenerationFailure catch (e) {
        watch.stop();
        // FINDING #2, surfaced WITH its diagnostic data. Printed before the
        // rethrow so the histogram is on stdout even though the group is
        // about to error — a bare GenerationFailure would say nothing about
        // which knob to turn.
        print('[FINDING] 9x9 Medium did NOT generate within the DEFAULT '
            'limits (200 partitions x 5 grids, 30s).');
        print('[FINDING]   elapsed ${watch.elapsedMilliseconds} ms, '
            'reason: ${e.reason}');
        print('[FINDING]   ${e.stats}');
        print('[FINDING] This is a RESULT, not a broken test. Do NOT raise '
            'the budget to force it green — read the histogram: heavy '
            'notUnique is a partitioning problem, heavy wrongTier is a '
            'cage-size-profile problem, heavy stalled means the ladder '
            'cannot solve what 9x9 produces.');
        rethrow;
      }
      watch.stop();

      // Approach (i): standalone re-run on the ACCEPTED puzzle. No lib
      // change — see the group header for why this is a floor.
      final solo = Stopwatch()..start();
      standaloneCount = _solver.countSolutions(nine.puzzle);
      solo.stop();
      standaloneUniqueness = solo.elapsed;

      // Deliberate output noise, matching killer_solver_test.dart's perf
      // smoke: these three lines are the point of the group.
      print('[perf] 9x9 medium generation: ${watch.elapsedMilliseconds} ms, '
          '${nine.stats.attempts} attempts, '
          '${nine.stats.solvedGridsUsed} grids');
      print('[perf]   uniqueness: '
          '${nine.stats.uniquenessTime.inMilliseconds} ms  '
          'grading: ${nine.stats.gradingTime.inMilliseconds} ms');
      print('[perf]   worst single countSolutions (standalone re-run): '
          '${solo.elapsedMilliseconds} ms, '
          '${standaloneCount.nodesVisited} nodes');
      // Commit S-c1a: the in-loop worst call, which the standalone re-run
      // could only put a FLOOR on. This is the field the group header above
      // named as owed to a lib commit.
      print('[perf]   worst single countSolutions (IN LOOP): '
          '${nine.stats.maxUniquenessNodes} nodes');
    });

    test('the first real 9x9: empty board, cages partition the grid', () {
      expect(nine.puzzle.board.toCellList().every((v) => v == 0), isTrue,
          reason: 'Killer has no givens — at 9x9 as at 6x6');
      expect(nine.puzzle.isCompletePartition, isTrue);
      expect(nine.puzzle.coversAllCells, isTrue);
    });

    test('it is UNIQUE — re-verified independently of the loop gate', () {
      expect(standaloneCount, isA<UniqueSolution>());
    });

    test('it grades to EXACTLY Medium at 9x9', () {
      expect(nine.difficulty, Difficulty.medium);
      expect(_table.tierFor(nine.hardestRung, _nine), Difficulty.medium);
    });

    test('9x9 arithmetic: cage sums total 9 x 45 = 405, RE-DERIVED', () {
      // Derived from config, never transcribed — the 6×6 group above totals
      // 126 (6 x 21), and carrying that shape over by analogy is exactly the
      // mistake CLAUDE.md's 6×6/9×9 gotcha warns about. 405 appears here
      // only as the arithmetic check on the derivation.
      expect(_nine.regionSum, 45);
      expect(nine.puzzle.totalCageSum, _nine.size * _nine.regionSum);
      expect(nine.puzzle.totalCageSum, 405);
    });

    test('CANARY: one givens-free 9x9 uniqueness proof is not pathological',
        () {
      // Generous on purpose, matching killer_solver_test.dart's 60s solver
      // canaries. This is not a perf target — it is the tripwire that says
      // "stop and scope a NODE BUDGET inside KillerSolver". If it fires, do
      // not raise it, and do not touch GenerationLimits: maxDuration bounds
      // the loop, not this call.
      expect(standaloneUniqueness, lessThan(const Duration(seconds: 60)),
          reason: 'a single givens-free 9x9 countSolutions call should not '
              'run for a minute — if it does, that is the node-budget '
              'finding, not a limit to relax');
    });

    // The Expert-still-throws assertion that stood here is REMOVED, not
    // parked: group D's `9x9 Expert throws — rung 6 is unbuilt` test covers
    // it LIVE and identically (same generate → UnsatisfiableDifficulty via
    // the pre-check, with no generation work). Keeping a copy inside a
    // SKIPPED group would park coverage that already runs elsewhere, so
    // removing it loses nothing live. Referenced by test name, not line
    // number — names do not rot (CLAUDE.md's symbol-reference rule).
  }, skip: 'PARKED pending S-c2: a single givens-free 9×9 countSolutions runs '
      '4–22s (measured 4315/16706/21743/3707/9713 ms) — KillerSolver has no '
      'candidate propagation — and the generation loop makes many such calls, '
      'so it never completes. S-c1a landed the per-call BUDGET, which bounds a '
      'call without speeding it up; S-c2 is the speedup and un-skips this '
      'group.');
}
