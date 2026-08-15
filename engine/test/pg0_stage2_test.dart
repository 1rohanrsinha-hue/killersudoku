import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG0 — THE FEASIBILITY PROBE. STAGE 2: COST OF ONE ACCEPTED 9x9 MEDIUM.
//
// THE OPPOSITE SHAPE FROM STAGE 1, and deliberately so.
//
//   Stage 1 (pg0_feasibility_test.dart): maxPartitionAttempts=1, one attempt
//     per generate() call. Per-attempt cost visible; acceptance structurally
//     invisible. In 15 attempts at 250k nodes, ZERO produced a unique puzzle.
//   Stage 2 (this file): ONE generate() call per seed, running the FULL loop
//     to ACCEPTANCE, reading stats.attempts off the RETURNED puzzle.
//
// Stage 1's zero-acceptance result is not a defect — it is the reason this
// file exists. A single random givens-free 9x9 partition is almost never
// uniquely solvable, which is exactly why the real loop tries up to 200
// partitions per solved grid to find the rare one that pins a unique
// solution. The number of attempts that hunt costs IS the measurement.
//
// ── THE NUMBER THIS FILE EXISTS TO PRODUCE ─────────────────────────────────
//
// stats.attempts on an ACCEPTED puzzle = CALLS PER ACCEPT, the multiplier that
// gates the external-sourcing fork. External sourcing spends ~1 uniqueness
// call per puzzle; this loop spends `attempts` of them. That ratio is the
// entire benefit being weighed, and stage 1 could not see it.
//
// ⚠️ On success stats.attempts INCLUDES the accepted attempt, and uniqueness
// calls are attempts - partitionRejected (a rejected partition never reaches
// the solver — verified in KillerGenerator.generate: attempts++ runs BEFORE
// partition(), and a null partition does partitionRejected++/continue above
// GATE 1).
//
// ── stats SURVIVES TO THE SUCCESS RETURN (verified in source) ──────────────
//
// GenerationStats is constructed ONCE before both loops, never reassigned or
// copied, mutated in place at 12 sites, and handed to BOTH exits — `stats:
// stats` in GenerationFailure and in the GeneratedPuzzle success return. Every
// field is as populated on success as on failure. Stage 1 only exercised the
// failure path; there is no divergence.
//
// ── WHY maxDuration IS 30 MINUTES AND NOT THE 30-SECOND DEFAULT ────────────
//
// The clock is checked at the TOP of each attempt, so it cannot interrupt an
// in-flight call — worst overshoot is one full attempt past the check. At a
// 1,000,000-node budget a single ABANDONED call costs ~1M x ~55us ~= 55s, so
// the 30s default would trip on attempt 2 and the run would die on the clock
// having learned nothing.
//
// DERIVED ESTIMATES, NOT MEASUREMENTS (~55us/node is S-c2a's 27.7 scaled by
// S-c3b's ~2x per-node rise; the abandonment fraction at 1M is extrapolated
// from 15% at 250k). This file's own output replaces them:
//   median non-abandoned call ~ 58,129 nodes x ~55us  ~= 3.2s
//   abandoned call at 1M                              ~= 55s
//   expected per attempt at 5-15% abandonment         ~= 8-11s
//   => 200 attempts ~= 27-37 min;  1000 attempts ~= 2.2-3h
//
// 30 minutes buys roughly one solved grid's worth of attempts. ⚠️ A TIMEOUT IS
// A DATAPOINT, NOT A FAILURE: GenerationFailure.reason distinguishes 'timeout'
// from 'exhausted', and stats still give a LOWER BOUND on the multiplier plus
// the full outcome histogram. Both are printed.
//
// ⚠️ WORST-CASE RUNTIME FOR THIS FILE: 3 seeds x 30 min ~= 90 MINUTES.
//
// ── ATTEMPT CEILING: THE GENERATOR'S OWN DEFAULTS, ON PURPOSE ──────────────
//
// maxPartitionAttempts: 200 and maxSolvedGrids: 5 are the defaults, giving up
// to 1000 partitions with a FRESH solved grid every 200. They are kept because
// they are what PG3 would actually run — if 1000 attempts is not enough to
// accept, THAT IS THE FINDING, not a reason to raise the ceiling.
//
// ── SAME DISCIPLINE AS STAGE 1 ─────────────────────────────────────────────
//
// One test() per seed so output flushes as each completes — a
// generate()-to-acceptance run may take many minutes, and a run killed halfway
// must still yield every completed seed. print() is line-flushed on a TERMINAL
// only: run it in the FOREGROUND, do not pipe or redirect, or the streaming
// property is lost.
//
// NO COST ASSERTIONS. Attempts, nodes, timings and acceptance are OBSERVED and
// PRINTED, never asserted — and a seed that hits the ceiling WITHOUT accepting
// is a datapoint, so acceptance is never asserted either. The ONLY assertions
// are structural, on a puzzle that actually came back.
//
// ⚠️ SolverBudget.standard (100,000) is NOT touched. The budget is INJECTED —
// retuning the constant is PG2's commit.
//
// Run: dart run --enable-asserts test/pg0_stage2_test.dart
// ═══════════════════════════════════════════════════════════════════════════

