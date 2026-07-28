import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:killer_engine/engine.dart';
// ⚠️ DELIBERATE src IMPORT — THE FIFTH IMPORTER, and the second outside lib/
// and test/. SolvedGridBuilder is the CLASSIC (cage-blind) half of the engine
// and is NOT exported from engine.dart (containment seam 3), so reaching it
// requires naming src/ explicitly. That is the point: the import line is the
// declaration.
//
// The existing four are killer_generator.dart (lib), solved_grid_builder_test
// .dart, cage_partitioner_test.dart, and hard_yield_draw.dart. Seam 3 is a
// NAMING seam, not a prohibition — it exists so that reaching the classic
// builder is always a visible, greppable act.
//
// ⭐ WHY CONTAINMENT STILL HOLDS: SolvedGridBuilder.build takes a GridConfig
// and a Random. It cannot accept a Cage, a KillerPuzzle or a cage list — seam
// 1, compiler-enforced — so it cannot be substituted for a Killer-aware search
// no matter who imports it. And CLAUDE.md's containment greps are scoped to
// `engine/lib`, so a tool/ importer does not appear in them and their expected
// output does not change. Verify that after this lands rather than assuming it.
import 'package:killer_engine/src/solved_grid_builder.dart';

// ═══════════════════════════════════════════════════════════════════════════
// GIVENS SWEEP — PHASE A: DRAW + PARTITION + DIG.
//
// Fresh 9x9 solved grid -> Easy-profile cage partition -> DIG to N givens,
// repeated, streamed to JSONL. Phase B (CP-SAT, Python) adjudicates
// uniqueness; Phase C (Dart) grades what CP-SAT called unique. Three phases,
// three separately timed processes, exactly as the hard-yield run.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/givens_sweep_draw.dart \
//     --givens 16 --profile easy --seed <int> --target <int> \
//     --dig-node-budget <int>
//
// ── ⚠️ HOW THIS DIFFERS FROM hard_yield_draw.dart, AND IT IS NOT A SLIP ────
//
// HY phase A imports NO solver and runs NO uniqueness call. THIS FILE DOES,
// through GivensDigger, and it must: the dig's whole mechanism is a
// uniqueness-gated removal loop, and every candidate given is its own
// uniqueness question. KillerSolver.countSolutions is reached via
// GivensDigger.dig and nowhere else in this file.
//
// ⭐ WHAT THAT MAKES TRUE, STATED PRECISELY BECAUSE IT IS STRONGER THAN HY's
// CLAIM AND MUST NOT DRIFT INTO A BIGGER ONE: `UniqueSolution` means exactly
// one solution with the search EXHAUSTED, so the last accepted removal is a
// genuine whole-puzzle uniqueness proof of the board this file writes. An at-N
// row IS engine-proven unique under the recorded node budget. It is still NOT
// independently adjudicated (that is CP-SAT, phase B, and it is a real
// cross-check because the two searches share no code), NOT graded (phase C),
// NOT pool inventory, and NOT the PG1 pack format.
//
// ── ⛔ THE TWO STREAMS, AND WHY THE SPLIT IS STRUCTURAL ─────────────────────
//
// A dig that cannot reach N returns DigExhausted, whose bestEffort board is
// UNIQUE BUT AT A DIFFERENT N. Counting it as an N-given keeper corrupts the
// per-tier givens count this whole sweep exists to set.
//
// A flag on the row would NOT be enough, and the reason is a fact about the
// downstream code rather than a matter of discipline: `run_hard_yield.py`
// builds its verdict row from a FIXED set of fields and drops every extra one,
// so a flag written here would never reach phase C, which is what would grade
// it. Phase C would file a 21-given puzzle under N=16 and nobody would see it.
//
// So the exhausted rows go to a SEPARATE FILE with kind:"exhausted".
// `candidates_io.load_candidates` requires every row between envelope and
// trailer to be kind:"candidate", so feeding the sidecar to phase B FAILS
// LOUDLY instead of quietly adjudicating not-at-N puzzles. The separation is
// enforced by the reader, not by remembering.
//
// ── ⛔ CONSUME ONLY, w.r.t. engine/lib ──────────────────────────────────────
//
// cage_partitioner.dart and cage_size_profile.dart are FROZEN. This script only
// CONSUMES them through their public API — CagePartitioner.partition and
// CageSizeProfile.forDifficulty, both barrel-exported — and changes nothing in
// engine/lib. After this lands, this must still print NOTHING:
//
//   git diff --stat de61f3b -- engine/lib/src/cage_partitioner.dart \
//                              engine/lib/src/cage_size_profile.dart
//
//   * NO KillerGenerator. Its loop calls the uniqueness search on every
//     attempt and REJECTS wrong-tier puzzles — offline, a wrong-tier puzzle is
//     inventory, not waste. Batching the phases is the whole design.
//   * NO Grader. Grading is phase C, and it runs ONLY on candidates CP-SAT
//     called unique, which preserves the generator's correctness ordering
//     (uniqueness BEFORE grading) across the phase split.
//   * NO new Random beyond the recorded --seed.
//
// ── ⭐ THE STREAMS AT ONE SEED ARE NESTED, AND THAT IS THE DESIGN ───────────
//
// One Random(seed + gridIndex) drives the solved grid, THEN the partition,
// THEN the dig's shuffle. Nothing before the dig depends on --givens, and the
// dig's gate decisions do not depend on its target either — only where it
// STOPS does. So four runs at one seed differing only in --givens produce:
//
//   * byte-identical solved grids,
//   * byte-identical partitions,
//   * the identical removal ORDER,
//
// and therefore NESTED given sets: N=16's givens contain N=12's contain N=8's.
// B1a's monotonicity is then measured on THE SAME PUZZLE dug to different
// depths rather than on four unrelated populations. Partitioner rejections
// land on the same gridIndex in every stream, so the pairing survives them.
//
// ⚠️ PAIR BY `gridSeed`, NEVER BY ROW POSITION. A dig that exhausts writes no
// row to the main stream, so row k of two files can come from different grids.
// `gridSeed` is on every row precisely so the pairing survives that.
//
// ⚠️ THE COST OF THAT SIMPLICITY, RECORDED: four runs re-dig the same prefix
// four times. A checkpointing dig (one pass emitting all four N) would be ~4x
// cheaper, but it needs a GivensDigger change and its own review, and honest
// per-N cost attribution. Not taken here.
//
// ── OUTPUT STREAMS PER ROW, AND A KILLED RUN KEEPS ITS WORK ────────────────
//
// One line of stdout per unit of work, and each row APPENDED TO DISK as it is
// produced (FileMode.append), so a run killed halfway keeps its rows.
//
// ⚠️ THE TRAILER IS THE COMPLETENESS SIGNAL. A finished file ends with
// {"kind":"trailer",...}. A file with no trailer is a PARTIAL run and phase B
// REFUSES it. Absence is the signal precisely because a killed process cannot
// write one — which is also why --max-wall-minutes exists: a soft stop writes
// a trailer, so a run cut short still reports its aggregate dig cost, whereas
// Ctrl-C loses exactly the number the coarse pass is for.
//
// ── NOTHING ABOUT COST IS ASSERTED ─────────────────────────────────────────
//
// A measurement harness, not a pinning test (PG0's rule). Timings, counts and
// yields are OBSERVED and PRINTED, never asserted. The only hard failure is
// STRUCTURAL: a partition that does not tile the grid is an engine bug, and it
// throws.
//
// ⚠️ A HEAVY SearchAbandoned TAIL, OR NEAR-ZERO AT-N ROWS, IS A RESULT — NOT A
// MALFUNCTION. SolverBudget.standard (100k nodes) sits BELOW the measured 9x9
// median (~113,771, tail >600,000), and the dig's late removals approach the
// givens-free regime. Refused-as-unproven removals and digs that exhaust well
// above N are exactly what prediction bar B2a asks about. Report them; do not
// "fix" them.
// ═══════════════════════════════════════════════════════════════════════════

