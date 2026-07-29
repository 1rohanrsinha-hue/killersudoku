import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:killer_engine/engine.dart';
// ⚠️ DELIBERATE src IMPORT — AND THIS FILE IS THE FOURTH IMPORTER, the first
// outside lib/ and test/. SolvedGridBuilder is the CLASSIC (cage-blind) half
// of the engine and is NOT exported from engine.dart (containment seam 3), so
// reaching it requires naming src/ explicitly. That is the point: the import
// line is the declaration.
//
// The existing three are killer_generator.dart (lib), solved_grid_builder_test
// .dart and cage_partitioner_test.dart. Seam 3 is a NAMING seam, not a
// prohibition — it exists so that reaching the classic builder is always a
// visible, greppable act.
//
// ⭐ WHY CONTAINMENT STILL HOLDS HERE, and it is structural rather than a
// promise: SolvedGridBuilder.build takes a GridConfig and a Random. It cannot
// accept a Cage, a KillerPuzzle or a cage list — seam 1, compiler-enforced —
// so it cannot be substituted for a Killer-aware search no matter who imports
// it. And the CLAUDE.md containment greps are scoped to `engine/lib`, so a
// tool/ importer does not appear in them and their expected output does not
// change. Verify that after this lands rather than assuming it.
//
// ⛔ NO uniqueness search is reachable from this file. It imports no solver and
// calls none — see "WHAT THIS SCRIPT MUST NEVER DO" below.
import 'package:killer_engine/src/solved_grid_builder.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HARD-YIELD RUN — PHASE A: DRAW.
//
// Fresh solved grid -> Hard-profile cage partition, repeated, streamed to a
// JSONL file. NO uniqueness call anywhere in this file. Phase B (CP-SAT,
// Python) adjudicates uniqueness; Phase C (Dart) grades what CP-SAT called
// unique. Three phases, three separately timed processes, deliberately.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/hard_yield_draw.dart [outDir]
//
// Default outDir is <repo>/spike/runs/hard_yield, resolved from THIS SCRIPT's
// location rather than the working directory, so output lands in the same
// place no matter where it is invoked from. That directory is gitignored: every
// row is regenerable from the recorded seed, so the bulk data is derived, not
// source. The RESULT of the run is a committed markdown file; the data is not.
//
// ── ⛔ WHAT THIS FILE IS, AND WHAT IT IS EMPHATICALLY NOT ───────────────────
//
// It is a MEASUREMENT ARTEFACT generator. Three labels ride on the envelope AND
// on every single row, because a consumer that greps rows and never reads the
// envelope must still see them:
//
//   * NOT POOL INVENTORY. Nothing here is servable. These are candidates.
//   * NOT VERIFIED BY OUR ENGINE. KillerSolver never runs — not in this file,
//     not in any phase of this run. CLAUDE.md's single most important
//     correctness rule (every SERVED puzzle is verified unique by our
//     Killer-aware checker) is not weakened by that, because nothing here is
//     served. A candidate is not a puzzle.
//   * NOT THE PG1 PACK FORMAT. PG1 is "the one expensive-to-change decision"
//     and it is not being made here. This JSONL is throwaway measurement
//     scaffolding and must never harden into a format by default. If it starts
//     looking like a pack, that is a bug in how it is being read.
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
//   * NO KillerSolver, no countSolutions, no uniqueness call. That search is
//     exactly what PG0 showed does not terminate on this population, and
//     running it here would cost days and answer nothing this run asks.
//   * NO KillerGenerator. Its loop calls the uniqueness search on every
//     attempt and REJECTS wrong-tier puzzles — offline, a wrong-tier puzzle is
//     inventory, not waste. Batching the three phases is the whole design.
//   * NO Grader. Grading is Phase C, and it runs ONLY on candidates CP-SAT
//     called unique — which preserves the generator's correctness ordering
//     (uniqueness BEFORE grading) across the phase split. A grade is only
//     DEFINED on an input pure deduction can complete.
//   * NO new Random beyond the recorded --seed. Every Random below is
//     Random(seed + gridIndex), and that seed is written onto every row.
//
// ── ⚠️ THIS POPULATION IS THE POINT, AND IT IS NOT THE SPIKE CORPUS'S ──────
//
// spike/corpus/ is a PROXY: 40 partitions of ONE hand-written solved grid. Its
// own README says so at five sites. This run draws a FRESH SOLVED GRID PER
// CANDIDATE (--partitions-per-grid 1), which is PG0's real
// fresh-grid-per-attempt population — the one the pool would actually be built
// from. That is this run's entire value over the spike: CP-SAT's first contact
// with the real population rather than a proxy for it.
//
// --partitions-per-grid is a PARAMETER rather than a hardcoded 1 so the amortized
// shape stays measurable — but raising it re-creates the proxy problem in
// miniature, and the split is reported for exactly that reason. Every row
// carries its gridId, so the population shape is auditable from the data
// instead of trusted from this comment.
//
// ── ⚠️ THE ONE COMPARISON THIS FILE'S TIMINGS DO NOT LICENSE ────────────────
//
// Phase A's ms/candidate is NOT comparable to a KillerGenerator per-attempt
// figure. Batching REMOVES the uniqueness call that the real loop pays on
// every single attempt, and that call is where PG0 found essentially all the
// cost. Comparing them compares different operations. Stated here, and stated
// again in the results doc.
//
// ── OUTPUT STREAMS PER ROW, AND A KILLED RUN KEEPS ITS WORK ────────────────
//
// PG0's discipline: one line of stdout per unit of work, flushed as it
// completes, so a run killed halfway still leaves every completed unit
// visible. Same here, and taken one step further — each row is APPENDED TO
// DISK as it is produced (FileMode.append, one durable write per candidate)
// rather than buffered and written at the end. A killed run keeps its rows on
// disk, not just on screen.
//
// ⚠️ HONEST LIMIT ON FLUSHING: stdout is line-flushed when attached to a
// TERMINAL, which CLAUDE.md's foreground-only rule already requires. PIPING OR
// REDIRECTING may buffer it. The FILE writes are durable either way; only the
// console stream has this caveat.
//
// ⚠️ THE TRAILER IS THE COMPLETENESS SIGNAL. The last line of a finished file
// is {"kind":"trailer","complete":true,...}. A file with no trailer is a
// PARTIAL run — Phase B must refuse to treat it as complete, or flag it
// loudly. Absence is the signal precisely because a killed run cannot write
// one.
//
// ── NOTHING ABOUT COST IS ASSERTED ─────────────────────────────────────────
//
// This is a measurement harness, not a pinning test (PG0's rule). Timings,
// counts and yields are OBSERVED and PRINTED, never asserted — a
// machine-specific number baked into the repo is exactly the staleness S-c3d1
// had to repair. The ONLY hard failure is STRUCTURAL: a partition that does
// not tile the grid is an engine bug, and it throws.
//
// ⚠️ A NEAR-ZERO HARD YIELD IS A RESULT, NOT AN ERROR. Phase C measures the
// yield; this file cannot see it. If Hard turns out to be unreachable at this
// partition profile, that is a finding, it hands the lever to S-d (partition
// quality), and nothing in this pipeline should treat it as a malfunction.
// ═══════════════════════════════════════════════════════════════════════════

