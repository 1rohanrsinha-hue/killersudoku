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
// SCOPE: 6×6 only. 9×9 generation is Commit S, where cost is the subject.
// The Expert pre-check tests below DO name 9×9, which is deliberate and
// cheap: the pre-check throws with ZERO loop iterations, so no 9×9 puzzle is
// ever generated there.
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
        expect(_solver.countSolutions(g.puzzle), 1);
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

      expect(_solver.countSolutions(g.puzzle), 1,
          reason: 'with cages: unique');

      final cageless = KillerPuzzle(
        config: _six,
        cages: const [],
        board: Board.empty(_six),
      );
      expect(_solver.countSolutions(cageless, limit: 2), 2,
          reason: 'without cages: ambiguous — so the cages are load-bearing');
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
}