/// Rows drawn and written BEFORE statistics start, discarding Dart's JIT
/// warmup. WRITTEN, flagged `"warmup": true`, and reported as discarded —
/// never silently dropped.
///
/// ⚠️ Far less load-bearing here than in HY: one dig makes tens of uniqueness
/// calls and dominates the row's cost so completely that interpreted-mode
/// warmup is noise beside it. Kept for shape-compatibility with the phase B
/// reader, which requires the field.
const int kDefaultWarmup = 5;

/// Partitions drawn per solved grid. 1 == a FRESH grid per candidate.
const int kDefaultPartitionsPerGrid = 1;

/// `--max-attempts` defaults to `target * this`.
///
/// ⚠️ SIZE THIS DELIBERATELY FOR A DIG RUN. In HY an attempt was a draw plus a
/// partition — sub-millisecond. Here an attempt includes a DIG, which can run
/// to minutes at 9x9, so the same multiplier buys a vastly longer run. Pass
/// `--max-attempts` explicitly, or bound the run with `--max-wall-minutes`.
const int kDefaultAttemptsPerTarget = 40;

/// Passes per dig ([DigLimits.maxPasses]).
const int kDefaultDigMaxPasses = 8;

/// Rides on the envelope AND on every row, in both streams.
///
/// ⚠️ WORDED FOR THIS RUN'S TRUTH, WHICH IS NOT HY's. HY phase A ran no solver,
/// so its label said no uniqueness check had run. Here the dig's gate DID run
/// and `UniqueSolution` means the search exhausted, so an at-N board is
/// engine-proven unique. The label says exactly that and stops there: proven
/// unique is not adjudicated, not graded, and not servable.
const String kLabel =
    'DUG CANDIDATE — the dig gate ran per removal (KillerSolver.countSolutions), '
    'so the at-N board is engine-proven unique UNDER THE RECORDED NODE BUDGET. '
    'NOT independently adjudicated (CP-SAT, phase B). NOT graded (phase C). '
    'NOT pool inventory. NOT the PG1 pack format.';