/// The 1M first pass. 5M is a later confirmation run, not this file.
const int kBudgetNodes = 1000000;

/// One generate()-to-acceptance per seed. Three, because each may cost ~30 min.
const List<int> kSeeds = [1, 2, 3];

/// The generator's OWN defaults — see the header. Named here so the run's
/// output can state the ceiling it was measured against.
const int kMaxPartitionAttempts = 200;
const int kMaxSolvedGrids = 5;

/// ⚠️ NOT the 30s default — see the arithmetic in the header.
const Duration kMaxDuration = Duration(minutes: 30);

/// ⚠️ DERIVED FROM [kMaxDuration], NEVER SET INDEPENDENTLY — ONE NUMBER DRIVES
/// BOTH CLOCKS.
///
/// package:test's own default timeout is 30 SECONDS and would kill a long run
/// long before the generator's clock ever fires. Worse, the two clocks are a
/// COUPLED PAIR: if someone raises [kMaxDuration] and leaves a hardcoded
/// harness timeout behind, package:test stops the test FIRST and the failure
/// looks like a HANG rather than the generator reporting a clean 'timeout'
/// with its stats. Deriving it means that cannot happen.
///
/// The margin covers the generator's known overshoot: [kMaxDuration] is checked
/// at the TOP of each attempt, so a run can start one final attempt just under
/// the wire and overshoot by one worst-case abandoned call (~1 min at
/// [kBudgetNodes]). Five minutes is that, rounded up generously.
///
/// ⚠️ THIS COUPLING HOLDS ONLY WHILE [kMaxPartitionAttempts] LEAVES THE
/// PER-SEED RUN BOUNDED BY THE CLOCK RATHER THAN BY THE ATTEMPT CEILING — the
/// 5M run will revisit both numbers, and if attempts become the binding
/// constraint this margin stops being the right one.
final Timeout kTestTimeout = Timeout(kMaxDuration + const Duration(minutes: 5));

const _limits = GenerationLimits(
  maxPartitionAttempts: kMaxPartitionAttempts,
  maxSolvedGrids: kMaxSolvedGrids,
  maxDuration: kMaxDuration,
);

final _config = GridConfig.classic9();
const _tier = Difficulty.medium;

/// One seed's run: the cost of producing ONE accepted puzzle, or of failing to.
class _Run {
  _Run(this.seed, this.accepted, this.reason, this.stats, this.wallMs,
      this.hardestRung);

  final int seed;
  final bool accepted;

  /// 'timeout' | 'exhausted' on failure; null on acceptance.
  final String? reason;
  final GenerationStats stats;
  final int wallMs;
  final int? hardestRung;

  /// THE MULTIPLIER — a lower bound when [accepted] is false.
  int get multiplier => stats.attempts;