// ── PARAMETERS — CLI ARGS, NOT CONSTS ──────────────────────────────────────
//
// ⚠️ THEY BECAME ARGS AT HY5, AND THE REASON IS A SMELL WORTH NAMING: a
// measurement tool that cannot be re-parameterized without editing its source
// forces a code change per run, which means every run is a different artifact
// and no two are comparable without a diff. Stage 2 draws THREE profiles;
// three hardcoded variants would have been three edits.
//
// ⚠️ `--profile`, `--seed` and `--target` are REQUIRED and have NO DEFAULTS.
// A defaulted profile or seed is exactly how an unlabelled population gets
// produced — and invariant #6 wants the seed explicit, recorded, and chosen
// rather than inherited.
//
// ── THE SIZING RULE, kept from the const it used to annotate ───────────────
//
// ⚠️ SIZE BY KEEPER COUNT, NOT BY CANDIDATE COUNT. The headline is a ratio of
// counts, so its relative uncertainty is ~1/sqrt(keepers), NOT the ~15%
// wall-clock noise floor — that floor is a timing rule and does not apply.
// Stage 1 ran 100 and found the yield too low to size against; stage 2 runs
// 4,000 per profile, which at stage 1's ~2% unique rate is ~80 uniques —
// enough to turn a 2-sample bound into a real stall rate.
//
// ── SEEDING, and why stage 2 SHARES one seed across profiles ───────────────
//
// Every grid draws `Random(seed + gridIndex)`, and that seed is written onto
// every row, so any single candidate is reproducible IN ISOLATION with nothing
// drawn before it. That is PG0's discipline and a deliberate divergence from
// the characterization harness's one-long-stream shape.
//
// ⭐ `_builder.build` runs BEFORE the profile is ever consulted, so the SAME
// seed yields BYTE-IDENTICAL solved grids across profiles while the partitions
// diverge immediately after. Stage 2 uses one shared seed for exactly that
// reason: it is a PAIRED design in which the profile is the only variable, and
// it is NOT the spike corpus's one-grid proxy — there are still `target`
// distinct grids per arm, just the same ones in each arm.
//
// ⚠️ PAIR BY `gridSeed`, NEVER BY ROW POSITION. Rejection rates differ by
// profile (Easy tolerates one surviving singleton; Medium and Hard tolerate
// none), so row k of two files can come from different grids. `gridSeed` is on
// every row precisely so the pairing survives that.
//
// ⚠️ With `--partitions-per-grid` > 1 the isolation is per-GRID, not
// per-candidate: reproducing candidate N then means rebuilding its grid and
// drawing `partitionIndexInGrid + 1` partitions from the same stream. Both
// fields are on every row so either reconstruction is possible.

