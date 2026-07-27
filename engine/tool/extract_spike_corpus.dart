import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:killer_engine/engine.dart';

// ⭐ THE LIVE READ — Gate 1's whole strength, and the reason this file cannot
// silently gate on a stale literal. Prefixed because BOTH instruments declare
// `kSeed = 7` and the names would collide. See "THE TWO GATES ARE NOT EQUALLY
// SOLID" below before editing anything in this block.
import '../test/characterization_9x9_test.dart' as char9
    show kSetANodesAtSc1a, kMainBudget, kTailBudget, kSeed, kSampleSize;
import '../test/solver_golden_corpus_test.dart' as golden
    show kCorpusRecordedAt, kSeed, kPartitionsPerProfile;

// ═══════════════════════════════════════════════════════════════════════════
// SPIKE CORPUS EXTRACTOR — a READ-ONLY dump of two pinned instruments.
//
// Neither existing corpus persists to disk: both are Dart fixtures with pinned
// literals. This script replays their draw sequences VERBATIM and writes the
// resulting puzzles + uniqueness verdicts to JSON, so an OFFLINE experiment can
// run against the SAME puzzles our engine has already answered.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/extract_spike_corpus.dart [outDir]
//
// Default outDir is <repo>/spike/corpus, resolved from THIS SCRIPT's location
// rather than the working directory, so the output lands in the same place no
// matter where it is invoked from.
//
// ── ⛔ CONSUME ONLY. WHAT THIS SCRIPT MUST NEVER DO ─────────────────────────
//
// engine/lib/src/cage_partitioner.dart and cage_size_profile.dart are FROZEN.
// Seeded Random streams through CagePartitioner feed both instruments, so
// editing either file redraws every partition and VOIDS every before/after
// comparison in the series — not degrades, VOIDS. This script only CONSUMES
// the partitioner; it changes nothing in engine/lib.
//
//   * NO new Random. Exactly two Random(...) constructions exist below, both
//     seeded from the instruments' own kSeed, one per corpus.
//   * NO KillerGenerator. It would draw a fresh solved grid per call and
//     produce a DIFFERENT population — see the proxy note below.
//   * NO SolvedGridBuilder, and no package:killer_engine/src/ deep import.
//     The cage-blind classic builder is deliberately not exported from
//     engine.dart (containment seam 3) and this file does not poke it.
//
// ── ⚠️ THIS IS A PROXY CORPUS. THE DISTINCTION IS NON-NEGOTIABLE. ──────────
//
// The 9x9 half of this corpus is a PROXY for the PG0-measured abandonment tail
// — the same CLASS of budget-resistant abandonment, NOT the seeds-1/2/3
// generator population PG0 actually measured.
//
// PG0's population comes from KillerGenerator, which draws a FRESH solved grid
// per attempt. The characterization sets below are 40 partitions of ONE
// hand-written solved grid, drawn from one Random(7) stream. Replaying
// "seed 7" through the generator would NOT reproduce them, for three
// independent reasons: the generator's first act consumes the stream to BUILD a
// solved grid (so the grid differs, so every cage SUM differs); the stream
// offset differs; and set B's profile is bespoke — CageSizeProfile.forDifficulty
// never returns weights [0,0,1] — with B's draws consumed BEFORE C's, so C
// depends on B having drawn first.
//
// The proxy label is repeated at FIVE sites on purpose — this header, the
// corpus envelope, EVERY entry in the 9x9 file, the README, and stdout on every
// run — because a consumer that filters to censored entries and never reads the
// envelope must still see it.
//
// ── ⚠️ THE TWO GATES ARE NOT EQUALLY SOLID, AND THAT IS STATED, NOT SMOOTHED
//
// GATE 1 (set A's pinned node count) is STRUCTURALLY solid. kSetANodesAtSc1a is
// IMPORTED from the instrument, so if it is renamed, deleted or re-derived,
// this file FAILS TO COMPILE. It cannot drift. Same for kMainBudget,
// kTailBudget, kSeed and kSampleSize — the budgets this corpus is measured at
// are the instrument's own values, not copies of them.
//
// GATE 2 (the recorded verdict tables) is solid BY VIGILANCE ONLY. Dart cannot
// import a private symbol, and _kSection2Expected, _section2Profiles, and every
// fixture (_solved9, _gridA6, _rowChunkCages, ...) are all `_`-private. They are
// duplicated BY VALUE below and CAN drift. Each duplicated block carries a
// HAND-SYNC warning; Gate 1 needs none, precisely because it cannot rot.
//
// Do not read "both gates pass" as "both gates are equally trustworthy."
//
// ⚠️ THE SAME ASYMMETRY RECURS IN PROVENANCE, and for the same reason: golden's
// `fixturesRecordedAt` is LIVE-READ from the instrument, characterization's is
// HAND-MAINTAINED. See kChar9FixturesRecordedAt.
//
// ── FIXTURE DUPLICATION IS THE REPO'S ESTABLISHED PRECEDENT ────────────────
//
// solver_golden_corpus_test.dart duplicates its fixtures by value from
// killer_solver_test.dart rather than importing, and says why: there is no
// shared test helper in this package, and extracting one would mean editing the
// correctness gate while the solver underneath it is being rewritten. This file
// is the THIRD copy and follows the same rule — with the drift risk converted
// from silent to loud by Gate 2.
//
// ── DETERMINISTIC OUTPUT ONLY ──────────────────────────────────────────────
//
// The JSON carries nodesVisited, verdict class, censoring, and the puzzle. It
// carries NO wall clock and NO timestamp. nodesVisited is deterministic by
// design (the search has no randomness); wall clock is not, and a committed
// artifact that churns on every run is a diff-noise generator. Timings go to
// stdout, where they belong: comparing a Dart number from one machine against
// an offline number from another is meaningless anyway, so any real comparison
// must re-time this engine on the same machine as the thing it is compared to.
// ═══════════════════════════════════════════════════════════════════════════