  /// Attempts that actually reached the solver.
  int get solverCalls => stats.attempts - stats.partitionRejected;

  int get wrongTierTotal => stats.wrongTier.values.fold(0, (a, b) => a + b);

  /// CLAUDE.md's pipeline-accounting identity. Printed, never asserted.
  int get accountedFor =>
      stats.partitionRejected +
      stats.abandoned +
      stats.notUnique +
      stats.stalled +
      stats.contradiction +
      wrongTierTotal +
      (accepted ? 1 : 0);

  bool get balances => accountedFor == stats.attempts;
}

final List<_Run> _all = [];

void _report(_Run r) {
  final s = r.stats;
  final head = r.accepted
      ? 'ACCEPTED  tier=${_tier.name}  rung=${r.hardestRung}'
      : 'NO ACCEPTANCE WITHIN BUDGET  (reason=${r.reason})';

  print('');
  print('[pg0-s2] ── seed=${r.seed} — $head');
  print('[pg0-s2]    MULTIPLIER attempts=${r.multiplier}'
      '${r.accepted ? "" : "  ⚠️ LOWER BOUND ONLY — never accepted"}'
      '   solverCalls=${r.solverCalls}');
  print('[pg0-s2]    breakdown: partitionRejected=${s.partitionRejected}  '
      'abandoned=${s.abandoned}  notUnique=${s.notUnique}  '
      'stalled=${s.stalled}  contradiction=${s.contradiction}');
  // THE EASY/HARD YIELD SIGNAL — the full map, not its first key. These
  // discarded puzzles are exactly the inventory PG3 would KEEP rather than
  // throw away (the generator's half is engine_history.md's "never downgrades"
  // note; PG3's half is CLAUDE.md's `bucket → arm` block, where one shard
  // writes one pack per tier byproduct).
  print('[pg0-s2]    wrongTier (INVENTORY PG3 WOULD KEEP): ${s.wrongTier}  '
      'total=${r.wrongTierTotal}');
  print('[pg0-s2]    solvedGridsUsed=${s.solvedGridsUsed}/$kMaxSolvedGrids  '
      'maxUniquenessNodes=${s.maxUniquenessNodes}');
  print('[pg0-s2]    wall=${(r.wallMs / 1000).toStringAsFixed(1)}s  '
      'uniqueness=${(s.uniquenessTime.inMilliseconds / 1000).toStringAsFixed(1)}s  '
      'grading=${(s.gradingTime.inMilliseconds / 1000).toStringAsFixed(1)}s');
  if (r.solverCalls > 0) {
    final abandonPct = s.abandoned * 100 / r.solverCalls;
    final meanCall = s.uniquenessTime.inMilliseconds / r.solverCalls / 1000;
    print('[pg0-s2]    abandonment: ${s.abandoned}/${r.solverCalls} solver '
        'calls = ${abandonPct.toStringAsFixed(0)}%  '
        '(mean ${meanCall.toStringAsFixed(2)}s per solver call)');
  }
  if (!r.balances) {
    print('[pg0-s2]    ⚠️⚠️ DATA QUALITY — accounting identity does NOT '
        'balance: attempts=${s.attempts} but buckets sum to '
        '${r.accountedFor}. CLAUDE.md derives attempts == partitionRejected + '
        'abandoned + notUnique + stalled + contradiction + Σ wrongTier '
        '(+1 if accepted). A mismatch means a bucket is missing from this '
        'harness or the loop changed — treat the breakdown as unreliable.');
  }
}