/// Carried on every sidecar row. A different claim from [kLabel] and kept
/// separate so it cannot be skimmed as the same thing.
const String kExhaustedLabel =
    'DIG EXHAUSTED — this board is UNIQUE but NOT at the requested N. It MUST '
    'NEVER be counted as an N-given keeper: it is a puzzle at a DIFFERENT N '
    'wearing the label of the one that was asked for. Serve it under its own '
    'givensRemaining or not at all. This file is NOT phase B input.';

/// Bumped when the row/envelope shape changes. NOT the puzzle schema version.
///
/// ⚠️ HELD AT 1 DELIBERATELY: `candidates_io.SUPPORTED_RUN_SCHEMA_VERSION` is
/// 1, and this run's rows are a strict SUPERSET of HY's — every field that
/// reader requires is present, and the dig fields it does not know about are
/// ignored by it. That is what lets phase B run UNCHANGED. Bumping this would
/// break the reader for no gain.
const int kRunSchemaVersion = 1;

const SolvedGridBuilder _builder = SolvedGridBuilder();
const CagePartitioner _partitioner = CagePartitioner();

/// Nearest-rank percentile, matching `run_spike.py`'s `percentile` so the two
/// halves of this pipeline report the same statistic the same way.
double _percentile(List<double> values, double pct) {
  if (values.isEmpty) return 0.0;
  final ordered = List<double>.of(values)..sort();
  final rank = max(1, (pct / 100.0 * ordered.length).ceil());
  return ordered[min(rank, ordered.length) - 1];
}

double _median(List<double> values) => _percentile(values, 50);

String _ms(double v) => v.toStringAsFixed(3);

/// The parsed command line.
class _Args {
  _Args({
    required this.givens,
    required this.profile,
    required this.seed,
    required this.target,
    required this.digNodeBudget,
    required this.digMaxPasses,
    required this.warmup,
    required this.partitionsPerGrid,
    required this.maxAttempts,
    required this.maxWallMinutes,
    required this.outDir,
  });

  final int givens;
  final Difficulty profile;
  final int seed;
  final int target;
  final int digNodeBudget;
  final int digMaxPasses;
  final int warmup;
  final int partitionsPerGrid;
  final int maxAttempts;
  final int maxWallMinutes;
  final String outDir;
}

const String _usageText = '''
usage: dart run --enable-asserts tool/givens_sweep_draw.dart \\
         --givens <int> --profile <beginner|easy|medium|hard> \\
         --seed <int> --target <int> --dig-node-budget <int> \\
         [--dig-max-passes <int>] [--warmup <int>] \\
         [--partitions-per-grid <int>] [--max-attempts <int>] \\
         [--max-wall-minutes <int>] [--out-dir <path>]

REQUIRED, deliberately without defaults:
  --givens            the N this stream digs to. One invocation per N; four
                      runs at ONE seed differing only here are NESTED (same
                      grid, same partition, same removal order).
  --profile           the cage-size profile the draw is biased with. THE
                      PROFILE BIASES; THE GRADER DECIDES (invariant #3).
                      docs/givens_sweep.md fixes this at EASY — a non-easy run
                      is a different experiment and the locked prediction does
                      not bind it.
  --seed              the one recorded seed the whole run derives from.
                      Written onto every row (invariant #6).
  --target            at-N rows to write, INCLUDING the warmup prefix.
  --dig-node-budget   SolverBudget.maxNodes for the dig's gate.
                      ⚠️ REQUIRED WITH NO DEFAULT ON PURPOSE. Prediction bar
                      B2a asks whether the dig's abandonment tail CLEARS as the
                      ceiling rises — PG0's budget-resistance question. A tail
                      measured at an unrecorded budget cannot answer it, so the
                      budget is chosen, recorded on every row, and varied
                      between runs.

OPTIONAL:
  --dig-max-passes        default $kDefaultDigMaxPasses (DigLimits.maxPasses)
  --warmup                default $kDefaultWarmup
  --partitions-per-grid   default $kDefaultPartitionsPerGrid (fresh grid per candidate)
  --max-attempts          default target * $kDefaultAttemptsPerTarget
                          ⚠️ an attempt here includes a DIG — size it for that
  --max-wall-minutes      default 0 (off). A soft stop that STILL WRITES A
                          TRAILER, so a run cut short keeps its aggregate.
  --out-dir               default <repo>/spike/runs/givens_sweep
''';