/// Rows drawn and written BEFORE statistics start, discarding Dart's JIT
/// warmup — the first iterations run interpreted and are genuinely slower.
///
/// They are WRITTEN, flagged `"warmup": true`, and reported as discarded —
/// never silently dropped. Phase B filters on the flag if it wants to.
const int kDefaultWarmup = 5;

/// Partitions drawn per solved grid. 1 == a FRESH grid per candidate, which is
/// PG0's population and the reason this run exists (see the header).
///
/// ⚠️ Raising this re-creates the spike corpus's proxy problem in miniature —
/// many partitions of few grids. The gridId on every row is what keeps that
/// auditable rather than invisible.
const int kDefaultPartitionsPerGrid = 1;

/// `--max-attempts` defaults to `target * this`. A hard ceiling so an
/// unattended run terminates even if the partitioner rejects at a rate nobody
/// predicted. Tripping it is reported, not swallowed.
const int kDefaultAttemptsPerTarget = 40;

/// Rides on the envelope AND on every row. Carried at both levels on purpose,
/// the way the spike corpus carries its proxy label at five sites: a consumer
/// that filters rows and never reads the envelope must still see it.
///
/// ⚠️ WORDED FOR PHASE A's TRUTH. At the moment this file writes a row, NOTHING
/// has adjudicated it — CP-SAT runs in Phase B. So the label says "unverified"
/// rather than "CP-SAT-adjudicated", and names who will adjudicate. A row that
/// claimed adjudication before it happened would be the exact over-claim these
/// labels exist to prevent.
const String kLabel =
    'UNVERIFIED CANDIDATE — no uniqueness check has run (KillerSolver never '
    'ran; CP-SAT adjudicates in phase B). NOT pool inventory. NOT verified by '
    'our engine. NOT the PG1 pack format.';

/// Bumped when the row/envelope shape changes. NOT the puzzle schema version —
/// that is KillerPuzzle.schemaVersion and rides inside each `puzzle` payload.
const int kRunSchemaVersion = 1;

const SolvedGridBuilder _builder = SolvedGridBuilder();
const CagePartitioner _partitioner = CagePartitioner();

/// Nearest-rank percentile. Explicit rather than interpolated, matching
/// run_spike.py's `percentile`, so the two halves of this pipeline report the
/// same statistic the same way.
double _percentile(List<double> values, double pct) {
  if (values.isEmpty) return 0.0;
  final ordered = List<double>.of(values)..sort();
  final rank = max(1, (pct / 100.0 * ordered.length).ceil());
  return ordered[min(rank, ordered.length) - 1];
}

double _median(List<double> values) => _percentile(values, 50);

String _ms(double v) => v.toStringAsFixed(3);

/// The only two grid sizes the engine is built for. `--grid-size` is validated
/// against this rather than against a range, so an unsupported size is an
/// argument error rather than a `GridConfig` nobody has tested.
const Set<int> kSupportedGridSizes = {6, 9};

