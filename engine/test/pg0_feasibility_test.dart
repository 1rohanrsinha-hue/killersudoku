import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG0 — THE FEASIBILITY PROBE. STAGE 1: THE WIRING RUN.
//
// Does 9x9 brute-force generation TERMINATE at an affordable budget? That is
// the question gating the whole pre-generation pipeline. THIS FILE DOES NOT
// ANSWER IT — it is a short wiring run at a MODEST budget, to prove the
// harness drives the real generator and streams per-attempt output correctly
// BEFORE an hour is spent at a high budget. Stage 2 raises the budget.
//
// ── WHAT THIS FILE IS NOT ──────────────────────────────────────────────────
//
// NOT a reconstruction of characterization_9x9_test.dart's set C. Set C is 20
// partitions of ONE hand-written solved grid (_solved9), drawn from an RNG
// stream SHARED with set B and consumed second — so it is neither the
// population PG0 asks about nor reproducible in isolation. That file is the
// S-c2a/S-c3b before/after instrument and is NOT touched, imported, or
// referenced by anything here. Real generation draws a FRESH grid per
// attempt; this file drives the real generator and lets it do that.
//
// ── SEEDING: PG0 OWNS ITS OWN DISCIPLINE, DELIBERATELY DIVERGING ───────────
//
// One fresh Random per generation run — the generator builds Random(seed)
// internally per generate() call — instead of the characterization file's ONE
// stream threaded through every set, so "seed S abandoned" is independently
// re-runnable in isolation with nothing drawn before it.
//
// ── WHY ONE generate() CALL PER ATTEMPT ────────────────────────────────────
//
// GenerationStats carries ONLY AGGREGATES (counts, cumulative Durations, and
// maxUniquenessNodes) and the generator exposes NO per-attempt hook. So a
// single 200-attempt run cannot report per-attempt cost at all. With
// maxPartitionAttempts: 1 and maxSolvedGrids: 1 each call performs exactly ONE
// attempt and then throws GenerationFailure('exhausted') carrying that
// attempt's stats — at attempts == 1 every aggregate IS a per-attempt fact.
// Public API only; the generator is NOT modified.
//
// VERIFIED IN SOURCE (KillerGenerator.generate's attempt loop): `stats.attempts++`
// runs BEFORE `partitioner.partition(...)`, so a partition-rejected attempt
// still counts — attempts == 1 holds for EVERY outcome. The maxDuration check
// sits ABOVE attempts++, so a timeout cannot inflate it; the only way to see
// attempts == 0 is a clock trip before the first attempt, which is flagged
// rather than asserted below.
//
// ⚠️ THE TRADE, STATED: each attempt draws its own solved grid, where the real
// loop amortizes one grid over up to 200 partitions. That adds SolvedGridBuilder
// cost to every attempt (exposed below as `other=`, i.e. wall - uniq - grade)
// and samples ACROSS grids rather than within one. For PG0's question that is
// arguably more representative, but it is a deviation and stage 2 should
// confirm it deliberately rather than inherit it.
//
// ── ⚠️ STAGE 2 CANNOT USE THIS SHAPE FOR CALLS-PER-ACCEPT ──────────────────
//
// By resetting after ONE partition per call, this shape structurally CANNOT
// measure attempts-per-accepted-puzzle — the MULTIPLIER that gates the
// external-sourcing fork (external sourcing spends ~1 uniqueness call per
// puzzle where the generate loop spends hundreds; that ratio is the entire
// benefit being weighed).
//
// Measuring the multiplier requires letting ONE generate() call run to
// ACCEPTANCE with a high maxPartitionAttempts and reading stats.attempts from
// the RETURNED puzzle — a different harness shape, decided at stage 2.
//
// Stage 1 is wiring, so the blindness is acceptable HERE. It is written down
// so this shape is not silently inherited into the run that has to produce
// that number.
//
// ⚠️ THE VERDICT runtimeType IS NOT OBSERVABLE. The generator merges
// MultipleSolutions and NoSolution into its `notUnique` bucket, so this file
// prints an OUTCOME BUCKET, not a SolutionCount subtype. SearchAbandoned is
// distinguishable, which is the one the termination question turns on.
//
// ── OUTPUT STREAMS PER ATTEMPT, AND THAT IS WHY THERE IS ONE test() EACH ───
//
// The characterization harness measures everything in setUpAll and prints
// nothing until the end; a run killed halfway yields nothing. PG0 must not do
// that. package:test buffers output WITHIN a test, so one test per attempt is
// what forces each line out as it completes — a structural choice, not a
// stylistic one. A run killed halfway still leaves every completed attempt's
// line on stdout.
//
// ⚠️ HONEST LIMIT ON FLUSHING: print() goes to stdout, which is line-flushed
// when attached to a TERMINAL — which CLAUDE.md's foreground-only testing rule
// already requires. REDIRECTING OR PIPING THIS OUTPUT TO A FILE MAY BUFFER IT
// and lose the streaming property. Run it in the foreground and read it live.
//
// ── NOTHING ABOUT COST IS ASSERTED, AND NOTHING ABORTS THE STREAM ──────────
//
// This is a measurement harness, not a pinning test. Node counts, timings and
// acceptance are OBSERVED and PRINTED, never asserted — a machine-specific
// number baked into the suite is exactly the staleness S-c3d1 had to repair.
// Bookkeeping surprises are PRINTED AS DATA-QUALITY FLAGS, never expect()ed:
// losing a long run to a surprise is strictly worse than seeing the surprise.
// The ONLY assertion is structural, and only when a puzzle is actually
// returned: it must cover the grid. A run with zero acceptances therefore
// asserts nothing, which is expected and fine at this budget.
//
// Run: dart run --enable-asserts test/pg0_feasibility_test.dart
// (Asserts add only a boolean check here — in KillerSolver's branch loop the
// redundant _isLegalPlacement is a real statement and only the assert on its
// result is stripped, so the flag is safe for cost observation.)
// ═══════════════════════════════════════════════════════════════════════════