Never _usage(String message) {
  stdout.writeln('');
  stdout.writeln('  ARGUMENT ERROR: $message');
  stdout.writeln('');
  stdout.writeln(_usageText);
  exit(2);
}

/// Hand-rolled `--key value` parsing.
///
/// ⚠️ NO `package:args`, DELIBERATELY — `engine/pubspec.yaml` declares no
/// runtime dependencies, and adding the engine's first one inside a throwaway
/// measurement tool is a decision that does not belong in this commit.
_Args _parseArgs(List<String> argv, int totalCells) {
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) {
      _usage('unexpected positional argument "$token". Every option is '
          '--key value.');
    }
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    if (values.containsKey(key)) _usage('--$key given more than once');
    values[key] = argv[++i];
  }

  const known = {
    'givens',
    'profile',
    'seed',
    'target',
    'dig-node-budget',
    'dig-max-passes',
    'warmup',
    'partitions-per-grid',
    'max-attempts',
    'max-wall-minutes',
    'out-dir',
  };
  for (final key in values.keys) {
    if (!known.contains(key)) _usage('unknown option --$key');
  }

  int requireInt(String key, {int? fallback, int min = 1}) {
    final raw = values[key];
    if (raw == null) {
      if (fallback != null) return fallback;
      _usage('--$key is required');
    }
    final parsed = int.tryParse(raw);
    if (parsed == null) _usage('--$key must be an integer, got "$raw"');
    if (parsed < min) _usage('--$key must be >= $min, got $parsed');
    return parsed;
  }

  final profileName = values['profile'];
  if (profileName == null) _usage('--profile is required');
  if (profileName == 'expert') {
    _usage('--profile expert is refused: grading Expert needs rung 6, which is '
        'not built, so no candidate could ever grade Expert.');
  }
  Difficulty? profile;
  for (final d in Difficulty.values) {
    if (d.name == profileName) {
      profile = d;
      break;
    }
  }
  if (profile == null) {
    _usage('--profile must be one of beginner, easy, medium, hard; got '
        '"$profileName"');
  }

  final givens = requireInt('givens', min: 0);
  if (givens > totalCells) {
    _usage('--givens $givens exceeds the $totalCells cells on the grid');
  }

  final target = requireInt('target');
  final warmup = requireInt('warmup', fallback: kDefaultWarmup, min: 0);
  if (warmup >= target) {
    _usage('--warmup ($warmup) must be below --target ($target), or every row '
        'would be discarded from the statistics');
  }

  return _Args(
    givens: givens,
    profile: profile,
    seed: requireInt('seed', min: 0),
    target: target,
    digNodeBudget: requireInt('dig-node-budget'),
    digMaxPasses:
        requireInt('dig-max-passes', fallback: kDefaultDigMaxPasses),
    warmup: warmup,
    partitionsPerGrid:
        requireInt('partitions-per-grid', fallback: kDefaultPartitionsPerGrid),
    maxAttempts:
        requireInt('max-attempts', fallback: target * kDefaultAttemptsPerTarget),
    maxWallMinutes: requireInt('max-wall-minutes', fallback: 0, min: 0),
    outDir: values['out-dir'] ??
        Platform.script.resolve('../../spike/runs/givens_sweep').toFilePath(),
  );
}

/// The dig's own counters, as a JSON map. Broken out field by field rather
/// than blended into one number: prediction bar B2d is unscorable otherwise,
/// because a single figure cannot distinguish "the gate refused it" from "the
/// budget ran out", and those imply opposite fixes.
Map<String, dynamic> _digJson(DigStats stats, double digMs) => {
      'passes': stats.passes,
      'removalsAccepted': stats.removalsAccepted,
      'removalsRejected': stats.removalsRejected,
      'removalsAbandoned': stats.removalsAbandoned,
      'uniquenessCalls': stats.uniquenessCalls,
      'maxUniquenessNodes': stats.maxUniquenessNodes,
      'uniquenessTimeMs': stats.uniquenessTime.inMicroseconds / 1000.0,
      'digWallMs': digMs,
    };

