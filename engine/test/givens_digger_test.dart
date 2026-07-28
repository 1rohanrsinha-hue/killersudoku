import 'dart:math';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE CAGE-AWARE DIG — the hole-digging TRANSFER_MANIFEST.md deleted from the
// Splendid port ("Killer has no givens"), returning cage-aware because givens
// are the difficulty dial for the easier tiers (docs/givens_sweep.md).
//
// ⚠️ WHAT THIS SUITE IS GUARDING. The dig's whole job is to remove givens
// WITHOUT ever crossing from unique to multiple. A dig that removes one cell
// too many produces a puzzle with two solutions, which is CLAUDE.md's single
// most important correctness rule failing — and it fails SILENTLY, because a
// non-unique puzzle looks exactly like a unique one until a player fills it
// in two different ways. So every "stays unique" claim here is re-adjudicated
// by an INDEPENDENT KillerSolver call against the RETURNED puzzle, never
// inferred from the digger's own bookkeeping. The digger counting its own
// homework is not evidence.
//
// SCOPE: 6x6 throughout, matching killer_generator_test.dart's stance. The
// correctness properties are grid-size independent (the engine reads geometry
// from GridConfig), and 9x9's 4-22 s givens-free uniqueness calls belong to
// the sweep's measurement, not to a unit suite that must stay runnable. What
// the dig COSTS at 9x9 is the sweep's Bar 2, deliberately not asserted here.
//
// ⛔ NO src/ DEEP IMPORT. Both fixtures are golden literals, so this file
// needs only the `engine.dart` barrel — it calls neither SolvedGridBuilder
// (the classic, cage-blind builder) nor CagePartitioner, and therefore adds no
// importer to containment seam 3 and no reader of the FROZEN pair.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts test/givens_digger_test.dart
// ═══════════════════════════════════════════════════════════════════════════

final _six = GridConfig.six();

/// The adjudicator. DELIBERATELY a separate instance from whatever solver a
/// [GivensDigger] under test was constructed with: when a test starves the
/// digger's solver, this one must stay healthy or the check would inherit the
/// very blindness it is meant to detect.
const _adjudicator = KillerSolver();

// ── THE FIXTURES ───────────────────────────────────────────────────────────
//
// Both are GOLDEN LITERALS, derived once from the real pipeline (a throwaway
// probe, seed 1, 6x6) and frozen here. Literals rather than live calls for
// three reasons: this file then needs no src/ import; the fixtures cannot
// drift when the FROZEN partitioner is eventually unfrozen; and a dig test
// whose input is regenerated per run is a dig test whose failures are not
// reproducible.
//
// ⭐ THEY SHARE ONE SOLVED GRID AND DIFFER ONLY IN PARTITION. That is not a
// coincidence to be tidied away — it is what makes the pair a controlled
// comparison. Every behavioural difference below is attributable to the cage
// layout alone, because the digits underneath are identical.

/// The solved grid both fixtures were built from, row-major.
const _solutionCells = <int>[
  5, 3, 6, 4, 2, 1, //
  4, 1, 2, 5, 6, 3, //
  3, 6, 5, 1, 4, 2, //
  1, 2, 4, 6, 3, 5, //
  6, 5, 3, 2, 1, 4, //
  2, 4, 1, 3, 5, 6, //
];

/// **F1 — UNIQUE givens-free.** Straight off `KillerGenerator.generate` (6x6,
/// Easy, seed 1), so it passed the real uniqueness gate to exist at all. It
/// digs all the way to zero givens with no removal ever rejected — which is
/// what makes it the fixture for "the dig reaches its target and the result is
/// still unique", and the fixture for the N=0 anchor column.
///
/// Encoding: `[sum, r,c, r,c, ...]`.
const _f1Cages = <List<int>>[
  [6, 0, 4, 0, 5, 1, 5],
  [10, 0, 2, 0, 3],
  [10, 1, 4, 2, 4],
  [11, 2, 5, 3, 4, 3, 5, 4, 4],
  [15, 4, 5, 5, 4, 5, 5],
  [6, 1, 3, 2, 3],
  [6, 5, 0, 5, 1],
  [3, 1, 1, 1, 2],
  [8, 0, 0, 0, 1],
  [7, 1, 0, 2, 0],
  [14, 2, 1, 2, 2, 3, 0, 3, 1],
  [14, 4, 0, 4, 1, 4, 2],
  [10, 3, 2, 3, 3],
  [6, 4, 3, 5, 2, 5, 3],
];