// ── WIRING-RUN PARAMETERS — DELIBERATELY SMALL. STAGE 2 RAISES THEM. ───────

/// Matches characterization_9x9_test.dart's kMainBudget, for comparability of
/// the cost regime only. ⚠️ NOT the high budget PG0 needs — 2–5M is stage 2.
/// This value is chosen so the wiring run finishes in minutes.
const int kBudgetNodes = 250000;

/// ⚠️ SolverBudget.standard (100,000) is NOT touched. It is injected around,
/// never modified — retuning it is PG2's commit.
const List<int> kSeeds = [1, 2, 3];

/// 5 x 3 = 15 attempts. Enough to see the loop turn over, every outcome bucket
/// appear, and the stream work. NOT enough to reach acceptance reliably, and
/// not intended to.
const int kAttemptsPerSeed = 5;

/// ⚠️ 10 MINUTES, AND THE DEFAULT 30s WOULD BE WRONG HERE. maxDuration bounds
/// the LOOP and is checked at the TOP of each attempt. With
/// maxPartitionAttempts: 1 that check runs once at ~0 elapsed, so it cannot
/// trip and no attempt can be cut short mid-call as 'timeout'. The large value
/// is belt-and-braces: if a later edit raises attempts-per-call, the 30s
/// default must not silently reappear and truncate a slow run.
const _limits = GenerationLimits(
  maxPartitionAttempts: 1,
  maxSolvedGrids: 1,
  maxDuration: Duration(minutes: 10),
);

final _config = GridConfig.classic9();
const _tier = Difficulty.medium;

/// One attempt's observation. Printed, accumulated, never asserted.
class _Attempt {
  _Attempt(this.seed, this.outcome, this.tier, this.nodes, this.wallMs,
      this.uniqMs, this.gradeMs, this.attempts, this.wrongTierKeys);

  final int seed;
  final String outcome;
  final String tier;
  final int nodes;
  final int wallMs;
  final int uniqMs;
  final int gradeMs;

  /// Bookkeeping, carried so the summary can report data quality rather than
  /// the run dying on it.
  final int attempts;
  final int wrongTierKeys;

  /// Grid build + partition: everything that is not solver or grader.
  int get otherMs => wallMs - uniqMs - gradeMs;

  /// The per-attempt-fact reading is only valid at attempts == 1.
  bool get suspect => attempts != 1;
}

final List<_Attempt> _all = [];