void main(List<String> argv) {
  final config = GridConfig.classic9();
  final args = _parseArgs(argv, config.totalCells);

  final outDir = Directory(args.outDir);
  outDir.createSync(recursive: true);

  final profile = CageSizeProfile.forDifficulty(args.profile, config);
  final digger = GivensDigger(
    solver: KillerSolver(budget: SolverBudget(maxNodes: args.digNodeBudget)),
  );
  final digLimits = DigLimits(maxPasses: args.digMaxPasses);

  final stem = '9x9_${args.profile.name}_n${args.givens}'
      '_s${args.seed}_t${args.target}';
  final file = File('${outDir.path}/candidates_$stem.jsonl');
  final sidecar = File('${outDir.path}/exhausted_$stem.jsonl');
  final existed = file.existsSync();

  stdout.writeln('══ GIVENS SWEEP PHASE A — DRAW + PARTITION + DIG ════════════');
  stdout.writeln('[gs] out:      ${file.path}');
  stdout.writeln('[gs] sidecar:  ${sidecar.path}');
  if (existed) {
    stdout.writeln('[gs] ⚠️ OVERWRITING an existing file of the same '
        'parameters.');
  }
  stdout.writeln('[gs] grid=${config.size}x${config.size}  '
      'givens=${args.givens}  profile=${args.profile.name}  '
      'seed=${args.seed}  target=${args.target}');
  stdout.writeln('[gs] digNodeBudget=${args.digNodeBudget}  '
      'digMaxPasses=${args.digMaxPasses}  warmup=${args.warmup}  '
      'maxAttempts=${args.maxAttempts}  '
      'maxWallMinutes=${args.maxWallMinutes == 0 ? 'off' : args.maxWallMinutes}');
  if (args.profile != Difficulty.easy) {
    stdout.writeln('[gs] ⚠️⚠️ PROFILE IS NOT easy. docs/givens_sweep.md fixes '
        'the sweep at the Easy profile so N is the only');
    stdout.writeln('[gs]      variable. This run is a DIFFERENT experiment and '
        'the locked prediction does not bind it.');
  }
  stdout.writeln('[gs] $kLabel');
  stdout.writeln('');

  final startedAt = DateTime.now();
  final runWatch = Stopwatch()..start();
  final wallLimit = Duration(minutes: args.maxWallMinutes);

  Map<String, dynamic> envelope(String kind, String run) => {
        'kind': 'envelope',
        'runSchemaVersion': kRunSchemaVersion,
        'run': run,
        'writtenBy': 'engine/tool/givens_sweep_draw.dart',
        'grid': '${config.size}x${config.size}',
        'difficultyProfile': args.profile.name,
        'baseSeed': args.seed,
        'candidateTarget': args.target,
        'warmupCandidates': args.warmup,
        'partitionsPerGrid': args.partitionsPerGrid,
        'givensTarget': args.givens,
        'digNodeBudget': args.digNodeBudget,
        'digMaxPasses': args.digMaxPasses,
        'maxDrawAttempts': args.maxAttempts,
        'maxWallMinutes': args.maxWallMinutes,
        'startedAt': startedAt.toIso8601String(),
        'label': kind == 'exhausted' ? kExhaustedLabel : kLabel,
        'uniquenessRun': 'dig gate only — KillerSolver.countSolutions per '
            'removal, via GivensDigger; no independent adjudication',
        'completenessSignal':
            'a finished file ends with {"kind":"trailer","complete":true}; '
                'no trailer means a PARTIAL run',
      };

  file.writeAsStringSync(
      '${jsonEncode(envelope('candidate', 'givens sweep phase A (draw+dig)'))}\n');
  sidecar.writeAsStringSync('${jsonEncode(envelope('exhausted', 'givens '
      'sweep phase A — EXHAUSTED DIGS, not phase B input'))}\n');

  var gridIndex = 0;
  var written = 0;
  var exhausted = 0;
  var attempts = 0;
  var rejected = 0;
  var gridsBuilt = 0;
  var wallStopped = false;

  // Grid-build and partition statistics EXCLUDE the warmup prefix.
  //
  // ⚠️ THE DIG STATISTICS DO NOT, AND CANNOT COHERENTLY. `warmup` is defined
  // by position in the AT-N stream, but an EXHAUSTED dig writes no row there
  // and never takes the flag — so excluding "warmup" from the dig population
  // would drop the first few SUCCESSFUL digs while keeping every exhausted one,
  // which is a biased population rather than a warmed-up one. The dig figures
  // below are therefore over ALL digs, warmup included, and the trailer says so
  // in `digStatsIncludeWarmup` rather than leaving it to be inferred.
  final buildMsStats = <double>[];
  final partitionMsStats = <double>[];
  final digMsAll = <double>[];
  final digMsReached = <double>[];
  final digMsExhausted = <double>[];
  final givensRemainingStats = <double>[];
  var removalsAbandonedTotal = 0;
  var removalsRejectedTotal = 0;
  var candidatesWithAbandonment = 0;
  var maxNodesSeen = 0;

  outer:
  while (written < args.target && attempts < args.maxAttempts) {
    if (args.maxWallMinutes > 0 && runWatch.elapsed >= wallLimit) {
      wallStopped = true;
      break;
    }

    final gridSeed = args.seed + gridIndex;
    // ONE rng, threaded: grid, then partition, then the dig's shuffle. This is
    // what makes the four --givens streams at one seed nested (see the header).
    final rng = Random(gridSeed);
    final countsTowardStats = written >= args.warmup;

    final buildWatch = Stopwatch()..start();
    final solution = _builder.build(config, rng);
    buildWatch.stop();
    final gridBuildMs = buildWatch.elapsedMicroseconds / 1000.0;
    gridsBuilt++;
    if (countsTowardStats) buildMsStats.add(gridBuildMs);

    for (int p = 0; p < args.partitionsPerGrid; p++) {
      if (written >= args.target || attempts >= args.maxAttempts) break;
      if (args.maxWallMinutes > 0 && runWatch.elapsed >= wallLimit) {
        wallStopped = true;
        break outer;
      }
      attempts++;

      final partWatch = Stopwatch()..start();
      final cages = _partitioner.partition(config, solution, profile, rng);
      partWatch.stop();
      final partitionMs = partWatch.elapsedMicroseconds / 1000.0;

      if (cages == null) {
        rejected++;
        stdout.writeln('[gs] rejected      grid=$gridIndex seed=$gridSeed '
            'p=$p  partition=${_ms(partitionMs)}ms  '
            '(partitioner returned null — singleton budget)');
        continue;
      }

      final drawn = KillerPuzzle(
        config: config,
        cages: cages,
        board: Board.empty(config),
        solution: solution,
      );

      // ── THE ONLY HARD FAILURE IN THIS FILE, AND IT IS STRUCTURAL.
      // A partition that does not tile the grid, or whose sums do not total
      // the grid total, is an ENGINE BUG rather than a bad candidate. Thrown,
      // not asserted: asserts are stripped in release AOT.
      if (!drawn.isCompletePartition) {
        throw StateError(
          'Partition does not tile the grid (or its cage sums do not total '
          '${config.regionSum * config.size}): grid $gridIndex, seed '
          '$gridSeed, partition $p, ${cages.length} cages. This is an engine '
          'bug, not a bad candidate.',
        );
      }

      // ── THE DIG ────────────────────────────────────────────────────────
      final digWatch = Stopwatch()..start();
      final outcome = digger.dig(
        puzzle: drawn,
        targetGivens: args.givens,
        rng: rng,
        limits: digLimits,
      );
      digWatch.stop();
      final digMs = digWatch.elapsedMicroseconds / 1000.0;

      final stats = outcome.stats;
      if (stats.maxUniquenessNodes > maxNodesSeen) {
        maxNodesSeen = stats.maxUniquenessNodes;
      }
      removalsAbandonedTotal += stats.removalsAbandoned;
      removalsRejectedTotal += stats.removalsRejected;
      if (stats.removalsAbandoned > 0) candidatesWithAbandonment++;
      digMsAll.add(digMs);

      switch (outcome) {
        case DigExhausted(:final bestEffort, :final givensRemaining):
          // ⛔ SIDECAR ONLY. Never the phase B stream — see the header.
          exhausted++;
          digMsExhausted.add(digMs);
          givensRemainingStats.add(givensRemaining.toDouble());
          final row = <String, dynamic>{
            'kind': 'exhausted',
            'id': 'gs9x9n${args.givens}/x${exhausted.toString().padLeft(4, '0')}',
            'label': kExhaustedLabel,
            'gridId': gridIndex,
            'gridSeed': gridSeed,
            'partitionIndexInGrid': p,
            'cageCount': cages.length,
            'givensTarget': args.givens,
            'givensRemaining': givensRemaining,
            'atTarget': false,
            'digNodeBudget': args.digNodeBudget,
            'digMaxPasses': args.digMaxPasses,
            'gridBuildMs': gridBuildMs,
            'partitionMs': partitionMs,
            'digMs': digMs,
            'dig': _digJson(stats, digMs),
            'puzzle': bestEffort.toJson(),
          };
          sidecar.writeAsStringSync('${jsonEncode(row)}\n',
              mode: FileMode.append);
          stdout.writeln('[gs] EXHAUSTED    grid=$gridIndex seed=$gridSeed  '
              'stopped at $givensRemaining givens (target ${args.givens})  '
              'dig=${_ms(digMs)}ms  calls=${stats.uniquenessCalls} '
              'rej=${stats.removalsRejected} aband=${stats.removalsAbandoned}'
              '  → sidecar, NOT an N-keeper');

        case DigSucceeded(:final puzzle, :final givens):
          final isWarmup = written < args.warmup;
          digMsReached.add(digMs);
          // ⚠️ N IS IN THE ID. Pooled analysis across the four streams must be
          // able to tell the arms apart — HY's lesson, where the profile had
          // to be added to the id for exactly this reason.
          final id =
              'gs9x9n${args.givens}/${written.toString().padLeft(4, '0')}';

          final row = <String, dynamic>{
            'kind': 'candidate',
            'id': id,
            'label': kLabel,
            'uniquenessRun': 'dig gate only',
            'gridId': gridIndex,
            'gridSeed': gridSeed,
            'partitionIndexInGrid': p,
            'warmup': isWarmup,
            'cageCount': cages.length,
            'gridBuildMs': gridBuildMs,
            'partitionMs': partitionMs,
            // ── the givens-sweep additions. Ignored by candidates_io (it
            //    rejects nothing it does not know), read by the analysis.
            'givensTarget': args.givens,
            'givensActual': givens,
            'atTarget': true,
            'digNodeBudget': args.digNodeBudget,
            'digMaxPasses': args.digMaxPasses,
            'digMs': digMs,
            'dig': _digJson(stats, digMs),
            'puzzle': puzzle.toJson(),
          };

          file.writeAsStringSync('${jsonEncode(row)}\n', mode: FileMode.append);

          if (!isWarmup) {
            partitionMsStats.add(partitionMs);
          }

          written++;
          stdout.writeln('[gs] ${written.toString().padLeft(4, '0')}'
              '/${args.target}  grid=$gridIndex seed=$gridSeed  '
              'cages=${cages.length}  dig=${_ms(digMs)}ms  '
              'calls=${stats.uniquenessCalls} acc=${stats.removalsAccepted} '
              'rej=${stats.removalsRejected} aband=${stats.removalsAbandoned} '
              'maxNodes=${stats.maxUniquenessNodes}'
              '${isWarmup ? '  [WARMUP — excluded from stats]' : ''}');
      }
    }

    gridIndex++;
  }

  runWatch.stop();
  final totalWallMs = runWatch.elapsedMicroseconds / 1000.0;
  final capTripped = attempts >= args.maxAttempts && written < args.target;
  final complete = written >= args.target;

  final trailer = <String, dynamic>{
    'kind': 'trailer',
    // TRUE only when the target was actually met. A run stopped by the attempt
    // cap or the wall clock is incomplete, and both reasons are recorded
    // separately so the cause is never guessed.
    'complete': complete,
    'label': kLabel,
    'candidatesWritten': written,
    'warmupExcluded': min(args.warmup, written),
    'statisticsPopulation': partitionMsStats.length,
    'drawAttempts': attempts,
    'partitionRejected': rejected,
    'solvedGridsBuilt': gridsBuilt,
    'attemptCapTripped': capTripped,
    'wallStopTripped': wallStopped,
    // ── THE DIG AGGREGATE. Here so the coarse pass's B2a signal is readable
    //    from phase A ALONE, without running B or C.
    'givensTarget': args.givens,
    'digNodeBudget': args.digNodeBudget,
    'digMaxPasses': args.digMaxPasses,
    // ⚠️ Over ALL digs, warmup INCLUDED — see the note at the accumulators.
    // An exhausted dig has no warmup flag, so excluding warmup here would bias
    // the population rather than clean it.
    'digStatsIncludeWarmup': true,
    'digsRun': digMsAll.length,
    'digReachedTarget': digMsReached.length,
    'digExhausted': exhausted,
    'digExhaustedRate':
        digMsAll.isEmpty ? 0.0 : exhausted / digMsAll.length,
    'removalsRejectedTotal': removalsRejectedTotal,
    'removalsAbandonedTotal': removalsAbandonedTotal,
    'candidatesWithAnyAbandonment': candidatesWithAbandonment,
    'maxUniquenessNodesSeen': maxNodesSeen,
    'digMsMedian': _median(digMsAll),
    'digMsP99': _percentile(digMsAll, 99),
    'digMsMedianReached': _median(digMsReached),
    'digMsMedianExhausted': _median(digMsExhausted),
    'givensRemainingMedianOnExhausted': _median(givensRemainingStats),
    'gridBuildMsMedian': _median(buildMsStats),
    'partitionMsMedian': _median(partitionMsStats),
    'totalWallMs': totalWallMs,
    'finishedAt': DateTime.now().toIso8601String(),
  };
  file.writeAsStringSync('${jsonEncode(trailer)}\n', mode: FileMode.append);

  // The sidecar shares the aggregate but NOT the row count: `candidatesWritten`
  // must describe THIS file, and copying the at-N count would have the sidecar
  // claim 10 rows while holding none. That is not cosmetic — the count is the
  // truncation check any reader of this file would use, so a borrowed one makes
  // an intact sidecar look corrupt and a truncated one look intact.
  sidecar.writeAsStringSync(
      '${jsonEncode({
        ...trailer,
        'label': kExhaustedLabel,
        'candidatesWritten': exhausted,
        'rowsAreExhaustedDigs': true,
        'atNRowsInSiblingFile': written,
      })}\n',
      mode: FileMode.append);

  stdout.writeln('');
  stdout.writeln('══ PHASE A SUMMARY (N=${args.givens}) ═══════════════════════');
  stdout.writeln('[gs] at-N rows written    $written of ${args.target}');
  stdout.writeln('[gs] digs run             ${digMsAll.length}');
  stdout.writeln('[gs]   reached target     ${digMsReached.length}');
  stdout.writeln('[gs]   EXHAUSTED          $exhausted'
      '${digMsAll.isEmpty ? '' : ' (${(100 * exhausted / digMsAll.length).toStringAsFixed(1)}% of digs)'}'
      '  ← the B2a tail');
  if (givensRemainingStats.isNotEmpty) {
    stdout.writeln('[gs]   exhausted stopped at median '
        '${_median(givensRemainingStats).toStringAsFixed(1)} givens '
        '(target ${args.givens})');
  }
  stdout.writeln('[gs] draw attempts        $attempts');
  stdout.writeln('[gs] partitioner rejected $rejected');
  stdout.writeln('[gs] solved grids built   $gridsBuilt');
  stdout.writeln('');
  stdout.writeln('[gs] ⭐ DIG WALL PER CANDIDATE   median '
      '${_ms(_median(digMsAll))}ms   p99 ${_ms(_percentile(digMsAll, 99))}ms'
      '   (ALL digs, warmup included)');
  stdout.writeln('[gs]    reached target        median '
      '${_ms(_median(digMsReached))}ms');
  stdout.writeln('[gs]    exhausted             median '
      '${_ms(_median(digMsExhausted))}ms');
  stdout.writeln('[gs] removals rejected    $removalsRejectedTotal'
      '   (the gate: PROVEN ambiguous)');
  stdout.writeln('[gs] removals abandoned   $removalsAbandonedTotal'
      '   (budget: NOTHING proven)  on $candidatesWithAbandonment digs');
  stdout.writeln('[gs] max uniqueness nodes $maxNodesSeen'
      '  (budget ${args.digNodeBudget})');
  stdout.writeln('[gs] grid build ms median ${_ms(_median(buildMsStats))}'
      '   partition ms median ${_ms(_median(partitionMsStats))}');
  stdout.writeln('[gs] total wall           ${_ms(totalWallMs)}ms');
  stdout.writeln('');

  if (wallStopped) {
    stdout.writeln('[gs] ⚠️ WALL STOP at ${args.maxWallMinutes} min — the run '
        'stopped SHORT of its target.');
    stdout.writeln('[gs]    A TRAILER WAS STILL WRITTEN, so this aggregate is '
        'intact. complete:false.');
    stdout.writeln('');
  }
  if (capTripped) {
    stdout.writeln('[gs] ⚠️⚠️ ATTEMPT CAP TRIPPED at ${args.maxAttempts} — the '
        'run stopped SHORT of its target.');
    stdout.writeln('');
  }

  stdout.writeln('⚠️ NOTHING HERE IS ASSERTED. Observations on one machine at '
      'one seed and one node budget.');
  stdout.writeln('⚠️ A HEAVY ABANDONMENT TAIL OR NEAR-ZERO AT-N ROWS IS A '
      'RESULT (bar B2a), NOT A MALFUNCTION.');
  stdout.writeln('⚠️ $kLabel');
  stdout.writeln('   The sidecar is NOT phase B input: its rows are '
      'kind:"exhausted" and candidates_io refuses them.');
  stdout.writeln('   Next: phase B (CP-SAT) adjudicates. Phase C grades what '
      'it calls unique.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