void main() {
  for (final seed in kSeeds) {
    group('[pg0-s2] seed $seed', () {
      test('generate one 9x9 Medium to acceptance', () {
        final generator = KillerGenerator(
          // Injected — SolverBudget.standard is never mutated.
          solver: KillerSolver(budget: SolverBudget(maxNodes: kBudgetNodes)),
        );

        print('[pg0-s2] seed=$seed STARTING — budget=$kBudgetNodes nodes, '
            'ceiling=${kMaxSolvedGrids}x$kMaxPartitionAttempts attempts, '
            'maxDuration=${kMaxDuration.inMinutes}min. This may take many '
            'minutes and prints nothing until it resolves.');

        KillerPuzzle? puzzle;
        final watch = Stopwatch()..start();
        _Run run;
        try {
          final result = generator.generate(
            config: _config,
            difficulty: _tier,
            seed: seed,
            limits: _limits,
          );
          watch.stop();
          puzzle = result.puzzle;
          run = _Run(seed, true, null, result.stats, watch.elapsedMilliseconds,
              result.hardestRung);
        } on GenerationFailure catch (f) {
          watch.stop();
          // NOT a harness failure. 'timeout' or 'exhausted' both mean "no
          // acceptance within this budget", which is a PG0 datapoint: the
          // multiplier is at least stats.attempts and the histogram still says
          // which gate consumed the run.
          run =
              _Run(seed, false, f.reason, f.stats, watch.elapsedMilliseconds, null);
        }
        // UnsatisfiableDifficulty is deliberately NOT caught — 9x9 Medium is
        // satisfiable, so it would mean the engine changed underneath us.

        _all.add(run);
        _report(run);

        // THE ONLY ASSERTIONS, and only when a puzzle actually came back.
        // Structural: nothing about cost, and acceptance itself is never
        // asserted.
        if (puzzle != null) {
          expect(puzzle.coversAllCells, isTrue);
          expect(puzzle.isCompletePartition, isTrue);
        }
      }, timeout: kTestTimeout);
    });
  }

  group('[pg0-s2] summary', () {
    test('report', () {
      final accepted = _all.where((r) => r.accepted).toList();
      print('');
      print('══ PG0 STAGE 2 — COST OF ONE ACCEPTED 9x9 MEDIUM ═══════════');
      print('[pg0-s2] budget=$kBudgetNodes nodes  seeds=$kSeeds  '
          'ceiling=${kMaxSolvedGrids}x$kMaxPartitionAttempts  '
          'maxDuration=${kMaxDuration.inMinutes}min');
      print('[pg0-s2] ACCEPTED: ${accepted.length}/${_all.length} seeds');

      if (accepted.isNotEmpty) {
        final ms = accepted.map((r) => r.multiplier).toList();
        print('[pg0-s2] ⭐ MULTIPLIER (attempts per accepted puzzle): $ms');
        print('[pg0-s2] ⭐ wall clock per accepted puzzle: '
            '${accepted.map((r) => (r.wallMs / 1000).toStringAsFixed(1)).toList()} s');
      }
      final unaccepted = _all.where((r) => !r.accepted).toList();
      if (unaccepted.isNotEmpty) {
        print('[pg0-s2] ⚠️ NO ACCEPTANCE on seeds '
            '${unaccepted.map((r) => r.seed).toList()} — reasons '
            '${unaccepted.map((r) => r.reason).toList()}, attempts '
            '${unaccepted.map((r) => r.multiplier).toList()} (LOWER BOUNDS). '
            "A 'timeout' means the clock stopped the hunt, NOT that the "
            "attempt ceiling was reached — those two are different findings.");
      }

      // Pooled tier yield across every run: what an offline pool builder would
      // have banked instead of discarding.
      final pooled = <Difficulty, int>{};
      for (final r in _all) {
        r.stats.wrongTier.forEach((k, v) => pooled[k] = (pooled[k] ?? 0) + v);
      }
      print('[pg0-s2] POOLED wrongTier across all seeds: $pooled');
      print('[pg0-s2]   ^ Easy/Hard yield. PG3 would KEEP these; the '
          'single-request API throws them away.');

      print('');
      print('⚠️ NOTHING HERE IS ASSERTED. Observations at one budget, on one '
          'machine, at n=${_all.length} seeds. Not the feasibility verdict — '
          'that needs the 5M confirmation run and a judgement about whether '
          'the multiplier and wall clock make a ~19,000-puzzle pool buildable.');
      print('════════════════════════════════════════════════════════════');
      print('');
    });
  });
}