/// The last commit that touched `engine/lib` — i.e. the SOLVER that produced
/// every verdict in this corpus.
///
/// ⚠️ **NOT `HEAD`.** HEAD is usually a docs or test commit, and neither can
/// move a verdict. Pinning HEAD would claim provenance this corpus does not
/// have: at the time of writing HEAD was `04c04c1`, a `docs(claude):` commit
/// four commits after the last engine change.
///
/// ⚠️ RE-DERIVE, DO NOT GUESS:
/// ```
/// git log -1 --format=%h -- engine/lib
/// ```
/// Bump this whenever `engine/lib` changes, which is exactly the moment the
/// recorded verdicts could move.
const String kEngineCommit = '64106c3';

/// Where the CHARACTERIZATION corpus's duplicated fixtures and pinned values
/// originate. Distinct from [kEngineCommit]: that one says which solver
/// ANSWERED, this one says which commit the QUESTIONS were copied from.
///
/// ⚠️ HAND-MAINTAINED, and deliberately asymmetric with its golden counterpart:
/// the golden corpus exposes `kCorpusRecordedAt` publicly, so that half is
/// LIVE-READ (`golden.kCorpusRecordedAt`) and cannot rot, while
/// characterization_9x9_test.dart has no equivalent public symbol and this one
/// must be updated by hand. Same structural-vs-vigilance split as the two
/// gates, and visible here for the same reason.
const String kChar9FixturesRecordedAt =
    "1b98d36 (S-c3d1) — set A's pin re-derived 165 -> 71 after S-c3b's cascade";

const int kCorpusVersion = 1;

/// Repeated verbatim at every labelling site. One string, so the five sites
/// cannot drift into five different softenings of the same warning.
const String kProxyWarning =
    'PROXY for the PG0-measured abandonment tail — the same CLASS of '
    'budget-resistant abandonment, NOT the seeds-1/2/3 generator population '
    'PG0 actually measured. These are 40 partitions of ONE hand-written solved '
    'grid from one Random(7) stream; PG0 drew a fresh solved grid per attempt. '
    'Do not quote set C as a PG0 puzzle.';

/// ⚠️ On an abandoned search nodesVisited == budgetNodes EXACTLY, always.
///
/// Derived from KillerSolver._count: the budget check `nodes >= maxNodes` runs
/// BEFORE `tally.nodes++`, so the counter stops exactly at the ceiling. The
/// number is therefore a RIGHT-CENSORING MARKER, not a cost measurement — the
/// true cost is strictly GREATER. This is why characterization sets D and E
/// share an identical node count (600,000) while differing in wall clock.
const String kCensoringNote =
    'censored == true means the search hit its node ceiling and NOTHING was '
    'proven — not unique, not non-unique. nodesVisited then equals budgetNodes '
    'EXACTLY by construction; the true cost is GREATER than that number, never '
    'equal to it. Do not average censored nodesVisited with decided ones.';

/// ⚠️ The single most inviting misreading in this corpus.
const String kSolutionsFoundNote =
    'solutionsFound appears only on SearchAbandoned and is 0 or 1 by '
    'construction — finding a second solution short-circuits to '
    'MultipleSolutions before the budget is ever consulted. ONE SOLUTION FOUND '
    'BEFORE ABANDONMENT IS NOT UNIQUENESS. Diagnostic only.';

/// Stated in both corpus files so a consumer cannot infer coverage this corpus
/// does not have.
const List<String> kKnownLimitations = [
  'THE UNIQUE DIRECTION IS COVERED AT 9x9, BUT ONLY BY DRAWN PARTITIONS. '
      '6 of the 43 characterization entries are givens-free UniqueSolution — '
      'B/00, B/04, B/05, B/11, C/00, C/19 (15,561 to 116,057 nodes, 26-28 '
      'cages). ⚠️ This CORRECTS a PRE-RUN PREDICTION that the corpus would '
      "contain NONE, extrapolated from the golden 6x6 corpus's 59-of-60 "
      'multiple skew; that skew does not transfer to 9x9. Recorded rather '
      'than silently fixed, because the prediction UNDERSTATED the corpus and '
      'a reader who saw only the corrected text would not know the claim had '
      'ever been made. No unique entry is hand-built, and none is in the '
      'censored tail.',
  'THE CENSORED TAIL HAS NO KNOWN ANSWER. The 10 censored partitions are '
      'exactly the ones this engine could NOT decide, so nothing here says '
      'what their verdict is. They are a TIMING set, NOT a correctness set — '
      "another solver's verdict on them cannot be checked against ours at "
      'all. Correctness rests entirely on the 33 DECIDED characterization '
      'entries and the 76 golden ones.',
  kCensoringNote,
  kSolutionsFoundNote,
];

// ═══════════════════════════════════════════════════════════════════════════
// ⚠️ HAND-SYNC BLOCK 1 of 3 — fixtures duplicated from
// characterization_9x9_test.dart. These are `_`-private there and CANNOT be
// imported. If that file's fixtures change, THIS COPY DOES NOT FOLLOW, and only
// Gate 1 will notice (and only for set A). Re-read the source before trusting a
// green run after any edit to that file.
// ═══════════════════════════════════════════════════════════════════════════