/// Classifies a ONE-ATTEMPT run. Valid only because attempts == 1, which makes
/// each aggregate a per-attempt fact — flagged, not asserted, below.
String _outcomeOf(GenerationStats s, Difficulty? accepted) {
  if (accepted != null) return 'ACCEPTED(${accepted.name})';
  if (s.partitionRejected == 1) return 'partitionRejected';
  if (s.abandoned == 1) return 'SearchAbandoned';
  // ⚠️ The generator merges MultipleSolutions and NoSolution into one bucket,
  // so the SolutionCount subtype is genuinely not recoverable here.
  if (s.notUnique == 1) return 'notUnique(Multiple|NoSolution)';
  if (s.stalled == 1) return 'Stalled';
  if (s.contradiction == 1) return 'Contradiction';
  if (s.wrongTier.isNotEmpty) return 'wrongTier';
  return 'UNCLASSIFIED';
}

/// The tier this attempt graded to — INCLUDING wrong-tier ones, which are the
/// Easy/Hard yield signal. '—' means grading was never reached.
///
/// ⚠️ Reads ONE key, which is sound only while a call performs one attempt.
/// The count is carried on [_Attempt.wrongTierKeys] so the summary can warn if
/// that ever stops being true.
String _tierOf(GenerationStats s, Difficulty? accepted) {
  if (accepted != null) return accepted.name;
  if (s.wrongTier.isNotEmpty) return s.wrongTier.keys.first.name;
  return '—';
}