/// ⚠️ DEFAULTS TO 9 SO EVERY HY INVOCATION IS UNCHANGED. The hard-yield run's
/// rows are gitignored and regenerable from their seed alone, so the default
/// path must keep producing the same stream — same filename, same ids, same
/// payloads. The anchor diff (default vs the existing on-disk column, under a
/// mask over the eleven wall-clock fields) is what proves that rather than
/// asserting it.
const int kDefaultGridSize = 9;

/// The parsed command line.
class _Args {
  _Args({
    required this.gridSize,
    required this.profile,
    required this.seed,
    required this.target,
    required this.warmup,
    required this.partitionsPerGrid,
    required this.maxAttempts,
    required this.outDir,
  });

  final int gridSize;
  final Difficulty profile;
  final int seed;
  final int target;
  final int warmup;
  final int partitionsPerGrid;
  final int maxAttempts;
  final String outDir;
}

const String _usageText = '''
usage: dart run --enable-asserts tool/hard_yield_draw.dart \\
         --profile <beginner|easy|medium|hard> --seed <int> --target <int> \\
         [--grid-size <6|9>] [--warmup <int>] [--partitions-per-grid <int>] \\
         [--max-attempts <int>] [--out-dir <path>]

REQUIRED, deliberately without defaults:
  --profile   the cage-size profile the draw is biased with. THE PROFILE
              BIASES; THE GRADER DECIDES (invariant #3) — drawing with the
              Hard profile does not make a candidate Hard, it makes Hard
              likelier. What tier these actually are is phase C's measurement.
  --seed      the one recorded seed the whole run derives from. Written onto
              every row (invariant #6).
  --target    total rows to write, INCLUDING the warmup prefix.

OPTIONAL:
  --grid-size             default $kDefaultGridSize. 6 or 9 — the geometry the
                          whole run uses, read from a GridConfig and never a
                          literal (invariant #4). The profile table is selected
                          per size by CageSizeProfile.forDifficulty, so 6x6
                          Easy is the 6x6 Easy row, not the 9x9 one.
  --warmup                default $kDefaultWarmup
  --partitions-per-grid   default $kDefaultPartitionsPerGrid (fresh grid per candidate)
  --max-attempts          default target * $kDefaultAttemptsPerTarget
  --out-dir               default <repo>/spike/runs/hard_yield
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
/// ⚠️ NO `package:args`, DELIBERATELY. `engine/pubspec.yaml` declares NO
/// runtime dependencies at all, and adding the engine's first one inside a
/// throwaway measurement tool is a decision that does not belong in this
/// commit — the engine is a path dependency of the app, and CLAUDE.md treats
/// pubspec changes as their own reviewed event. Twenty-five lines of parsing
/// is the cheaper trade.
_Args _parseArgs(List<String> argv) {
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) {
      // ⚠️ POSITIONAL ARGS ARE REJECTED, NOT REINTERPRETED. Before HY5 this
      // tool took a bare outDir as argv[0]; silently treating that path as a
      // profile name would be the worst possible failure.
      _usage('unexpected positional argument "$token". Every option is '
          '--key value. (Before HY5 this tool took a bare outDir — that form '
          'is gone; use --out-dir.)');
    }
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    if (values.containsKey(key)) _usage('--$key given more than once');
    values[key] = argv[++i];
  }

  const known = {
    'grid-size',
    'profile',
    'seed',
    'target',
    'warmup',
    'partitions-per-grid',
    'max-attempts',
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

  // Membership, not a range: 7 and 8 parse as ints and are not grids.
  final gridSize = requireInt('grid-size', fallback: kDefaultGridSize);
  if (!kSupportedGridSizes.contains(gridSize)) {
    _usage('--grid-size must be one of ${kSupportedGridSizes.join(', ')}; '
        'got $gridSize');
  }

  final profileName = values['profile'];
  if (profileName == null) _usage('--profile is required');
  if (profileName == 'expert') {
    // Drawable but pointless: the 9x9 Expert cage-size profile row exists, so
    // a draw would succeed — but Expert needs rung 6, which is not built, so
    // NO candidate can ever grade Expert and the whole run would produce
    // nothing. Refused with the reason rather than silently burning the time.
    _usage('--profile expert is refused. The 9x9 Expert profile row exists so '
        'the draw would succeed, but grading Expert needs rung 6, which is '
        'not built — every candidate would grade to some other tier and the '
        'run would yield no Expert at all.');
  }
  // A plain loop rather than `.firstOrNull`, which is a package:collection
  // extension and NOT dart:core — reaching for it here would add the very
  // dependency the parser exists to avoid.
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

  final target = requireInt('target');
  final warmup = requireInt('warmup', fallback: kDefaultWarmup, min: 0);
  if (warmup >= target) {
    _usage('--warmup ($warmup) must be below --target ($target), or every row '
        'would be discarded from the statistics');
  }

  return _Args(
    gridSize: gridSize,
    profile: profile,
    seed: requireInt('seed', min: 0),
    target: target,
    warmup: warmup,
    partitionsPerGrid: requireInt('partitions-per-grid',
        fallback: kDefaultPartitionsPerGrid),
    maxAttempts: requireInt('max-attempts',
        fallback: target * kDefaultAttemptsPerTarget),
    outDir: values['out-dir'] ??
        Platform.script.resolve('../../spike/runs/hard_yield').toFilePath(),
  );
}

void main(List<String> argv) {
  final args = _parseArgs(argv);

  final outDir = Directory(args.outDir);
  outDir.createSync(recursive: true);

  final config =
      args.gridSize == 6 ? GridConfig.six() : GridConfig.classic9();
  // ⭐ THE PROFILE IS SELECTED PER SIZE, not per name. forDifficulty branches on
  // config.size, so 6x6 Easy draws the 6x6 Easy weights — whose derivation is
  // its own and deliberately skews one size smaller than the 9x9 row.
  final profile = CageSizeProfile.forDifficulty(args.profile, config);

  // Seed and target are IN THE FILENAME so a stage-2 run cannot silently
  // clobber stage 1's data. Same seed and same target means the same run, and
  // overwriting it is then intended — but it is announced.
  //
  // ⚠️ THE SIZE IS IN THE FILENAME TOO, and it is derived from the config
  // rather than restated. Two runs at the same seed, target and profile but
  // different geometry are DIFFERENT runs, and a shared name would have let
  // one silently overwrite the other.
  final fileName = 'candidates_${config.size}x${config.size}_'
      '${args.profile.name}_s${args.seed}_n${args.target}.jsonl';
  final file = File('${outDir.path}/$fileName');
  final existed = file.existsSync();

  stdout.writeln('══ HARD-YIELD PHASE A — DRAW ═══════════════════════════════');
  stdout.writeln('[hy] out: ${file.path}');
  if (existed) {
    stdout.writeln('[hy] ⚠️ OVERWRITING an existing file of the same seed and '
        'target.');
  }
  stdout.writeln('[hy] grid=${config.size}x${config.size}  '
      'profile=${args.profile.name}  seed=${args.seed}  target=${args.target}'
      '  warmup=${args.warmup}  partitionsPerGrid=${args.partitionsPerGrid}');
  stdout.writeln('[hy] $kLabel');
  stdout.writeln('[hy] NO uniqueness call runs in this phase.');
  stdout.writeln('');

  final startedAt = DateTime.now();
  final runWatch = Stopwatch()..start();

  // TRUNCATE, then append one row at a time. The envelope is line 1.
  final envelope = <String, dynamic>{
    'kind': 'envelope',
    'runSchemaVersion': kRunSchemaVersion,
    'run': 'hard-yield phase A (draw)',
    'writtenBy': 'engine/tool/hard_yield_draw.dart',
    'grid': '${config.size}x${config.size}',
    'difficultyProfile': args.profile.name,
    'baseSeed': args.seed,
    'candidateTarget': args.target,
    'warmupCandidates': args.warmup,
    'partitionsPerGrid': args.partitionsPerGrid,
    'maxDrawAttempts': args.maxAttempts,
    'startedAt': startedAt.toIso8601String(),
    'label': kLabel,
    'uniquenessRun': 'none — KillerSolver is not imported or called in phase A',
    'completenessSignal':
        'a finished file ends with {"kind":"trailer","complete":true}; '
            'no trailer means a PARTIAL run',
  };
  file.writeAsStringSync('${jsonEncode(envelope)}\n');

  var gridIndex = 0;
  var written = 0;
  var attempts = 0;
  var rejected = 0;
  var gridsBuilt = 0;

  // Statistics EXCLUDE the warmup prefix. Grid-build times are collected once
  // per GRID; at --partitions-per-grid 1 that is exactly once per candidate.
  final buildMsStats = <double>[];
  final partitionMsStats = <double>[];
  final serializeMsStats = <double>[];
  var serializeMsTotal = 0.0;

  while (written < args.target && attempts < args.maxAttempts) {
    final gridSeed = args.seed + gridIndex;
    final rng = Random(gridSeed);
    // Whether THIS grid's rows count toward statistics, decided before it is
    // built so the build time is attributed consistently with its rows.
    final countsTowardStats = written >= args.warmup;

    final buildWatch = Stopwatch()..start();
    final solution = _builder.build(config, rng);
    buildWatch.stop();
    final gridBuildMs = buildWatch.elapsedMicroseconds / 1000.0;
    gridsBuilt++;
    if (countsTowardStats) buildMsStats.add(gridBuildMs);

    for (int p = 0; p < args.partitionsPerGrid; p++) {
      if (written >= args.target || attempts >= args.maxAttempts) break;
      attempts++;

      final partWatch = Stopwatch()..start();
      final cages = _partitioner.partition(config, solution, profile, rng);
      partWatch.stop();
      final partitionMs = partWatch.elapsedMicroseconds / 1000.0;

      if (cages == null) {
        // The cheapest rejection there is: the singleton budget was blown
        // before any downstream work was spent. Counted, not written — there
        // is no candidate to write.
        rejected++;
        stdout.writeln('[hy] rejected      grid=$gridIndex seed=$gridSeed '
            'p=$p  partition=${_ms(partitionMs)}ms  '
            '(partitioner returned null — singleton budget)');
        continue;
      }

      final puzzle = KillerPuzzle(
        config: config,
        cages: cages,
        board: Board.empty(config),
        solution: solution,
      );

      // ── THE ONLY HARD FAILURE IN THIS FILE, AND IT IS STRUCTURAL.
      // A partition that does not tile the grid, or whose cage sums do not
      // total the grid total, is an ENGINE BUG rather than a bad candidate —
      // the same class as KillerGenerator's cross-solver StateError. Thrown,
      // not asserted: asserts are stripped in release AOT, and this must hold
      // regardless of how the tool is invoked.
      if (!puzzle.isCompletePartition) {
        throw StateError(
          'Partition does not tile the grid (or its cage sums do not total '
          '${config.regionSum * config.size}): grid $gridIndex, seed '
          '$gridSeed, partition $p, ${cages.length} cages. This is an engine '
          'bug, not a bad candidate.',
        );
      }

      final isWarmup = written < args.warmup;
      // ⚠️ THE PROFILE IS IN THE ID. It used to be the literal "hard", which
      // was harmless while one profile existed and would have been a real
      // defect the moment stage 2 drew three: every file would carry ids like
      // hy9x9hard/0000 and a pooled analysis could not tell the arms apart.
      // ⚠️ AND THE SIZE IS IN IT for the same reason the profile is — a pooled
      // analysis across grid sizes must be able to tell the arms apart. Read
      // off the config, so it cannot disagree with the geometry that drew it.
      final id = 'hy${config.size}x${config.size}${args.profile.name}/'
          '${written.toString().padLeft(4, '0')}';

      final row = <String, dynamic>{
        'kind': 'candidate',
        'id': id,
        // Carried on EVERY row, not just the envelope — see kLabel.
        'label': kLabel,
        'uniquenessRun': 'none',
        'gridId': gridIndex,
        'gridSeed': gridSeed,
        'partitionIndexInGrid': p,
        'warmup': isWarmup,
        'cageCount': cages.length,
        // ⚠️ PER-GRID cost, attributed to this row. At --partitions-per-grid 1
        // it IS the per-candidate cost; above 1 it is amortized across this
        // grid's rows and must not be summed across them.
        'gridBuildMs': gridBuildMs,
        'partitionMs': partitionMs,
        'puzzle': puzzle.toJson(),
      };

      // Serialization + the durable append, timed together and labelled as
      // HARNESS cost. It is not the engine's, and the real pipeline would not
      // pay it in this shape — reported separately so it can never be folded
      // into a per-candidate engine figure.
      final serWatch = Stopwatch()..start();
      file.writeAsStringSync('${jsonEncode(row)}\n', mode: FileMode.append);
      serWatch.stop();
      final serializeMs = serWatch.elapsedMicroseconds / 1000.0;
      serializeMsTotal += serializeMs;

      if (!isWarmup) {
        partitionMsStats.add(partitionMs);
        serializeMsStats.add(serializeMs);
      }

      written++;
      stdout.writeln('[hy] ${written.toString().padLeft(4, '0')}'
          '/${args.target}  grid=$gridIndex seed=$gridSeed p=$p  '
          'cages=${cages.length}  gridBuild=${_ms(gridBuildMs)}ms '
          'partition=${_ms(partitionMs)}ms ser=${_ms(serializeMs)}ms'
          '${isWarmup ? '  [WARMUP — excluded from stats]' : ''}');
    }

    gridIndex++;
  }

  runWatch.stop();
  final totalWallMs = runWatch.elapsedMicroseconds / 1000.0;
  final capTripped = attempts >= args.maxAttempts && written < args.target;

  final trailer = <String, dynamic>{
    'kind': 'trailer',
    // False ONLY when the attempt cap stopped the run short. A killed run
    // writes no trailer at all, which is the stronger signal.
    'complete': !capTripped,
    'label': kLabel,
    'candidatesWritten': written,
    'warmupExcluded': min(args.warmup, written),
    'statisticsPopulation': partitionMsStats.length,
    'drawAttempts': attempts,
    'partitionRejected': rejected,
    'solvedGridsBuilt': gridsBuilt,
    'attemptCapTripped': capTripped,
    'gridBuildMsMedian': _median(buildMsStats),
    'gridBuildMsP99': _percentile(buildMsStats, 99),
    'partitionMsMedian': _median(partitionMsStats),
    'partitionMsP99': _percentile(partitionMsStats, 99),
    'serializeMsMedian': _median(serializeMsStats),
    'serializeMsTotal': serializeMsTotal,
    'totalWallMs': totalWallMs,
    'finishedAt': DateTime.now().toIso8601String(),
  };
  file.writeAsStringSync('${jsonEncode(trailer)}\n', mode: FileMode.append);

  stdout.writeln('');
  stdout.writeln('══ PHASE A SUMMARY ═════════════════════════════════════════');
  stdout.writeln('[hy] candidates written   $written of ${args.target}');
  stdout.writeln('[hy]   warmup (excluded)  ${min(args.warmup, written)}');
  stdout.writeln('[hy]   statistics over    ${partitionMsStats.length}');
  final rejectRate = attempts > 0
      ? ' (${(100 * rejected / attempts).toStringAsFixed(1)}% of attempts)'
      : '';
  stdout.writeln('[hy] draw attempts        $attempts');
  stdout.writeln('[hy] partitioner rejected $rejected$rejectRate');
  stdout.writeln('[hy] solved grids built   $gridsBuilt'
      '  (partitionsPerGrid=${args.partitionsPerGrid})');
  stdout.writeln('');
  stdout.writeln('[hy] grid build ms   median ${_ms(_median(buildMsStats))}'
      '  p99 ${_ms(_percentile(buildMsStats, 99))}');
  stdout.writeln('[hy] partition ms    median ${_ms(_median(partitionMsStats))}'
      '  p99 ${_ms(_percentile(partitionMsStats, 99))}');
  stdout.writeln('[hy] serialize ms    median '
      '${_ms(_median(serializeMsStats))}  total ${_ms(serializeMsTotal)}'
      '   ← HARNESS COST, not the engine\'s');
  stdout.writeln('[hy] total wall      ${_ms(totalWallMs)}ms');
  stdout.writeln('');

  if (capTripped) {
    stdout.writeln('[hy] ⚠️⚠️ ATTEMPT CAP TRIPPED at ${args.maxAttempts} — the '
        'run stopped SHORT of its target.');
    stdout.writeln('[hy]    The trailer records complete:false. Rejection rate '
        'is the thing to look at.');
    stdout.writeln('');
  }

  stdout.writeln('⚠️ NOTHING HERE IS ASSERTED. These are observations on one '
      'machine at one seed.');
  stdout.writeln('⚠️ ms/candidate above is NOT comparable to a '
      'KillerGenerator per-attempt figure —');
  stdout.writeln('   batching removes the uniqueness call the real loop pays '
      'on EVERY attempt, and');
  stdout.writeln('   that call is where PG0 found essentially all of the cost.');
  stdout.writeln('⚠️ $kLabel');
  stdout.writeln('   Next: phase B (CP-SAT) adjudicates uniqueness. Phase C '
      'grades what it calls unique.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