/// A valid solved 9x9. Shared by both instruments; set A reproduces the EXACT
/// puzzle whose node cost Gate 1 pins.
const _solved9 = [
  5, 3, 4, 6, 7, 8, 9, 1, 2,
  6, 7, 2, 1, 9, 5, 3, 4, 8,
  1, 9, 8, 3, 4, 2, 5, 6, 7,
  8, 5, 9, 7, 6, 1, 4, 2, 3,
  4, 2, 6, 8, 5, 3, 7, 9, 1,
  7, 1, 3, 9, 2, 4, 8, 5, 6,
  9, 6, 1, 5, 3, 7, 2, 8, 4,
  2, 8, 7, 4, 1, 9, 6, 3, 5,
  3, 4, 5, 2, 8, 6, 1, 7, 9,
];

/// A valid solved 6x6 carrying a "deadly rectangle" at (0,0)/(0,1)/(2,0)/(2,1):
/// transposing those four corners yields a second, equally valid grid. That is
/// what makes the golden Section 1 ambiguity fixtures classically ambiguous.
const _gridA6 = [
  1, 2, 3, 4, 5, 6,
  4, 5, 6, 1, 2, 3,
  2, 1, 4, 3, 6, 5,
  6, 3, 5, 2, 4, 1,
  3, 6, 2, 5, 1, 4,
  5, 4, 1, 6, 3, 2,
];

/// The four corners of the deadly rectangle.
const _swapped = [(0, 0), (0, 1), (2, 0), (2, 1)];

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

/// The transpose of [_solved9]. Transposition preserves a valid Sudoku solution
/// when the boxes are SQUARE (3x3 here), so this is a genuine solved grid — the
/// whole basis of set E.
final List<int> _solved9T = [
  for (int r = 0; r < 9; r++)
    for (int c = 0; c < 9; c++) _solved9[c * 9 + r]
];

int _sumOver(GridConfig cfg, List<(int, int)> cells, List<int> grid) =>
    cells.fold(0, (a, cell) => a + grid[cell.$1 * cfg.size + cell.$2]);

/// Each row of [grid] cut into [chunk]-wide horizontal cages.
///
/// ⚠️ Both instruments carry this builder — characterization_9x9_test.dart
/// hardcoded to 9x9, solver_golden_corpus_test.dart parameterized by config.
/// They produce IDENTICAL cages at 9x9, so one parameterized copy serves both
/// here. Verified by reading both, not assumed.
List<Cage> _rowChunkCages(GridConfig cfg, List<int> grid, int chunk) {
  final cages = <Cage>[];
  for (int r = 0; r < cfg.size; r++) {
    for (int c0 = 0; c0 < cfg.size; c0 += chunk) {
      final cells = [for (int c = c0; c < c0 + chunk; c++) (r, c)];
      cages.add(Cage(cfg, cells, _sumOver(cfg, cells, grid)));
    }
  }
  return cages;
}

/// SET D — same sizes, same count, aligned to columns instead of rows.
List<Cage> _colChunkCages(GridConfig cfg, List<int> grid, int chunk) {
  final cages = <Cage>[];
  for (int c = 0; c < cfg.size; c++) {
    for (int r0 = 0; r0 < cfg.size; r0 += chunk) {
      final cells = [for (int r = r0; r < r0 + chunk; r++) (r, c)];
      cages.add(Cage(cfg, cells, _sumOver(cfg, cells, grid)));
    }
  }
  return cages;
}

Board _boardFrom(GridConfig cfg, List<int> cells,
    {List<(int, int)> blank = const []}) {
  final board = Board.fromList(cfg, cells);
  for (final (r, c) in blank) {
    board.setValue(r, c, 0);
  }
  return board;
}

/// Draws partitions until [want] are collected or the try budget runs out.
///
/// Replicated VERBATIM from both instruments, including `maxTries: 3000`. A
/// null return from partition() is a CHEAP failure (the singleton budget was
/// blown) and costs one try, not the draw.
(List<List<Cage>>, int) _collectPartitions(GridConfig cfg, Board solution,
    CageSizeProfile profile, Random rng, int want,
    {int maxTries = 3000}) {
  const partitioner = CagePartitioner();
  final out = <List<Cage>>[];
  var tries = 0;
  while (out.length < want && tries < maxTries) {
    tries++;
    final cages = partitioner.partition(cfg, solution, profile, rng);
    if (cages != null) out.add(cages);
  }
  return (out, tries);
}

// ═══════════════════════════════════════════════════════════════════════════
// Reading the verdict.
// ═══════════════════════════════════════════════════════════════════════════

/// The arm-dependent facts, via an EXHAUSTIVE switch.
///
/// ⚠️ NO `default:` / `_` ARM, and that is load-bearing. SolutionCount is sealed
/// so the compiler forces SearchAbandoned to be handled; a catch-all would fold
/// an UNDECIDED search in with the decided ones — the exact hazard Commit S-c1a
/// removed. It also keeps the `grep -rn "default:"` containment check clean.
///
/// `runtimeType.toString()` would be shorter and is deliberately NOT used: it
/// is not checked against the sealed type, so a fifth arm would silently emit a
/// new string instead of failing to compile.
///
/// nodesVisited is NOT read here — it is declared once on the sealed base and
/// every subtype forwards it via `super.nodesVisited`, so it is a plain field
/// read on the static type with no cast and no pattern match, identical on all
/// four arms INCLUDING SearchAbandoned.
({String name, bool censored, int? solutionsFound}) _classify(
        SolutionCount v) =>
    switch (v) {
      UniqueSolution() =>
        (name: 'UniqueSolution', censored: false, solutionsFound: null),
      MultipleSolutions() =>
        (name: 'MultipleSolutions', censored: false, solutionsFound: null),
      NoSolution() =>
        (name: 'NoSolution', censored: false, solutionsFound: null),
      SearchAbandoned(:final solutionsFound) => (
          name: 'SearchAbandoned',
          censored: true,
          solutionsFound: solutionsFound
        ),
    };