void main() {
  for (final base in kSeeds) {
    group('[pg0] seed group $base', () {
      for (int i = 1; i <= kAttemptsPerSeed; i++) {
        test('attempt $i/$kAttemptsPerSeed', () {
          // Distinct per attempt, and REPRODUCIBLE IN ISOLATION: re-running
          // this exact seed re-runs exactly this attempt, with nothing drawn
          // before it. That is the divergence from the characterization file's
          // shared stream, and it is the whole point.
          final seed = base * 1000 + i;

          final generator = KillerGenerator(
            // Injected — SolverBudget.standard is never mutated.
            solver: KillerSolver(budget: SolverBudget(maxNodes: kBudgetNodes)),
          );

          GenerationStats stats;
          Difficulty? accepted;
          KillerPuzzle? puzzle;
          String? failReason;

          final watch = Stopwatch()..start();
          try {
            final result = generator.generate(
              config: _config,
              difficulty: _tier,
              seed: seed,
              limits: _limits,
            );
            stats = result.stats;
            accepted = result.difficulty;
            puzzle = result.puzzle;
          } on GenerationFailure catch (f) {
            // EXPECTED, and not a failure of this harness: one attempt rarely
            // yields a puzzle. The stats ride on the exception, which is the
            // whole reason this shape works.
            stats = f.stats;
            failReason = f.reason;
          }
          watch.stop();
          // UnsatisfiableDifficulty is deliberately NOT caught — 9x9 Medium is
          // satisfiable, so it would mean the engine changed underneath us and
          // should error loudly rather than be swallowed as a datapoint.

          final a = _Attempt(
            seed,
            _outcomeOf(stats, accepted),
            _tierOf(stats, accepted),
            stats.maxUniquenessNodes, // == this attempt's node count; 0 = solver never reached
            watch.elapsedMilliseconds,
            stats.uniquenessTime.inMilliseconds,
            stats.gradingTime.inMilliseconds,
            stats.attempts,
            stats.wrongTier.length,
          );
          _all.add(a);

          print('[pg0] seed=${a.seed} attempt=$i/$kAttemptsPerSeed  '
              'outcome=${a.outcome}  tier=${a.tier}  '
              'nodes=${a.nodes}  wall=${a.wallMs}ms  '
              '(uniq=${a.uniqMs}ms grade=${a.gradeMs}ms other=${a.otherMs}ms)');

          // ── DATA-QUALITY FLAG, PRINTED NOT ASSERTED ──────────────────────
          // This harness reads aggregates AS per-attempt facts, which is only
          // valid at attempts == 1. If it is not 1, the numbers on the line
          // above are NOT per-attempt — but losing the run to that is strictly
          // worse than seeing it, so this warns loudly and continues.
          if (a.suspect) {
            final zeroNote = a.attempts == 0
                ? ' attempts==0 means the maxDuration clock tripped before the '
                    'first attempt (reason=$failReason).'
                : '';
            print('[pg0] ⚠️⚠️ DATA QUALITY — seed=${a.seed}: '
                'stats.attempts=${a.attempts}, expected 1. The numbers on the '
                'line above are NOT per-attempt facts and must be excluded '
                'from any aggregate.$zeroNote');
          }

          // THE ONLY ASSERTION, and only when a puzzle actually came back.
          // Structural: nothing about cost.
          if (puzzle != null) {
            expect(puzzle.coversAllCells, isTrue);
            expect(puzzle.isCompletePartition, isTrue);
          }
        });
      }
    });
  }

  group('[pg0] wiring summary', () {
    test('report', () {
      print('');
      print('══ PG0 STAGE 1 — WIRING RUN ════════════════════════════════');
      print('[pg0] budget=$kBudgetNodes nodes  seeds=$kSeeds  '
          'attemptsPerSeed=$kAttemptsPerSeed  n=${_all.length}');
      print('[pg0] ⚠️ WIRING RUN ONLY — this budget is NOT the probe. '
          'Stage 2 raises it to 2–5M.');

      // ── DATA QUALITY FIRST, so it is read before the numbers ────────────
      final suspect = _all.where((a) => a.suspect).toList();
      if (suspect.isNotEmpty) {
        print('[pg0] ⚠️⚠️ ${suspect.length}/${_all.length} ATTEMPTS ARE '
            'SUSPECT (stats.attempts != 1): seeds '
            '${suspect.map((a) => a.seed).toList()}. Their numbers are not '
            'per-attempt facts. EXCLUDE THEM before reading anything below.');
      }
      // The one-key assumption _tierOf relies on. One attempt per call means
      // at most one wrong-tier grade per call — made VISIBLE so a stage-2
      // shape change cannot corrupt the tier aggregate silently.
      final multiTier = _all.where((a) => a.wrongTierKeys > 1).toList();
      if (multiTier.isNotEmpty) {
        print('[pg0] ⚠️⚠️ ${multiTier.length} ATTEMPTS HAVE MORE THAN ONE '
            'wrongTier KEY: seeds ${multiTier.map((a) => a.seed).toList()}. '
            '_tierOf reports only the FIRST key, so the tier column and the '
            'byTier aggregate below UNDERCOUNT. This cannot happen at one '
            'attempt per call — if it fired, the harness shape changed and '
            'the tier numbers must not be used.');
      }

      final byOutcome = <String, int>{};
      final byTier = <String, int>{};
      for (final a in _all) {
        byOutcome[a.outcome] = (byOutcome[a.outcome] ?? 0) + 1;
        byTier[a.tier] = (byTier[a.tier] ?? 0) + 1;
      }
      print('[pg0] outcomes: $byOutcome');
      print('[pg0] graded tiers (— means grading never reached): $byTier');

      // The two numbers PG0 exists to produce, at this budget only.
      final solverCalls =
          _all.where((a) => a.outcome != 'partitionRejected').length;
      final abandoned =
          _all.where((a) => a.outcome == 'SearchAbandoned').length;
      final rate = solverCalls == 0
          ? ''
          : ' = ${(abandoned * 100 / solverCalls).toStringAsFixed(0)}%';
      print('[pg0] solver calls: $solverCalls of ${_all.length} attempts '
          '(the rest were partition-rejected and never reached the solver)');
      print('[pg0] abandoned: $abandoned/$solverCalls solver calls$rate');
      print('[pg0] nodes: ${_all.map((a) => a.nodes).toList()}');
      print('[pg0] wall ms: ${_all.map((a) => a.wallMs).toList()}');
      print('');
      print('⚠️ NOTHING HERE IS ASSERTED. These are observations at a wiring '
          'budget, on one machine, at n=${_all.length}. They are not the '
          'feasibility answer and must not be quoted as one.');
      print('⚠️ AND THIS SHAPE IS BLIND TO CALLS-PER-ACCEPT — the multiplier '
          'that gates external sourcing. See the header block; stage 2 needs '
          'a different shape for it.');
      print('════════════════════════════════════════════════════════════');
      print('');
    });
  });
}