/// **F2 — NOT unique givens-free.** A Hard-profile partition (bigger, sparser
/// cages: fewer sum constraints, so the partition is less likely to be
/// uniquely determined — the HY profile inversion's own mechanism) over the
/// same solved grid. With an empty board it has MULTIPLE solutions.
///
/// ⚠️ **THIS FIXTURE IS THE ONLY REASON THE GATE CAN BE OBSERVED FIRING.** On
/// F1 every removal is legal all the way to zero, so a digger with NO GATE AT
/// ALL would pass every F1 test in this file. F2 is what distinguishes "the
/// dig removes cells" from "the dig removes cells it is allowed to remove".
/// Its non-uniqueness is asserted as an explicit PREMISE below rather than
/// assumed — see `the F2 premise`.
const _f2Cages = <List<int>>[
  [12, 4, 0, 5, 0, 5, 1],
  [11, 4, 1, 4, 2, 4, 3, 5, 2],
  [14, 5, 3, 5, 4, 5, 5],
  [14, 3, 2, 3, 3, 3, 4, 4, 4],
  [14, 1, 5, 2, 5, 3, 5, 4, 5],
  [9, 0, 4, 0, 5, 1, 4],
  [12, 1, 2, 2, 2, 2, 3, 2, 4],
  [18, 0, 1, 0, 2, 0, 3, 1, 3],
  [13, 0, 0, 1, 0, 2, 0, 3, 0],
  [9, 1, 1, 2, 1, 3, 1],
];

Board _solution() => Board.fromList(_six, _solutionCells);

List<Cage> _cages(List<List<int>> raw) => [
      for (final spec in raw)
        Cage(
          _six,
          [
            for (int i = 1; i < spec.length; i += 2) (spec[i], spec[i + 1]),
          ],
          spec[0],
        ),
    ];

/// A dig INPUT: cages + solution, board empty. The digger ignores the board it
/// is handed and reveals the solution itself, so an empty board here is the
/// honest shape — it is what the generator produces.
KillerPuzzle _fixture(List<List<int>> raw, {Board? solution}) => KillerPuzzle(
      config: _six,
      cages: _cages(raw),
      board: Board.empty(_six),
      solution: solution ?? _solution(),
    );

int _givenCount(Board board) {
  var n = 0;
  for (int r = 0; r < 6; r++) {
    for (int c = 0; c < 6; c++) {
      if (!board.isEmpty(r, c)) n++;
    }
  }
  return n;
}

/// Re-adjudicates [puzzle] with an independent, healthy solver.
SolutionCount _adjudicate(KillerPuzzle puzzle) =>
    _adjudicator.countSolutions(puzzle);

/// The same puzzle with cell ([row], [col]) additionally emptied.
KillerPuzzle _without(KillerPuzzle puzzle, int row, int col) {
  final board = puzzle.board.copy();
  board.setValue(row, col, 0);
  return puzzle.copyWith(board: board);
}