/// One measured call. [micros] is stdout-only and never reaches the JSON.
class _Measured {
  _Measured(this.verdict, this.micros);

  final SolutionCount verdict;
  final int micros;
}

_Measured _measure(KillerPuzzle puzzle, SolverBudget budget) {
  final solver = KillerSolver(budget: budget);
  final watch = Stopwatch()..start();
  final verdict = solver.countSolutions(puzzle);
  watch.stop();
  return _Measured(verdict, watch.elapsedMicroseconds);
}

/// One corpus row, ready to serialize.
class _Entry {
  _Entry({
    required this.id,
    required this.label,
    required this.population,
    required this.source,
    required this.puzzle,
    required this.budget,
    required this.measured,
    this.expectedVerdict,
    this.duplicateOf,
  });

  final String id;
  final String label;
  final String population;
  final String source;
  final KillerPuzzle puzzle;
  final SolverBudget budget;
  final _Measured measured;

  /// The verdict the instrument RECORDS for this entry, where one exists.
  /// Null for entries whose verdict is discovered rather than pinned.
  final String? expectedVerdict;

  /// Set where an entry duplicates another corpus row, so a consumer can
  /// dedupe rather than double-count.
  final String? duplicateOf;

  SolutionCount get verdict => measured.verdict;

  Map<String, dynamic> toJson() {
    final c = _classify(verdict);
    return {
      'id': id,
      'label': label,
      // ⭐ THE PER-ENTRY PROXY LABEL. A consumer that filters to censored rows
      // and never opens the envelope still sees which population it is holding.
      'population': population,
      if (population == 'characterization-proxy') 'proxyWarning': kProxyWarning,
      if (duplicateOf != null) 'duplicateOf': duplicateOf,
      'source': source,
      'grid': '${puzzle.config.size}x${puzzle.config.size}',
      // -1 means unlimited, matching SolverBudget.maxNodes semantics.
      'budgetNodes': budget.maxNodes,
      'verdict': c.name,
      'nodesVisited': verdict.nodesVisited,
      'censored': c.censored,
      if (c.solutionsFound != null) 'solutionsFound': c.solutionsFound,
      if (expectedVerdict != null) 'recordedVerdict': expectedVerdict,
      'puzzle': puzzle.toJson(),
    };
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// FAILURE. Gates DIE — they never warn and continue. A corpus written from a
// drifted replay looks like data, which is strictly worse than no corpus.
// ═══════════════════════════════════════════════════════════════════════════

Never _die(String why) {
  stderr.writeln('');
  stderr.writeln('✗ EXTRACTION ABORTED — nothing was written.');
  stderr.writeln(why);
  stderr.writeln('');
  exit(1);
}

// ═══════════════════════════════════════════════════════════════════════════
// CORPUS 1 — the characterization replay (the PROXY corpus).
// ═══════════════════════════════════════════════════════════════════════════

/// Replays characterization_9x9_test.dart's setUpAll draw order EXACTLY:
/// A, D, E (geometry only, no RNG), then B's 20 draws, then C's 20 continuing
/// the SAME stream. Reordering any of this changes every partition in B and C.
List<_Entry> _extractCharacterization() {
  final entries = <_Entry>[];

  KillerPuzzle puzzleFrom(List<Cage> cages, List<int> grid) => KillerPuzzle(
        config: _nine,
        cages: cages,
        board: Board.empty(_nine),
        solution: Board.fromList(_nine, grid),
      );

  void add(String id, String label, String source, KillerPuzzle p,
      SolverBudget budget, {String? expected}) {
    final m = _measure(p, budget);
    entries.add(_Entry(
      id: id,
      label: label,
      population: 'characterization-proxy',
      source: source,
      puzzle: p,
      budget: budget,
      measured: m,
      expectedVerdict: expected,
    ));
    final c = _classify(m.verdict);
    stdout.writeln('[char9] ${id.padRight(14)} ${c.name.padRight(17)} '
        '${m.verdict.nodesVisited.toString().padLeft(8)} nodes  '
        '${(m.micros / 1000).toStringAsFixed(1).padLeft(9)} ms'
        '${c.censored ? "  ⚠️ CENSORED (true cost is GREATER)" : ""}');
  }

  stdout.writeln('');
  stdout.writeln('── CORPUS 1: characterization replay (PROXY) ───────────────');

  // SET A — unbounded. The Gate 1 fixture: pinned EXACTLY, never to a
  // tolerance. Its verdict class is recorded because the instrument records it.
  add('char9/A', 'A row-aligned size-3 (hand-built)',
      '_rowChunkCages(3) over _solved9 — geometry only, no RNG',
      puzzleFrom(_rowChunkCages(_nine, _solved9, 3), _solved9),
      SolverBudget.unlimited,
      expected: 'MultipleSolutions');

  // SET D — column-aligned. Abandons at the tail budget.
  add('char9/D', 'D col-aligned size-3 (hand-built)',
      '_colChunkCages(3) over _solved9 — geometry only, no RNG',
      puzzleFrom(_colChunkCages(_nine, _solved9, 3), _solved9),
      const SolverBudget(maxNodes: char9.kTailBudget));

  // SET E — the transpose. The exact isomorphic image of D, and the same 27
  // cages over the same cells as A, differing ONLY in sum values.
  add('char9/E', 'E row-aligned size-3 on the TRANSPOSE',
      '_rowChunkCages(3) over the transpose of _solved9 — geometry only, no RNG',
      puzzleFrom(_rowChunkCages(_nine, _solved9T, 3), _solved9T),
      const SolverBudget(maxNodes: char9.kTailBudget));

  // ⚠️ ONE STREAM, TWO SETS, ORDER LOAD-BEARING. B consumes first.
  final rng = Random(char9.kSeed);
  final solution = Board.fromList(_nine, _solved9);

  final size3Only = CageSizeProfile(weights: [0, 0, 1], maxSingletons: 0);
  final (partitionsB, triesB) =
      _collectPartitions(_nine, solution, size3Only, rng, char9.kSampleSize);

  final medium = CageSizeProfile.forDifficulty(Difficulty.medium, _nine);
  final (partitionsC, triesC) =
      _collectPartitions(_nine, solution, medium, rng, char9.kSampleSize);

  // ⚠️ MIRRORS THE INSTRUMENT'S OWN GATE (>= 5), DELIBERATELY NOT A STRICTER
  // ONE. Requiring exactly kSampleSize here would fail on behaviour the
  // instrument treats as acceptable — a review rule that fails correct code is
  // worse than a stale one. A short draw is reported loudly and recorded in the
  // envelope instead.
  if (partitionsB.length < 5 || partitionsC.length < 5) {
    _die('The partitioner starved: B collected ${partitionsB.length} in '
        '$triesB tries, C collected ${partitionsC.length} in $triesC. The '
        'instrument requires at least 5 of each. Either the frozen partitioner '
        'moved (check `git diff de61f3b -- engine/lib/src/cage_partitioner.dart '
        'engine/lib/src/cage_size_profile.dart`, which MUST print nothing) or '
        'the replayed draw order has drifted from setUpAll.');
  }
  if (partitionsB.length < char9.kSampleSize ||
      partitionsC.length < char9.kSampleSize) {
    stdout.writeln('[char9] ⚠️ SHORT DRAW — B ${partitionsB.length}, C '
        '${partitionsC.length} of ${char9.kSampleSize}. Above the '
        "instrument's floor, so not fatal, but the corpus covers less than it "
        'nominally claims. Recorded in the envelope.');
  }

  for (final (i, cages) in partitionsB.indexed) {
    add('char9/B/${i.toString().padLeft(2, "0")}', 'B irregular size-3',
        'CagePartitioner, weights [0,0,1] maxSingletons 0, Random('
            '${char9.kSeed}) draw ${i + 1} of ${partitionsB.length} — FIRST '
            'consumer of the stream',
        puzzleFrom(cages, _solved9),
        const SolverBudget(maxNodes: char9.kMainBudget));
  }
  for (final (i, cages) in partitionsC.indexed) {
    add('char9/C/${i.toString().padLeft(2, "0")}', 'C generated medium',
        'CagePartitioner, medium 9x9 profile, Random(${char9.kSeed}) draw '
            '${i + 1} of ${partitionsC.length} — SECOND consumer, continuing '
            "B's stream",
        puzzleFrom(cages, _solved9),
        const SolverBudget(maxNodes: char9.kMainBudget));
  }

  // ── GATE 1 — STRUCTURALLY SOLID. kSetANodesAtSc1a is IMPORTED, so a rename
  //    or deletion is a COMPILE ERROR and a re-derivation changes this gate
  //    automatically. It cannot gate on a stale literal.
  //
  //    ⚠️ NEVER "fix" a failure here by writing the observed number in. The
  //    value moved once already — 165 -> 71 at Commit S-c3d1, because S-c3b's
  //    forced-move cascade changed what a node IS — and it was re-derived
  //    DELIBERATELY, in its own commit, with both values kept in view. If it
  //    moves again, that is a finding to diagnose in the instrument, not a
  //    number to quietly update here.
  final setA = entries.first;
  if (setA.verdict.nodesVisited != char9.kSetANodesAtSc1a) {
    _die('GATE 1 FAILED: set A cost ${setA.verdict.nodesVisited} nodes, but '
        'the instrument pins kSetANodesAtSc1a = ${char9.kSetANodesAtSc1a}.\n'
        'EITHER this replay is not building the instrument\'s fixture (in '
        'which case every entry above is void), OR the solver changed. Do not '
        'widen this to a tolerance and do not edit the constant to match — '
        're-derive it deliberately in characterization_9x9_test.dart first.');
  }
  if (setA.verdict is! MultipleSolutions) {
    _die('GATE 1 FAILED: set A returned ${_classify(setA.verdict).name}, but '
        'the row-aligned fixture is many-solution and find-2 must return '
        'MultipleSolutions.');
  }
  stdout.writeln('[char9] ✓ GATE 1 (live-read pin): set A = '
      '${char9.kSetANodesAtSc1a} nodes, MultipleSolutions.');
  stdout.writeln('[char9] drew B in $triesB tries, C in $triesC tries.');

  return entries;
}

// ═══════════════════════════════════════════════════════════════════════════
// CORPUS 2 — the golden agreement replay.
//
// ⚠️ HAND-SYNC BLOCK 2 of 3 — Section 1's entries and their expected verdicts,
// duplicated from solver_golden_corpus_test.dart's `_section1()`, which is
// private. If entries are added, removed or reordered there, THIS COPY DOES NOT
// FOLLOW. Gate 2 catches a changed VERDICT; it cannot catch an added entry.
// ═══════════════════════════════════════════════════════════════════════════

/// Holds EXACTLY ONE swapped cell — (0,0) — plus the fixed (1,0)=4.
/// Witness A: 1+4 = 5. Witness B: 2+4 = 6. Target 5 admits A, rejects B.
/// Both {1,4} and {2,4} are repeat-free, so cage NO-REPEAT cannot separate
/// them: ONLY THE SUM CAN. This is the entry a no-repeat-only model fails.
Cage _separatingCage() => Cage(_six, [(0, 0), (1, 0)], 5);

/// Holds BOTH (2,0) and (2,1). The swap is a transposition, so the cage holds
/// the same two digits either way (2+1 = 1+2 = 3) and cannot separate the
/// witnesses. The CONTROL: it proves a passing separating case is not just
/// "cages over-constrain everything".
Cage _nonSeparatingCage() => Cage(_six, [(2, 0), (2, 1)], 3);

/// (label, puzzle, recorded verdict). ★ marks the entries that die under a
/// cage-aware-but-SUM-BLIND model — the single most likely modeling error, and
/// the reason this section is the corpus's highest-value half.
List<(String, KillerPuzzle, String)> _section1() {
  Board ambiguous() => _boardFrom(_six, _gridA6, blank: _swapped);

  KillerPuzzle six(List<Cage> cages, Board board) =>
      KillerPuzzle(config: _six, cages: cages, board: board);

  KillerPuzzle sepTarget(int target) =>
      six([Cage(_six, [(0, 0), (1, 0)], target)], ambiguous());

  return [
    ('S1 ambiguous, no cages', six(const [], ambiguous()), 'MultipleSolutions'),
    (
      'S1 ambiguous + non-separating cage (CONTROL)',
      six([_nonSeparatingCage()], ambiguous()),
      'MultipleSolutions'
    ),
    (
      'S1 ★ ambiguous + separating cage',
      six([_separatingCage()], ambiguous()),
      'UniqueSolution'
    ),
    (
      'S1 ★ ambiguous + both cages',
      six([_separatingCage(), _nonSeparatingCage()], ambiguous()),
      'UniqueSolution'
    ),
    (
      'S1 ★ separating geometry, target 5 (admits A)',
      sepTarget(5),
      'UniqueSolution'
    ),
    (
      'S1 ★ separating geometry, target 6 (admits B)',
      sepTarget(6),
      'UniqueSolution'
    ),
    (
      'S1 ★ separating geometry, target 7 (admits neither)',
      sepTarget(7),
      'NoSolution'
    ),
    (
      'S1 6x6 blanked row forced by columns',
      six(
          const [],
          _boardFrom(_six, _gridA6,
              blank: [for (int c = 0; c < 6; c++) (0, c)])),
      'UniqueSolution'
    ),
    (
      'S1 9x9 blanked row forced by columns',
      KillerPuzzle(
          config: _nine,
          cages: const [],
          board: _boardFrom(_nine, _solved9,
              blank: [for (int c = 0; c < 9; c++) (0, c)])),
      'UniqueSolution'
    ),
    (
      'S1 9x9 blanked row + cages consistent with the solution',
      KillerPuzzle(
          config: _nine,
          cages: [
            Cage(_nine, [(0, 0), (0, 1)], 8), // 5+3
            Cage(_nine, [(0, 2), (0, 3)], 10), // 4+6
          ],
          board: _boardFrom(_nine, _solved9,
              blank: [for (int c = 0; c < 9; c++) (0, c)])),
      'UniqueSolution'
    ),
    (
      'S1 fully solved board',
      six([_separatingCage(), _nonSeparatingCage()],
          Board.fromList(_six, _gridA6)),
      'UniqueSolution'
    ),
    (
      'S1 duplicate in a row',
      six(
          const [],
          Board.empty(_six)
            ..setValue(0, 0, 3)
            ..setValue(0, 4, 3)),
      'NoSolution'
    ),
    (
      'S1 completed cage missing its target',
      six([Cage(_six, [(0, 0), (1, 0)], 7)], _boardFrom(_six, _gridA6)),
      'NoSolution'
    ),
    (
      'S1 ★ cage whose target cannot be reached',
      six([Cage(_six, [(0, 0), (1, 0)], 11)], ambiguous()),
      'NoSolution'
    ),
  ];
}

/// ⚠️ HAND-SYNC BLOCK 3 of 3 — the profile draw ORDER, duplicated from the
/// private `_section2Profiles`. ONE Random feeds all three in sequence, so
/// reordering this list changes every puzzle in Section 2.
const List<Difficulty> _section2Profiles = [
  Difficulty.easy,
  Difficulty.medium,
  Difficulty.hard,
];

/// ⚠️ HAND-SYNC — duplicated BY VALUE from the private `_kSection2Expected`,
/// recorded at solver_golden_corpus_test.dart's kCorpusRecordedAt.
///
/// This is GATE 2's table, and Gate 2 is solid BY VIGILANCE, not structurally:
/// Dart cannot import a private symbol, so nothing makes this copy follow the
/// original. 60 entries: 59 multiple, 1 unique (easy[15]), 0 none, 0 abandoned.
///
/// ⛔ NEVER edited to make a run pass. A wrong value here does not fail — it
/// silently re-baselines the instrument.
const Map<Difficulty, List<String>> _kSection2Expected = {
  Difficulty.easy: [
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'UniqueSolution', // ← easy[15], the corpus's ONLY 6x6 unique
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions',
  ],
  Difficulty.medium: [
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions',
  ],
  Difficulty.hard: [
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions', 'MultipleSolutions',
    'MultipleSolutions', 'MultipleSolutions',
  ],
};

List<_Entry> _extractGolden() {
  final entries = <_Entry>[];
  final mismatches = <String>[];

  void add(String id, String label, String source, KillerPuzzle p,
      SolverBudget budget, String expected, {String? duplicateOf}) {
    final m = _measure(p, budget);
    final actual = _classify(m.verdict).name;
    if (actual != expected) {
      mismatches.add('$id: recorded $expected, got $actual');
    }
    entries.add(_Entry(
      id: id,
      label: label,
      population: 'golden-agreement',
      source: source,
      puzzle: p,
      budget: budget,
      measured: m,
      expectedVerdict: expected,
      duplicateOf: duplicateOf,
    ));
  }

  stdout.writeln('');
  stdout.writeln('── CORPUS 2: golden agreement replay ───────────────────────');

  final section1 = _section1();
  for (final (i, (label, puzzle, expected)) in section1.indexed) {
    add('golden/S1/${i.toString().padLeft(2, "0")}', label,
        'hand-built fixture, no RNG', puzzle, SolverBudget.unlimited, expected);
  }
  stdout.writeln('[golden] Section 1: ${section1.length} hand-built traps.');

  // ⚠️ ONE stream, profiles drawn in _section2Profiles order.
  final rng = Random(golden.kSeed);
  final solution = Board.fromList(_six, _gridA6);
  for (final d in _section2Profiles) {
    final (partitions, tries) = _collectPartitions(
        _six,
        solution,
        CageSizeProfile.forDifficulty(d, _six),
        rng,
        golden.kPartitionsPerProfile);
    // The instrument requires a FULL sample here (unlike characterization's
    // floor of 5), so this gate mirrors that and is exact.
    if (partitions.length != golden.kPartitionsPerProfile) {
      _die('Golden Section 2 drew ${partitions.length} of '
          '${golden.kPartitionsPerProfile} for ${d.name} in $tries tries. The '
          'instrument requires a full sample, so the replayed stream has '
          'drifted or the frozen partitioner moved.');
    }
    final expected = _kSection2Expected[d]!;
    if (expected.length != partitions.length) {
      _die('Golden Section 2 ${d.name}: the duplicated table has '
          '${expected.length} rows but ${partitions.length} partitions were '
          'drawn. HAND-SYNC BLOCK 3 is out of date.');
    }
    for (final (i, cages) in partitions.indexed) {
      add(
          'golden/S2/${d.name}/${i.toString().padLeft(2, "0")}',
          'S2 ${d.name}[$i]',
          'CagePartitioner, ${d.name} 6x6 profile, Random(${golden.kSeed}) — '
              'profiles drawn in easy,medium,hard order on ONE stream',
          KillerPuzzle(
            config: _six,
            cages: cages,
            board: Board.empty(_six),
            solution: solution,
          ),
          SolverBudget.unlimited,
          expected[i]);
    }
    stdout.writeln('[golden] Section 2 ${d.name}: ${partitions.length} '
        'partitions in $tries tries.');
  }

  // Section 3 and the instrument check both re-use characterization set A.
  // Kept for 1:1 fidelity with the instrument, flagged so a consumer can
  // dedupe. The starved entry is genuinely useful to a consumer: it is a
  // trivially recognizable censored row for exercising censoring handling.
  add(
      'golden/S3/00',
      'S3 9x9 set A (row-aligned size-3)',
      'hand-built fixture, no RNG',
      KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: Board.empty(_nine),
        solution: Board.fromList(_nine, _solved9),
      ),
      SolverBudget.unlimited,
      'MultipleSolutions',
      duplicateOf: 'char9/A');
  add(
      'golden/INSTRUMENT/00',
      'INSTRUMENT 9x9 set A starved to 1 node',
      'hand-built fixture, no RNG — starved deliberately. Abandonment is a '
          'COST fact, NOT a statement about the puzzle: the same puzzle is '
          'perfectly decidable unbounded (see golden/S3/00).',
      KillerPuzzle(
        config: _nine,
        cages: _rowChunkCages(_nine, _solved9, 3),
        board: Board.empty(_nine),
        solution: Board.fromList(_nine, _solved9),
      ),
      const SolverBudget(maxNodes: 1),
      'SearchAbandoned',
      duplicateOf: 'char9/A');

  // ── GATE 2 — SOLID BY VIGILANCE ONLY. Everything it compares against is a
  //    hand-maintained copy of a private symbol. It catches a CHANGED verdict;
  //    it structurally CANNOT catch an entry added to the instrument.
  if (mismatches.isNotEmpty) {
    _die('GATE 2 FAILED — ${mismatches.length} recorded verdict(s) did not '
        'reproduce:\n  ${mismatches.join("\n  ")}\n\n'
        'A verdict change is a SOLVER BUG until proven otherwise (CLAUDE.md '
        'invariant #1). Do NOT edit the duplicated tables in this file to '
        'match: that silently re-baselines the instrument, and every later '
        'comparison would run against a fiction. Reconcile against '
        'solver_golden_corpus_test.dart first.');
  }
  stdout.writeln('[golden] ✓ GATE 2 (duplicated tables — SOLID BY VIGILANCE, '
      'NOT structurally): all ${entries.length} recorded verdicts reproduced.');

  return entries;
}

// ═══════════════════════════════════════════════════════════════════════════

Map<String, dynamic> _envelope({
  required String corpusId,
  required String fixturesRecordedAt,
  required String provenance,
  required List<_Entry> entries,
  String? proxyWarning,
}) =>
    {
      'corpusVersion': kCorpusVersion,
      'corpusId': corpusId,
      'puzzleSchemaVersion': KillerPuzzle.schemaVersion,
      // Which SOLVER answered. The last commit to touch engine/lib.
      'engineCommit': kEngineCommit,
      // Where the QUESTIONS came from. Per-corpus, because the two halves have
      // different origins — and different rot risk: golden's is LIVE-READ from
      // the instrument, characterization's is HAND-MAINTAINED.
      'fixturesRecordedAt': fixturesRecordedAt,
      'provenance': provenance,
      'proxyWarning': ?proxyWarning,
      'limitations': kKnownLimitations,
      'entryCount': entries.length,
      'entries': [for (final e in entries) e.toJson()],
    };

/// Re-parses [json] through KillerPuzzle.fromJson and re-serializes, comparing
/// map to map. JSON is the wire format, so JSON-level identity is the check
/// that matters — and it is the only round-trip guarantee this corpus offers a
/// consumer.
void _verifyRoundTrip(List<_Entry> entries) {
  for (final e in entries) {
    final original = e.puzzle.toJson();
    final Map<String, dynamic> reparsed;
    try {
      reparsed = KillerPuzzle.fromJson(
              jsonDecode(jsonEncode(original)) as Map<String, dynamic>)
          .toJson();
    } on FormatException catch (f) {
      _die('ROUND-TRIP FAILED for ${e.id}: fromJson rejected what toJson '
          'produced — $f');
    }
    if (jsonEncode(reparsed) != jsonEncode(original)) {
      _die('ROUND-TRIP FAILED for ${e.id}: re-serializing the reparsed puzzle '
          'did not reproduce the original JSON. The corpus would not survive '
          'a load.');
    }
  }
}

/// Structural checks on the entries that are meant to be full partitions.
/// Golden Section 1 is deliberately exempt: those fixtures carry givens and
/// partial (or absent) cage sets by design.
void _verifyPartitions(List<_Entry> entries) {
  for (final e in entries) {
    if (!e.id.startsWith('char9/')) continue;
    if (!e.puzzle.coversAllCells || !e.puzzle.isCompletePartition) {
      _die('${e.id} is not a complete partition. A partial partition is a '
          'different — and easier — problem than the one the generator solves.');
    }
  }
}

void main(List<String> args) {
  // Resolved from the SCRIPT's location, not the working directory, so the
  // output lands in the same place regardless of where this is invoked from.
  final outDir = Directory(args.isNotEmpty
      ? args.first
      : Platform.script.resolve('../../spike/corpus').toFilePath());

  stdout.writeln('');
  stdout.writeln('══ SPIKE CORPUS EXTRACTION ═════════════════════════════════');
  stdout.writeln('[extract] READ-ONLY. Consumes the engine; changes nothing in '
      'engine/lib.');
  stdout.writeln('[extract] engineCommit=$kEngineCommit '
      '(last commit touching engine/lib — the solver that answered)');
  stdout.writeln('[extract] ⚠️ $kProxyWarning');
  stdout.writeln('[extract] out: ${outDir.path}');

  final char = _extractCharacterization();
  final gold = _extractGolden();

  _verifyRoundTrip(char);
  _verifyRoundTrip(gold);
  _verifyPartitions(char);
  stdout.writeln('');
  stdout.writeln('[extract] ✓ round-trip: all ${char.length + gold.length} '
      'entries survive toJson -> fromJson -> toJson unchanged.');
  stdout.writeln('[extract] ✓ every characterization entry is a complete '
      'partition.');

  outDir.createSync(recursive: true);
  const encoder = JsonEncoder.withIndent('  ');

  void write(String name, Map<String, dynamic> body) {
    final f = File('${outDir.path}/$name');
    f.writeAsStringSync('${encoder.convert(body)}\n');
    stdout.writeln('[extract] wrote ${f.path} '
        '(${(f.lengthSync() / 1024).toStringAsFixed(1)} KB)');
  }

  write(
      'characterization_9x9_proxy.json',
      _envelope(
        corpusId: 'characterization_9x9_proxy',
        fixturesRecordedAt: kChar9FixturesRecordedAt,
        provenance:
            'Verbatim replay of characterization_9x9_test.dart: sets A, D, E '
            '(hand-built, no RNG), then B (weights [0,0,1], maxSingletons 0) '
            'and C (medium 9x9 profile) drawn IN THAT ORDER from ONE '
            'Random(${char9.kSeed}) over the hand-written solved grid. '
            "Budgets are the instrument's own kMainBudget / kTailBudget.",
        entries: char,
        proxyWarning: kProxyWarning,
      ));

  write(
      'golden_agreement.json',
      _envelope(
        corpusId: 'golden_agreement',
        // LIVE-READ, unlike its characterization counterpart.
        fixturesRecordedAt: golden.kCorpusRecordedAt,
        provenance:
            'Verbatim replay of solver_golden_corpus_test.dart: Section 1 '
            '(hand-built invariant-#1 traps), Section 2 (easy/medium/hard 6x6 '
            'partitions drawn IN THAT ORDER from ONE Random(${golden.kSeed})), '
            'Section 3, and the starved instrument check. Every verdict here '
            'is RECORDED in that file and was reproduced by this run.',
        entries: gold,
      ));

  // ── WALL CLOCK — STDOUT ONLY, NEVER THE JSON ────────────────────────────
  final charMs = char.fold<int>(0, (a, e) => a + e.measured.micros) / 1000;
  final goldMs = gold.fold<int>(0, (a, e) => a + e.measured.micros) / 1000;
  final censored = char.where((e) => _classify(e.verdict).censored).length;

  stdout.writeln('');
  stdout.writeln('── COST (stdout only — deliberately NOT in the JSON) ───────');
  stdout.writeln('[extract] characterization: ${char.length} entries, '
      '${(charMs / 1000).toStringAsFixed(1)} s, $censored censored');
  stdout.writeln('[extract] golden:           ${gold.length} entries, '
      '${(goldMs / 1000).toStringAsFixed(1)} s');
  stdout.writeln('[extract] ⚠️ These timings are MACHINE-SPECIFIC and are not '
      'recorded. Any comparison against another solver must re-time THIS '
      'engine on THAT machine; a number from one machine against a number '
      'from another is meaningless.');
  stdout.writeln('[extract] ⚠️ $kCensoringNote');
  stdout.writeln('[extract] ⚠️ $kProxyWarning');
  stdout.writeln('════════════════════════════════════════════════════════════');
  stdout.writeln('');
}