void main() {
  // ═════════════════════════════════════════════════════════════════════════
  // PREMISES — the anti-vacuity controls.
  //
  // Every "the gate fired" assertion below is worthless if F2 turns out to be
  // uniquely solvable givens-free: the dig would sail to zero, nothing would
  // ever be rejected, and the tests would pass while proving nothing. The F2
  // premise below fails LOUDLY in that case instead.
  // ═════════════════════════════════════════════════════════════════════════
  group('fixture premises', () {
    test('the F1 premise: unique givens-free', () {
      expect(_adjudicate(_fixture(_f1Cages)), isA<UniqueSolution>());
    });

    test('the F2 premise: NOT unique givens-free', () {
      // If this ever flips to UniqueSolution, the gate-fires tests below stop
      // testing anything and must be re-fixtured — not deleted.
      expect(_adjudicate(_fixture(_f2Cages)), isA<MultipleSolutions>());
    });

    test('both fixtures are complete partitions of the same solved grid', () {
      for (final raw in [_f1Cages, _f2Cages]) {
        final puzzle = _fixture(raw);
        expect(puzzle.isCompletePartition, isTrue);
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 1. A DUG PUZZLE STAYS UNIQUE — the headline property.
  // ═════════════════════════════════════════════════════════════════════════
  group('a puzzle dug to N stays unique', () {
    const digger = GivensDigger();

    for (final target in [20, 10, 4]) {
      test('F1 dug to $target givens is still unique', () {
        final outcome = digger.dig(
          puzzle: _fixture(_f1Cages),
          targetGivens: target,
          rng: Random(20260729),
        );

        expect(outcome, isA<DigSucceeded>());
        final dug = (outcome as DigSucceeded).puzzle;
        expect(_givenCount(dug.board), target);
        // ⚠️ INDEPENDENTLY re-adjudicated. This is the assertion the whole
        // mechanism exists to satisfy.
        expect(_adjudicate(dug), isA<UniqueSolution>());
      });
    }

    test('N=0 digs to a fully empty board — the sweep anchor column', () {
      // The N=0 column of docs/givens_sweep.md runs through this same code
      // path, with no special case: dig-to-zero succeeds exactly when the
      // partition is unique givens-free, which is F1 by construction.
      final outcome = digger.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 0,
        rng: Random(20260729),
      );

      expect(outcome, isA<DigSucceeded>());
      final dug = (outcome as DigSucceeded).puzzle;
      expect(_givenCount(dug.board), 0);
      expect(_adjudicate(dug), isA<UniqueSolution>());
    });

    test('every given is consistent with the stored solved grid', () {
      // The dig removes from a copy of the solution and never writes a digit,
      // so this holds by construction — asserted anyway because "never reveals
      // a digit not in the solution" is a stated gate of the sweep design, and
      // a gate nobody checks is a gate nobody has.
      final solution = _solution();
      final outcome = digger.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 12,
        rng: Random(4242),
      );

      final dug = (outcome as DigSucceeded).puzzle;
      var revealed = 0;
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          if (dug.board.isEmpty(r, c)) continue;
          revealed++;
          expect(dug.board.valueAt(r, c), solution.valueAt(r, c),
              reason: 'given at ($r,$c) is not the solution digit');
        }
      }
      expect(revealed, 12);
    });

    test('the returned puzzle is detached from the digger', () {
      // A returned board that still aliases the digger's working board would
      // let a later dig mutate a puzzle already handed out.
      final outcome = digger.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 8,
        rng: Random(1),
      ) as DigSucceeded;
      final before = outcome.puzzle.board.toCellList();

      digger.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 3,
        rng: Random(2),
      );

      expect(outcome.puzzle.board.toCellList(), before);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 2. THE GATE FIRES — a removal that would break uniqueness is refused.
  // ═════════════════════════════════════════════════════════════════════════
  group('a dig that would break uniqueness is rejected', () {
    const digger = GivensDigger();

    test('F2 cannot reach zero givens: DigExhausted, never a broken puzzle',
        () {
      final outcome = digger.dig(
        puzzle: _fixture(_f2Cages),
        targetGivens: 0,
        rng: Random(20260729),
      );

      expect(outcome, isA<DigExhausted>(),
          reason: 'F2 is not unique givens-free, so zero givens is '
              'unreachable and the dig must say so');
      final exhausted = outcome as DigExhausted;
      expect(exhausted.givensRemaining, greaterThan(0));
      expect(exhausted.stats.removalsRejected, greaterThan(0),
          reason: 'the gate must have refused at least one removal');
      // The consolation prize is still UNIQUE — it just is not at N.
      expect(_adjudicate(exhausted.bestEffort), isA<UniqueSolution>());
      expect(_givenCount(exhausted.bestEffort.board),
          exhausted.givensRemaining);
    });

    test('F2 dug to a reachable N is unique and has exactly N givens', () {
      final outcome = digger.dig(
        puzzle: _fixture(_f2Cages),
        targetGivens: 8,
        rng: Random(20260729),
      );

      expect(outcome, isA<DigSucceeded>());
      final dug = (outcome as DigSucceeded).puzzle;
      expect(_givenCount(dug.board), 8);
      expect(_adjudicate(dug), isA<UniqueSolution>());
    });

    test('every given left by an exhausted dig is individually non-removable',
        () {
      // ⭐ THE STRONG FORM, and the empirical check of the MONOTONICITY
      // argument the single-pass design rests on: a cell rejected early in a
      // pass was judged against a FULLER board, and removing givens can only
      // ever ADD solutions, so it must still be non-removable against the
      // final, sparser board. If any surviving given turns out to be freely
      // removable here, either the gate mis-fired or that argument is wrong —
      // and the single-pass design would be unsound.
      final outcome = digger.dig(
        puzzle: _fixture(_f2Cages),
        targetGivens: 0,
        rng: Random(20260729),
      ) as DigExhausted;

      // The property is only well-defined when nothing was left UNDECIDED: an
      // abandoned removal proves nothing either way, so it could leave a
      // removable given standing without any gate having mis-fired.
      expect(outcome.stats.removalsAbandoned, 0,
          reason: 'a healthy 6x6 dig should decide every removal');
      expect(outcome.givensRemaining, greaterThan(0));

      final best = outcome.bestEffort;
      for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 6; c++) {
          if (best.board.isEmpty(r, c)) continue;
          expect(_adjudicate(_without(best, r, c)), isA<MultipleSolutions>(),
              reason: 'given ($r,$c) survived the dig, so removing it must '
                  'break uniqueness — otherwise the gate refused a legal '
                  'removal');
        }
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 3. DETERMINISM — invariant #6.
  // ═════════════════════════════════════════════════════════════════════════
  group('the dig is deterministic under a seed', () {
    const digger = GivensDigger();

    test('same seed, same givens AND same cost', () {
      DigSucceeded run() => digger.dig(
            puzzle: _fixture(_f1Cages),
            targetGivens: 9,
            rng: Random(20260729),
          ) as DigSucceeded;

      final a = run();
      final b = run();

      expect(b.puzzle.board.toCellList(), a.puzzle.board.toCellList());
      // Cost too, not just the answer: two runs that agree on the board while
      // disagreeing on the work done would mean something outside the seed is
      // steering the search, which is the determinism regression this pins.
      expect(b.stats.uniquenessCalls, a.stats.uniquenessCalls);
      expect(b.stats.maxUniquenessNodes, a.stats.maxUniquenessNodes);
      expect(b.stats.removalsRejected, a.stats.removalsRejected);
      expect(b.stats.passes, a.stats.passes);
    });

    // ⚠️ THE CONVERSE IS DELIBERATELY NOT ASSERTED. "A different seed gives a
    // different given set" is not guaranteed — two shuffles can land on the
    // same locally-minimal set — so a test asserting it would flake. Absence
    // is intentional; do not "fix" it by adding one.
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 4. AN UNPROVEN VERDICT NEVER LICENSES A REMOVAL.
  // ═════════════════════════════════════════════════════════════════════════
  group('SearchAbandoned keeps the given', () {
    /// A digger whose solver runs out of nodes almost immediately. The point
    /// is not the number — it is that SearchAbandoned means NOTHING WAS
    /// PROVEN, and the natural sloppy gate (`verdict is! MultipleSolutions`)
    /// would read it as "still unique" and remove the cell anyway. That is
    /// invariant #1 failing in the only direction that ships a broken puzzle.
    const starved = GivensDigger(
      solver: KillerSolver(budget: SolverBudget(maxNodes: 1)),
    );

    test('a starved solver abandons removals and keeps those givens', () {
      final outcome = starved.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 0,
        rng: Random(20260729),
      );

      // F1 digs to zero with a healthy solver (asserted above), so a starved
      // run that cannot get there proves the abandonments actually blocked
      // removals rather than being cosmetic.
      expect(outcome, isA<DigExhausted>());
      final exhausted = outcome as DigExhausted;
      expect(exhausted.stats.removalsAbandoned, greaterThan(0));
      expect(exhausted.givensRemaining, greaterThan(0));

      // ⚠️ AND NOTHING UNSOUND SLIPPED THROUGH: whatever the starved digger
      // DID remove is re-adjudicated by a healthy solver.
      expect(_adjudicate(exhausted.bestEffort), isA<UniqueSolution>());
    });

    test('abandoned and rejected are counted in separate buckets', () {
      // Conflating "the gate refused this removal" with "the solver ran out of
      // nodes" is exactly the blended-number failure the sweep's B2d bar
      // forbids: the first is a fact about the puzzle, the second a fact about
      // the budget, and they imply opposite fixes.
      final starvedRun = starved.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 0,
        rng: Random(20260729),
      ) as DigExhausted;
      expect(starvedRun.stats.removalsAbandoned, greaterThan(0));
      expect(starvedRun.stats.removalsRejected, 0,
          reason: 'F1 has no legitimate rejections — every removal is legal, '
              'so anything counted here would be a mislabelled abandonment');

      final healthyRun = const GivensDigger().dig(
        puzzle: _fixture(_f2Cages),
        targetGivens: 0,
        rng: Random(20260729),
      ) as DigExhausted;
      expect(healthyRun.stats.removalsRejected, greaterThan(0));
      expect(healthyRun.stats.removalsAbandoned, 0);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 5. PRECONDITIONS AND MISUSE.
  // ═════════════════════════════════════════════════════════════════════════
  group('preconditions', () {
    const digger = GivensDigger();

    test('the fully-revealed board must adjudicate UNIQUE', () {
      // ⭐ THE CROSS-SOLVER-DISAGREEMENT GUARD, exercised live rather than
      // trusted. A complete, correct board is trivially unique — there is
      // nothing left to choose — so a failure here means the solution and the
      // cages disagree, i.e. the sums were computed from a different grid.
      // That is an ENGINE BUG, not a bad puzzle, so it throws.
      final wrong = _solution();
      wrong.setValue(0, 0, 1); // row 0 now holds 1 twice: not a solved grid

      expect(
        () => digger.dig(
          puzzle: _fixture(_f1Cages, solution: wrong),
          targetGivens: 10,
          rng: Random(1),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('a puzzle with no solution attached is rejected', () {
      final cageless = KillerPuzzle(
        config: _six,
        cages: _cages(_f1Cages),
        board: Board.empty(_six),
      );
      expect(
        () => digger.dig(
          puzzle: cageless,
          targetGivens: 10,
          rng: Random(1),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('targetGivens outside 0..totalCells is rejected', () {
      for (final bad in [-1, 37]) {
        expect(
          () => digger.dig(
            puzzle: _fixture(_f1Cages),
            targetGivens: bad,
            rng: Random(1),
          ),
          throwsA(isA<ArgumentError>()),
          reason: 'targetGivens $bad is not a reachable given count',
        );
      }
    });

    test('targetGivens == totalCells returns the fully revealed grid', () {
      final outcome = digger.dig(
        puzzle: _fixture(_f1Cages),
        targetGivens: 36,
        rng: Random(1),
      );
      expect(outcome, isA<DigSucceeded>());
      expect(_givenCount((outcome as DigSucceeded).puzzle.board), 36);
      expect(outcome.stats.removalsAccepted, 0);
    });

    test('maxPasses must be at least 1', () {
      expect(
        () => digger.dig(
          puzzle: _fixture(_f1Cages),
          targetGivens: 10,
          rng: Random(1),
          limits: const DigLimits(maxPasses: 0),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
